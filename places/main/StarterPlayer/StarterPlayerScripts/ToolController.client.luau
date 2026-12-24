--!strict
-- ToolController (Agent B, 2026-11-12; final models 2026-11-13): client side of the collection tools 2-9
-- (ReplicatedStorage.Shared.Tools).
-- Input: ONE tool is carried (user 2026-11-19: "even if you bought all the tools you can only have one ... equip by
--   pressing 1"): the one bought or equipped at the TOOLS rack. It is slot 1: key 1 (gamepad D-pad left, a tap on the
--   slot) puts the weapon away so the tool is in hand; keys 3-9 do nothing any more. The tool is used with the Hand's
--   controls (Shared/Device.Binds.Use: click / E / gamepad R2 / the touch pad's button):
--   press, hold and release go to the server (ToolUse) with the camera's aim, and the server decides what is collected.
--   Client prediction (Agent A, 2026-11-13, user: the money must fly at the click): each local pulse ("Pulse") and
--   each 0.1 s of a stream ("Want") picks the items with the server's own shapes (Shared.Tools.ToolShapes), flies them
--   at once through MountainGrab (PredictPickup) and sends their slot ids; the server takes those it agrees with.
--   On touch (B, 2026-12-05, record B-2026-12-05-five-item-list; user: "tenendo premuto continua a prendere, anche da
--   telefono ... dove mira il cross air") a finger down on the world (Shared/TouchHold) uses the tool at the crosshair
--   and keeps using it while it stays down, but only while the use takes something; the vacuums keep their tap toggle (a
--   tap starts the stream, the next one stops it). Was: a tap was one pulse at the tapped point, the die toggled too.
-- Models: the user's final models (ReplicatedStorage.Assets.Tools). The die, the bill vacuum and the domino chip play
--   their own baked clips (GltfNodeAnim, data in Shared.Tools.Data): die Equip / Idle / Roll_1-6, vacuum Pronto / Avvio /
--   Aspirazione / Arresto, chip Equip / Idle / Lancio / Ritorno and, on the thrown chip, Volo / Atterraggio / Catena /
--   Limite. The electromagnet plays the user's four phases (coils charge, pulse ring on the pile, lights flash, sparks).
--   (A, 2026-12-23) it pulls the area it aims at; no ring on the pile (user: "io toglierei il cerchio").
--   The industrial vacuum's soft hose is drawn as a beam from the nozzle (it was not rigid enough to bake).
--   Paddle, bucket and rake are static models with a short motion of their own.
-- Feel: the pickups themselves are drawn by A's MountainGrab (GrabFx: flyers, sounds, "+N").
-- Money rush (B, 2026-11-17, user: "si vedono troppo pochi soldi che entrano dentro ai tool, rendi il tutto piu
--   overwhelming"): the own flyers end in the tool's intake (player attribute WH_ToolIntake, camera space, read by
--   MountainGrab), and the child module MoneyRush adds extra money per pickup (by value and tool tier) swirling into
--   the intake, plus intake glow and sparkles, and for the final tools screen-edge glow, a coin loop and a light kick. Other players: their held
--   model (built by the server), their pulses / rolls / throws / chain waves (ToolFx), their vacuum stream (ToolStream).
-- HUD: A's HeistHud.ToolSlot shows a 3D preview and the number of the equipped tool and refills over its cooldown.
-- Rack: the TOOLS rack prompts say Buy / Equip / Equipped for this player; the display models turn slowly.
-- Sounds (B, 2026-11-17, user: "sound effect ai tool soddisfacenti che non vadano a sovrastare il rumore delle
--   banconote"): each use plays short casino foley in layers (USE_LAYERS: chips, dice, coins, a ring), below the
--   banknotes' snaps. The bill vacuum keeps its coin loop; the industrial vacuum has a majestic turbine roar
--   with a heavenly shimmer (setStreamSound); the chip's landing clink is unchanged.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local shared = ReplicatedStorage:WaitForChild("Shared")
local LoopConfig = require(shared:WaitForChild("LoopConfig"))
-- shared cues (Agent A, 2026-11-21): a use that takes nothing, or a full bag, reads with the sound off; every foley
-- play gets a random pitch 0.92-1.08 (user: "never make the same action boring")
local Feedback = require(shared:WaitForChild("Feedback"))
local GltfNodeAnim = require(shared:WaitForChild("GltfNodeAnim"))
local toolsFolder = shared:WaitForChild("Tools")
local ToolConfig = require(toolsFolder:WaitForChild("ToolConfig"))
local ToolModels = require(toolsFolder:WaitForChild("ToolModels"))
local ToolShapes = require(toolsFolder:WaitForChild("ToolShapes"))
local MoneyRush = require(script:WaitForChild("MoneyRush"))
local HandRig = require(script:WaitForChild("HandRig")) -- first-person hands (B, 2026-11-21)
local HandGrips = require(script:WaitForChild("HandGrips"))
local Device = require(shared:WaitForChild("Device"))

local HAND = LoopConfig.Upgrades.DefaultTool
local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local remotes = ReplicatedStorage:WaitForChild("Remotes", math.huge)
local toolUse = remotes:WaitForChild("ToolUse") :: RemoteEvent
local toolEquip = remotes:WaitForChild("ToolEquip") :: RemoteEvent
local toolFx = remotes:WaitForChild("ToolFx") :: RemoteEvent
local casino = workspace:WaitForChild("Casino")
local mountain = casino:WaitForChild("Vault"):WaitForChild("Mountain")
local soundsFolder = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Sounds")

local FONT = Font.fromEnum(Enum.Font.FredokaOne)
local GOLD = Color3.fromRGB(255, 205, 70)
local MAGNET_CYAN = Color3.fromRGB(95, 246, 255) -- user's magnet script colours
local MAGNET_COPPER = Color3.fromRGB(255, 150, 60)
local MAGNET_SPARK = Color3.fromRGB(255, 210, 60)
-- (Agent A, 2026-11-27, tools quality pass; user: sharp colours that contrast with the tools and the environment) effect
-- colours per tool: never the pile's green or the cleared floor's pale yellow; a dark ring under every burst
local FX_COLOR: { [string]: Color3 } = {
	CashBucket = Color3.fromRGB(255, 64, 64),
	LuckyDie = Color3.fromRGB(255, 36, 72),
	BillRake = Color3.fromRGB(255, 45, 149), -- (A, 2026-11-27 round 6: orange and yellow vanished on the floor)
	BandMagnet = Color3.fromRGB(0, 229, 255), -- electric cyan (round 6)
	IndustrialVacuum = Color3.fromRGB(255, 255, 255), -- air, not pink sparkles (round 6)
	DominoChip = Color3.fromRGB(224, 64, 255),
	JackpotGauntlet = Color3.fromRGB(138, 0, 255), -- deep purple (round 6)
}
local FX_DARK = Color3.fromRGB(42, 10, 85)
local MAGNET_RING = Color3.fromRGB(255, 45, 85)
local HOSE = Color3.fromRGB(42, 41, 47) -- palette colour of the industrial vacuum's hose
local TEX_STREAK = "rbxassetid://122941700814757"
local SND = {
	WhooshA = "rbxassetid://9120711836", -- Creator Store (licensed), also used by the logo intro
	WhooshB = "rbxassetid://9120714219",
	Zap = "rbxassetid://9116274415",
}
local TOOL_BOOST = HandGrips.ToolBoost -- (B, 2026-11-21) bigger in first person, readable on phones
local VIEW_SCALE = 0.48 * TOOL_BOOST
-- viewmodel placement in camera space (bottom right); the tool points along its -Z
local VIEW: { [string]: CFrame } = {
	-- (B, 2026-11-21, record B-2026-11-21-bigger-viewmodels) the tools are 1.4x bigger (TOOL_BOOST): the long ones sit higher
	-- so their heads stay on screen, the big ones further out and to the side so they do not cover the crosshair
	CroupierPaddle = CFrame.new(0.85, -0.62, -1.75) * CFrame.Angles(math.rad(-14), math.rad(20), 0),
	CashBucket = CFrame.new(1.0, -0.2, -2.2) * CFrame.Angles(math.rad(8), math.rad(-20), 0),
	LuckyDie = CFrame.new(0.95, -0.75, -2.1) * CFrame.Angles(math.rad(15), math.rad(-25), 0),
	-- (B, 2026-11-21) a little higher and further out (it was 0.95, -1.05, -1.4), so the hand on the shaft is in view
	BillRake = CFrame.new(0.85, -0.5, -1.55) * CFrame.Angles(math.rad(-14), math.rad(16), 0), -- (A, 2026-11-27 round 2: 0.3 closer, it read small)
	BillVacuum = CFrame.new(1.1, -0.86, -2.6) * CFrame.Angles(math.rad(-2), math.rad(-12), 0),
	BandMagnet = CFrame.new(1.2, -0.12, -2.8) * CFrame.Angles(math.rad(-5), math.rad(-15), 0), -- (A, 2026-11-27: smaller, raised, so it fits the view)
	-- (B, 2026-11-21) a little further out (it was 0.85, -0.6, -1.6), so the hand on its top handle does not hide the nozzle
	IndustrialVacuum = CFrame.new(0.62, -0.28, -2.05) * CFrame.Angles(math.rad(6), math.rad(10), 0), -- (A, 2026-11-27 round 2: was mostly off-screen)
	DominoChip = CFrame.new(1.0, -0.9, -2.15) * CFrame.Angles(math.rad(10), math.rad(-15), 0),
	-- Black Market gauntlet (B, 2026-11-20): worn on the right hand, the reels and the crystal in view (GauntletFx animates it)
	JackpotGauntlet = CFrame.new(0.85, -0.7, -1.9) * CFrame.Angles(math.rad(30), math.rad(-10), math.rad(-6)), -- (A, 2026-11-27 round 2: bigger and higher, the end-game tool)
}
-- (Agent A, 2026-11-17, record A-2026-11-17-glow-tool-rhythm-furnace; user: the cash taken must keep a constant rhythm tied
-- to the tool's motion) Box 0.38 -> 0.5 and Strip 0.45 -> 0.6: the paddle's sweep and the rake's pull now last as long
-- as their pickups (RHYTHM below, actionCF).
local ACTION_TIME: { [string]: number } = { Box = 0.5, Scoop = 0.5, Strip = 0.6, Around = 0.5, Chain = 0.6 } -- (A, 2026-11-27: Scoop and Around 0.42/0.4 -> 0.5 for the keyed motions)
local MAGNET_SNAP = 0.14 -- s: the magnet's forward snap, when its ground wave fires (A, 2026-11-27)
-- The pulse tools' pickups follow the tool's motion (Agent A, 2026-11-17): MountainGrab's PredictPickup gets a rhythm, so
-- the banknotes leave the pile evenly over Span seconds from Start, in the order the tool passes them, with a snap each.
--   Sweep: from the player's right to the left, like the paddle's sweep. Far: the far end first, as the rake pulls in.
--   Near: nearest first (the bucket's dip, the magnet's kick).
local RHYTHM: { [string]: { Start: number, Span: number, Order: string } } = {
	CroupierPaddle = { Start = 0.04, Span = 0.3, Order = "Sweep" },
	CashBucket = { Start = 0.16, Span = 0.14, Order = "Near" }, -- (A, 2026-11-27) at the dive's contact
	BillRake = { Start = 0.15, Span = 0.3, Order = "Far" }, -- (A, 2026-11-27) the drag after the plunge
	BandMagnet = { Start = 0.16, Span = 0.2, Order = "Near" },
	JackpotGauntlet = { Start = 0.16, Span = 0.18, Order = "Near" }, -- (A, 2026-11-27) at the punch's contact -- the fingers close on the cluster (B, 2026-11-20)
}
-- baked clips: which loop, which one follows another
local LOOPS: { [string]: boolean } = { Idle = true, ["1_Pronto"] = true, ["3_Aspirazione"] = true, Volo = true }
local NEXT: { [string]: string } = { Equip = "Idle", ["2_Avvio"] = "3_Aspirazione", ["4_Arresto"] = "1_Pronto", Lancio = "Ritorno", Ritorno = "Idle" }
local FIRST_CLIP: { [string]: string } = { LuckyDie = "Equip", BillVacuum = "1_Pronto", DominoChip = "Equip" }

local pileRay = RaycastParams.new()
pileRay.FilterType = Enum.RaycastFilterType.Include
pileRay.FilterDescendantsInstances = { mountain }
-- client prediction (Agent A, 2026-11-13, user: the money must fly at the click): the same shapes as the server
local toolOverlap = OverlapParams.new()
toolOverlap.FilterType = Enum.RaycastFilterType.Include
toolOverlap.FilterDescendantsInstances = { mountain }
local STREAM_TICK = 0.1 -- s between two stream predictions (the server's stream tick)
local PRESS_EARLY = 0.25 -- s: a press this early still pulses once the cooldown ends (as the server used to buffer it)

local fxFolder = Instance.new("Folder")
fxFolder.Name = "WH_ToolFx"
fxFolder.Parent = workspace

local function groundBelow(at: Vector3): Vector3
	local skip: { Instance } = { fxFolder, camera }
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(skip, p.Character)
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = skip
	local hit = workspace:Raycast(at + Vector3.new(0, 1, 0), Vector3.new(0, -14, 0), params)
	return if hit then hit.Position else at
end

----------------------------------------------------------------------------------------------------
-- State helpers
----------------------------------------------------------------------------------------------------

local currentId = HAND
local currentDef: ToolConfig.ToolDef? = nil
local currentStats: { [string]: number } = {}
local holding = false
local touchToggle = false
local localNext = 0 -- next local pulse (mirrors the server's cooldown for the instant feedback)
local actionAt = -10
local lastAimSent = 0
local lastAim = Vector3.new(0, 0, -1)
local hideFrom, hideTo = 0, 0 -- the chip leaves the hand while it flies
local pulseQueued = false -- pressed shortly before the cooldown ended: pulse when it ends
local streamCredit, streamTickAt, streamCreditAt = 0, 0, 0 -- the stream prediction's items per second (the server's credit)

-- a tool's stats with a player's upgrade levels (LoopState publishes them as Up_<UpgradeId> on every player)
local function statsOf(who: Player, id: string): { [string]: number }
	-- Studio: the ReplicatedStorage attribute DevToolLevel forces one level on every upgrade, as on the server
	local dev = if RunService:IsStudio() then ReplicatedStorage:GetAttribute("DevToolLevel") else nil
	-- (A, 2026-12-22, record A-2026-12-22-phone-hud-layout) the MAX TOOL's lent tool: every upgrade at its last level, as
	-- ToolSystem's statsFor
	local phoneHud = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PhoneHud")) :: any
	local lent = phoneHud.On and who:GetAttribute("LentTool") == id
	local s = ToolConfig.StatsFor(id, function(upgradeId: string): number
		if lent then
			return phoneHud.LENT_LEVEL
		elseif typeof(dev) == "number" then
			return math.floor(dev)
		end
		local v = who:GetAttribute("Up_" .. upgradeId)
		return if typeof(v) == "number" then v else 1
	end, ToolConfig.CurrentYield()) -- co-op share of every grab, the same as the server's (2026-11-15)
	-- (A, 2026-12-03, record A-2026-12-03-eight-item-list) a won raid's / juggernaut's GRAB SPEED reward (BuffGrabSpeed,
	-- EventBuffService), exactly as ToolSystem's statsFor applies it on the server
	local m = who:GetAttribute("BuffGrabSpeed")
	if typeof(m) == "number" and m > 1.0001 and m < 10 then
		local b = table.clone(s)
		if b.Cooldown then
			b.Cooldown /= m
		end
		if b.Interval then
			b.Interval /= m
		end
		if b.ItemsPerSecond then
			b.ItemsPerSecond *= m
		end
		return b
	end
	return s
end

local function owned(): { [string]: boolean }
	local set: { [string]: boolean } = { [HAND] = true }
	local raw = player:GetAttribute("ToolsOwned")
	if typeof(raw) == "string" then
		for id in raw:gmatch("[^,]+") do
			set[id] = true
		end
	end
	return set
end

-- the main menu, or a cutscene (BurnMachineAnimator's evolution shot): no tool in view, no tool input
local function inMenu(): boolean
	-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) + the rack viewer (InRackView: set only by StarterPlayerScripts/
	-- RackViewer, which runs only with ReleaseFlags.RackV2): no tool in view, no tool input while it frames the rack
	return player:GetAttribute("InMenu") == true or player:GetAttribute("InCutscene") == true or player:GetAttribute("InRackView") == true
end

-- a weapon is in the hand (WeaponSystem / WeaponController, 2026-11-16): the tool is put away and takes no input
local function weaponOut(): boolean
	-- (A, 2026-12-13, record A-2026-12-13-throwable-slot) the PIGGY POP in hand (PiggyPopClient's client-only attribute
	-- PiggyArmed) puts the tool away the same way: no view, no use
	return player:GetAttribute("WeaponOut") == true or player:GetAttribute("PiggyArmed") == true
end

local function alive(): (Vector3?, BasePart?)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return nil, nil
	end
	local head = character and character:FindFirstChild("Head")
	return (if head and head:IsA("BasePart") then head.Position else root.Position + Vector3.new(0, 1.5, 0)), root
end

-- MountainGrab's prediction (Agent A, 2026-11-13): hides the items and flies them at once; the server's answer settles
-- them (PredictPickup, a BindableFunction on the MountainGrab script)
local EconomyKindOf = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Economy")).KindOf
local predictFn: BindableFunction? = nil
-- rhythm (Agent A, 2026-11-17): how the items leave the pile (see RHYTHM; { Flow = true, Rate } for the streams)
local function predict(parts: { BasePart }, count: number, withRequest: boolean, rhythm: { [string]: any }?): ({ BasePart }, number?)
	if count < 1 or #parts == 0 then
		return {}, nil
	end
	if not predictFn then
		local scripts = player:FindFirstChild("PlayerScripts")
		local grab = scripts and scripts:FindFirstChild("MountainGrab")
		local f = grab and grab:FindFirstChild("PredictPickup")
		predictFn = if f and f:IsA("BindableFunction") then f else nil
	end
	local fn = predictFn
	if not fn then
		return {}, nil
	end
	local ok, chosen, requestId, delays = pcall(function()
		return fn:Invoke(parts, count, withRequest, rhythm)
	end)
	if not ok or typeof(chosen) ~= "table" then
		return {}, nil
	end
	if #chosen > 0 and currentDef then
		local tier = MoneyRush.TierOf(currentDef.Id)
		if typeof(delays) == "table" then
			-- (Agent A, 2026-11-17) the money rush leaves with each banknote, at the tool's rhythm
			for i, part in chosen do
				local pos, kind = part.Position, EconomyKindOf(part.Name)
				task.delay(delays[i] or 0, function()
					MoneyRush.Positions({ pos }, tier, kind)
				end)
			end
		else
			MoneyRush.Pickups(chosen, tier) -- money rush: extra money into the tool
		end
	end
	return chosen, if typeof(requestId) == "number" then requestId else nil
end
local function slotIds(parts: { BasePart }): { number }
	local ids = table.create(#parts)
	for i, p in parts do
		ids[i] = p:GetAttribute("Slot") :: number
	end
	return ids
end

local function newPart(name: string, size: Vector3, cf: CFrame, color: Color3, transparency: number, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Transparency = transparency
	if shape then
		p.Shape = shape
	end
	p.Parent = fxFolder
	return p
end

local function fadeOut(p: BasePart, time: number, props: { [string]: any }?)
	local goal: { [string]: any } = { Transparency = 1 }
	if props then
		for k, v in props do
			goal[k] = v
		end
	end
	local t = TweenService:Create(p, TweenInfo.new(time, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), goal)
	t.Completed:Once(function()
		p:Destroy()
	end)
	t:Play()
end

----------------------------------------------------------------------------------------------------
-- Sounds
----------------------------------------------------------------------------------------------------

local sfxGroup = SoundService:FindFirstChild("SFX")
-- User 2026-11-17 (Agent A, record A-2026-11-17-light-sound-vault-count): the tools' own sound effects quieter, so the
-- banknotes' sound leads (MountainGrab, CASH_SOUND_GAIN 1.6). On the whooshes / zap, the dice clinks, the chip's landing
-- and the vacuums' loop; not on the purchase cascade.
local TOOL_SOUND_GAIN = 0.5
local function playSound(id: string?, source: Instance?, volume: number, speed: number, at: BasePart?)
	local sound = Instance.new("Sound")
	if source and source:IsA("Sound") then
		sound.SoundId = source.SoundId
	elseif id then
		sound.SoundId = id
	else
		return
	end
	sound.Volume = volume
	sound.PlaybackSpeed = speed * Feedback.pitch()
	if sfxGroup and sfxGroup:IsA("SoundGroup") then
		sound.SoundGroup = sfxGroup
	end
	if at then
		sound.RollOffMode = Enum.RollOffMode.InverseTapered
		sound.RollOffMinDistance = 8
		sound.RollOffMaxDistance = 70
		sound.Parent = at
	else
		sound.Parent = SoundService
	end
	sound:Play()
	sound.Ended:Once(function()
		sound:Destroy()
	end)
	task.delay(6, function()
		if sound.Parent then
			sound:Destroy()
		end
	end)
end

-- Per-use sounds (B 2026-11-17, user: "sound effect ai tool soddisfacenti che non vadano a sovrastare il rumore delle
-- banconote"; answers: casino style, on each use only). Short casino foley in layers (a smack or clack, the body, a soft
-- air whoosh); no paper sounds, which would mask the banknotes. Levels measured in Play (PlaybackLoudness x Volume x
-- group): after TOOL_SOUND_GAIN each tool's loudest layer peaks at about 30-33, against 55-115 for the banknote snaps and
-- about 41-45 for their clink (MountainGrab, CASH_SOUND_GAIN), so the money always leads.
-- Creator Store, Roblox-licensed, Courtesy of Pro Sound Effects.
local USE_SND = {
	Chips1 = "rbxassetid://9114551884", -- Gambling Chips 1 (SFX)
	Chips2 = "rbxassetid://9114551970", -- Gambling Chips 2 (SFX)
	Smack = "rbxassetid://9114126100", -- Dominoes Smack 11 (SFX)
	Coins = "rbxassetid://9113704271", -- Candy Machine Coin Drops Insert Vending 7 (SFX)
	DiceShake = "rbxassetid://9114073812", -- Dice Roll Roll On Pavement 8 (SFX)
	DiceRoll = "rbxassetid://9114073627", -- Dice Roll Roll On Pavement 4 (SFX)
	Ring = "rbxassetid://9116682514", -- Metal Impacts 7 (SFX): glass objects, high-end, ringy
	-- (Agent A, 2026-11-27, tools quality pass: 5 of 8 tools shared the same 4 sounds) one signature voice per tool,
	-- same licence; peaks measured silently in Edit (AudioAnalyzer): Pan 0.68 at 0.03 s, Scrape 0.36 at 0.23 s,
	-- Charge 0.14 at 0.93 s, Servo 0.45 (bursts from 0.07 s)
	Pan = "rbxassetid://9117197405", -- Pan Drop Various Metal Pans Hit Wood Floor 2 (SFX): the bucket's and the fist's metal tonk
	-- (A, 2026-11-29 sound pass) Charge / Servo / Scrape dropped (sci-fi / not money sounds); licensed replacements:
	Ratchet = "rbxassetid://9120956051", -- Wood Ratchet 5 (SFX): the gauntlet's lever (starts 0.12 s)
	PaperMove = "rbxassetid://9113728057", -- Cash Movement 3 Paper Movement (SFX): the rake's drag (starts 0.43 s)
}
-- Volume is before TOOL_SOUND_GAIN; Offset skips a file's lead-in (seconds); Stop fades the layer out after that many
-- seconds; Ids alternate (never the same take twice in a row)
type UseLayer = { Ids: { string }, Volume: number, Speed: number, Delay: number?, Offset: number?, Stop: number? }
local USE_LAYERS: { [string]: { UseLayer } } = {
	CroupierPaddle = { -- the paddle slaps the felt, the chips clack, a light swish
		{ Ids = { USE_SND.Smack }, Volume = 0.4, Speed = 0.9 },
		{ Ids = { USE_SND.Chips2, USE_SND.Chips1 }, Volume = 1.4, Speed = 1.0, Delay = 0.035 },
		{ Ids = { SND.WhooshA }, Volume = 0.16, Speed = 1.3 },
	},
	-- (Agent A, 2026-11-27, tools quality pass) each use is timed to its motion (actionCF KEYS): a wind-up voice, the
	-- tool's own impact at the contact, then the casino layer. Levels stay under the banknotes (TOOL_SOUND_GAIN)
	CashBucket = { -- a swish as it tips back, a metal tonk and a chip clunk as it dives in (0.16 s), the coins
		{ Ids = { SND.WhooshB }, Volume = 0.16, Speed = 0.85 },
		{ Ids = { USE_SND.Chips2 }, Volume = 0.8, Speed = 0.85, Delay = 0.15 }, -- (A, 2026-11-29 sound pass) was the metal Pan tonk
		{ Ids = { USE_SND.Chips1 }, Volume = 1.35, Speed = 0.8, Delay = 0.16 },
		{ Ids = { USE_SND.Coins }, Volume = 0.48, Speed = 1.12, Delay = 0.2, Stop = 0.5 },
	},
	LuckyDie = { -- a dice shake, then the roll, then the coins where it lands
		{ Ids = { USE_SND.DiceShake }, Volume = 1.0, Speed = 1.05 },
		{ Ids = { USE_SND.DiceRoll }, Volume = 1.7, Speed = 1.1, Delay = 0.06, Stop = 0.5 },
		{ Ids = { USE_SND.Coins }, Volume = 0.4, Speed = 1.2, Delay = 0.3, Stop = 0.45 },
	},
	BillRake = { -- a swish as it lifts, a wooden tock as the tines bite (0.14 s), the drag, a row of chips at the end
		{ Ids = { SND.WhooshA }, Volume = 0.16, Speed = 0.75 },
		{ Ids = { USE_SND.Smack }, Volume = 0.5, Speed = 0.7, Delay = 0.14 },
		{ Ids = { USE_SND.PaperMove }, Volume = 1.2, Speed = 1.0, Offset = 0.43, Delay = 0.15, Stop = 0.35 }, -- (A, 2026-11-29 sound pass) was the chair scrape
		{ Ids = { USE_SND.Chips2 }, Volume = 1.0, Speed = 0.85, Delay = 0.3 },
	},
	BandMagnet = { -- an electric charge while it pulls back, then at the snap (0.14 s) a deep thunk, the bright ring, a crackle
		{ Ids = { USE_SND.Smack }, Volume = 0.45, Speed = 0.6, Delay = 0.13 },
		{ Ids = { USE_SND.Ring }, Volume = 1.6, Speed = 1.0, Offset = 0.34, Stop = 0.55, Delay = 0.14 },
		{ Ids = { USE_SND.Chips1 }, Volume = 1.2, Speed = 1.0, Delay = 0.18 }, -- (A, 2026-11-29 sound pass) magnetic clack + chips replace the charge and zap
	},
	DominoChip = { -- a chip flicked off the thumb with a bright ting, a whoosh as it leaves the hand (0.28 s)
		{ Ids = { USE_SND.Chips1 }, Volume = 1.5, Speed = 1.4 },
		{ Ids = { USE_SND.Ring }, Volume = 0.9, Speed = 1.7, Offset = 0.36, Stop = 0.25, Delay = 0.02 },
		{ Ids = { SND.WhooshB }, Volume = 0.28, Speed = 1.25, Delay = 0.2 },
	},
	JackpotGauntlet = { -- a servo whirr as the fist cocks back, a heavy metal punch (0.16 s), coins pouring in; GauntletFx adds the reel ticks and the 777
		{ Ids = { USE_SND.Ratchet }, Volume = 0.35, Speed = 1.0, Offset = 0.12, Stop = 0.45 }, -- (A, 2026-11-29 sound pass) was the servo
		{ Ids = { USE_SND.Smack }, Volume = 0.7, Speed = 0.55, Delay = 0.15 },
		{ Ids = { USE_SND.Pan }, Volume = 0.3, Speed = 0.75, Delay = 0.15, Stop = 0.3 },
		{ Ids = { USE_SND.Coins }, Volume = 0.6, Speed = 1.0, Delay = 0.2, Stop = 0.55 },
	},
}
-- (Agent A, 2026-11-27 round 2: the bare hand's grab had no sound of its own) a swish as it goes, a chip pat at the cash
local HAND_SWISH: UseLayer = { Ids = { SND.WhooshA }, Volume = 0.14, Speed = 1.25 }
local HAND_PAT: UseLayer = { Ids = { USE_SND.Chips1, USE_SND.Chips2 }, Volume = 1.0, Speed = 1.1 } -- (A, 2026-11-29 sound pass) alternates Chips1/Chips2
task.spawn(function() -- preload, so the first use is not late
	local list: { Instance } = {}
	for _, id in USE_SND do
		local s = Instance.new("Sound")
		s.SoundId = id
		table.insert(list, s)
	end
	pcall(function()
		game:GetService("ContentProvider"):PreloadAsync(list)
	end)
end)

local lastUseId: { [string]: string } = {}
local function playUseLayer(key: string, layer: UseLayer, scale: number, at: BasePart?)
	if at and not at.Parent then
		return
	end
	local ids = layer.Ids
	local index = math.random(1, #ids)
	if #ids > 1 and ids[index] == lastUseId[key] then
		index = index % #ids + 1
	end
	lastUseId[key] = ids[index]
	local sound = Instance.new("Sound")
	sound.SoundId = ids[index]
	sound.Volume = layer.Volume * scale
	sound.PlaybackSpeed = layer.Speed * Feedback.pitch()
	if sfxGroup and sfxGroup:IsA("SoundGroup") then
		sound.SoundGroup = sfxGroup
	end
	if at then
		sound.RollOffMode = Enum.RollOffMode.InverseTapered
		sound.RollOffMinDistance = 8
		sound.RollOffMaxDistance = 70
		sound.Parent = at
	else
		sound.Parent = SoundService
	end
	sound.TimePosition = layer.Offset or 0
	sound:Play()
	if layer.Stop then
		task.delay(layer.Stop, function()
			if sound.Parent and sound.IsPlaying then
				TweenService:Create(sound, TweenInfo.new(0.12), { Volume = 0 }):Play()
			end
		end)
	end
	sound.Ended:Once(function()
		sound:Destroy()
	end)
	task.delay(4, function()
		if sound.Parent then
			sound:Destroy()
		end
	end)
end

local function toolSound(def: ToolConfig.ToolDef, at: BasePart?)
	local layers = USE_LAYERS[def.Id]
	if not layers then
		return
	end
	local scale = (if at then 0.6 else 1) * TOOL_SOUND_GAIN
	for i, layer in layers do
		local key = def.Id .. i
		if layer.Delay and layer.Delay > 0 then
			task.delay(layer.Delay, playUseLayer, key, layer, scale, at)
		else
			playUseLayer(key, layer, scale, at)
		end
	end
end

local function diceSound(at: BasePart?)
	toolSound(ToolConfig.ById.LuckyDie, at)
end

-- the vacuums' running sound, own only. The bill vacuum: a coin loop.
-- The industrial vacuum (B 2026-11-17, user: "cambia il suono dell'industrial vacuum e rendilo piu majestic"):
--   - press: a big turbine spool-up;
--   - while held: a deep rocket-engine roar with a glowing, heavenly glass shimmer (both fade in; a random start
--     in the long files each time);
--   - release: a large-machine wind-down.
-- Creator Store, Roblox-licensed, Courtesy of Pro Sound Effects. Levels measured silently in Edit (AudioAnalyzer
-- PeakLevel x Volume x TOOL_SOUND_GAIN):
--   - spool-up peak about 0.17, roar about 0.06, shimmer about 0.025, wind-down about 0.12;
--   - against about 0.8 for a banknote snap and 0.4 for a riffle snap (MountainGrab).
type StreamLayer = { Id: string, Volume: number, Speed: number, FadeIn: number? }
local MAJESTIC_START: StreamLayer = { Id = "rbxassetid://9116988592", Volume = 0.58, Speed = 0.95 } -- Motor Wind Up 1 (SFX)
local MAJESTIC_LOOPS: { StreamLayer } = {
	{ Id = "rbxassetid://9119414091", Volume = 0.35, Speed = 0.92, FadeIn = 0.9 }, -- (A, 2026-11-29 sound pass) 0.5 -> 0.35, cash leads -- Spaceship Interior Rocket Engine Constant 1 (SFX)
	{ Id = "rbxassetid://9125605298", Volume = 0.17, Speed = 1, FadeIn = 1.4 }, -- Heavenly Tone Constant Glowing Glassy Ringing 1 (SFX)
}
local MAJESTIC_STOP: StreamLayer = { Id = "rbxassetid://9116983706", Volume = 0.63, Speed = 0.95 } -- Motor Wind- Down 1 (SFX)
task.spawn(function() -- preload, so the first press is not late
	local list: { Instance } = {}
	for _, layer in { MAJESTIC_START, MAJESTIC_STOP, MAJESTIC_LOOPS[1], MAJESTIC_LOOPS[2] } do
		local s = Instance.new("Sound")
		s.SoundId = layer.Id
		table.insert(list, s)
	end
	pcall(function()
		game:GetService("ContentProvider"):PreloadAsync(list)
	end)
end)

local function streamSound(id: string, volume: number, speed: number, looped: boolean): Sound
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Looped = looped
	s.Volume = volume
	s.PlaybackSpeed = speed * Feedback.pitch() -- (one fresh pitch per stream start)
	if sfxGroup and sfxGroup:IsA("SoundGroup") then
		s.SoundGroup = sfxGroup
	end
	s.Parent = SoundService
	return s
end
local function fadeAndDestroy(s: Sound, time: number)
	local t = TweenService:Create(s, TweenInfo.new(time), { Volume = 0 })
	t.Completed:Once(function()
		s:Destroy()
	end)
	t:Play()
end

local streamLoops: { Sound } = {}
local streamStart: Sound? = nil -- the industrial vacuum's spool-up, cut short on a quick release
local streamMajestic = false
local function setStreamSound(on: boolean, def: ToolConfig.ToolDef?)
	if on and #streamLoops == 0 then
		if def and def.Id == "IndustrialVacuum" then
			streamMajestic = true
			local start = streamSound(MAJESTIC_START.Id, MAJESTIC_START.Volume * TOOL_SOUND_GAIN, MAJESTIC_START.Speed, false)
			start:Play()
			start.Ended:Once(function()
				start:Destroy()
			end)
			streamStart = start
			for _, layer in MAJESTIC_LOOPS do
				local s = streamSound(layer.Id, 0, layer.Speed, true)
				s.TimePosition = math.random() * 20
				s:Play()
				TweenService:Create(s, TweenInfo.new(layer.FadeIn or 0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					Volume = layer.Volume * TOOL_SOUND_GAIN,
				}):Play()
				table.insert(streamLoops, s)
			end
		else
			streamMajestic = false
			local src = soundsFolder:FindFirstChild("MachineCoinsLoop")
			if src and src:IsA("Sound") then
				local s = streamSound(src.SoundId, 0.22 * TOOL_SOUND_GAIN, 1.05, true)
				s:Play()
				table.insert(streamLoops, s)
			end
		end
	elseif not on and #streamLoops > 0 then
		local list = streamLoops
		streamLoops = {}
		for _, s in list do
			fadeAndDestroy(s, if streamMajestic then 0.35 else 0.25)
		end
		if streamMajestic then
			local start = streamStart
			if start and start.Parent and start.IsPlaying then
				fadeAndDestroy(start, 0.3)
			end
			local stop = streamSound(MAJESTIC_STOP.Id, MAJESTIC_STOP.Volume * TOOL_SOUND_GAIN, MAJESTIC_STOP.Speed, false)
			stop:Play()
			stop.Ended:Once(function()
				stop:Destroy()
			end)
		end
		streamStart = nil
		streamMajestic = false
	end
end

----------------------------------------------------------------------------------------------------
-- Baked clips (GltfNodeAnim): one player per animated model copy
----------------------------------------------------------------------------------------------------

type ClipPlayer = { Anim: any, Rig: any, Pose: any, A: any, B: any, Clip: string?, T: number, Prev: string?, PrevT: number, Fade: number, Speed: number? }
local animCache: { [string]: any } = {}
local function animFor(id: string): any?
	local cached = animCache[id]
	if cached ~= nil then
		return if cached then cached else nil
	end
	local data = ToolModels.DataFor(id)
	local ok, a = false, nil
	if data then
		ok, a = pcall(GltfNodeAnim.new, data)
	end
	animCache[id] = if ok and a then a else false
	return if ok then a else nil
end

local function newPlayer(model: Model, id: string): ClipPlayer?
	local a = animFor(id)
	if not a then
		return nil
	end
	local rig = a.BuildRig(model)
	if not rig then
		return nil
	end
	return { Anim = a, Rig = rig, Pose = a.NewPose(), A = a.NewPose(), B = a.NewPose(), Clip = nil, T = 0, Prev = nil, PrevT = 0, Fade = 1 }
end

-- speed: a quicker clip when the next action comes sooner than the clip lasts (Agent A, 2026-11-13: maxed tools)
local function play(p: ClipPlayer?, clip: string?, speed: number?)
	if not p or not clip or not p.Anim.Clips[clip] then
		return
	end
	if p.Clip == clip and LOOPS[clip] then
		return
	end
	p.Prev, p.PrevT = p.Clip, p.T
	p.Clip, p.T = clip, 0
	p.Fade = if p.Prev then 0 else 1
	p.Speed = speed or 1
end

-- advances the clip(s) and places the rig's parts (the model's PrimaryPart must already be where it belongs)
local function stepPlayer(p: ClipPlayer, dt: number)
	local clips = p.Anim.Clips
	if p.Clip then
		local d = clips[p.Clip].Duration
		p.T += dt * (p.Speed or 1)
		if LOOPS[p.Clip] then
			if d > 0 then
				p.T %= d
			end
		elseif p.T >= d then
			p.T = d
			local nxt = NEXT[p.Clip]
			if nxt and clips[nxt] then
				play(p, nxt)
			end
		end
	end
	if p.Prev and p.Fade < 1 then
		local d = clips[p.Prev].Duration
		p.PrevT = if LOOPS[p.Prev] and d > 0 then (p.PrevT + dt) % d else math.min(p.PrevT + dt, d)
		p.Fade = math.min(1, p.Fade + dt / 0.12)
	end
	local a = p.Anim
	if p.Clip then
		a.Sample(p.A, p.Clip, p.T)
		if p.Prev and p.Fade < 1 then
			a.Sample(p.B, p.Prev, p.PrevT)
			a.Blend(p.B, p.A, p.Fade, p.Pose)
		else
			a.CopyPose(p.A, p.Pose)
		end
	else
		a.ResetPose(p.Pose)
	end
	a.Apply(p.Rig, p.Pose)
end

----------------------------------------------------------------------------------------------------
-- Effects (shared by own and other players' tools)
----------------------------------------------------------------------------------------------------

-- a flat ring of neon dots that goes from `from` to `to` radius (pull: shrinking, impact: growing)
local function ring(centre: Vector3, from: number, to: number, time: number, color: Color3, dots: number?, size: number?)
	local n = dots or 24
	local partsList: { BasePart } = {}
	for i = 1, n do
		partsList[i] = newPart("RingDot", Vector3.new(1, 1, 1) * (size or 0.35), CFrame.new(centre), color, 0.1, Enum.PartType.Ball)
	end
	local start = os.clock()
	local conn: RBXScriptConnection
	conn = RunService.RenderStepped:Connect(function()
		local t = math.clamp((os.clock() - start) / time, 0, 1)
		local r = from + (to - from) * (1 - (1 - t) ^ 2)
		for i, p in partsList do
			local a = i / n * math.pi * 2 + t * 1.5
			p.CFrame = CFrame.new(centre + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r))
			p.Transparency = 0.1 + 0.9 * t
		end
		if t >= 1 then
			conn:Disconnect()
			for _, p in partsList do
				p:Destroy()
			end
		end
	end)
end

local function flashDisc(at: Vector3, diameter: number, color: Color3, time: number)
	local p = newPart("Flash", Vector3.new(0.15, diameter * 0.4, diameter * 0.4), CFrame.new(at) * CFrame.Angles(0, 0, math.rad(90)), color, 0.15, Enum.PartType.Cylinder)
	fadeOut(p, time, { Size = Vector3.new(0.15, diameter, diameter) })
end

-- (Agent A, 2026-11-27 round 3: rings of red dots read as beads or cherries) gold bill chips: flat, spinning and
-- fading; outward from a point, or toward a point (pulled in). In a do-block: the script is near Luau's 200-local limit.
local cashChips: (Vector3, number, number, Vector3?, number?, number?) -> ()
do
	local CHIP_GOLD = Color3.fromRGB(255, 210, 31)
	local CHIP_GREEN = Color3.fromRGB(22, 182, 74) -- (round 6: gold alone read as confetti on the yellow floor) every other chip a bill green
	local chipRng = Random.new()
	cashChips = function(from: Vector3, count: number, spread: number, toward: Vector3?, time: number?, size: number?)
		local life = time or 0.4
		local k = size or 1
		-- (Agent A, 2026-11-27, user: nothing flies over the view) an outward spray never comes at the camera: the part of
		-- a chip's direction that points at the camera is turned away (a near chip read as a big gold card over the view)
		local back = workspace.CurrentCamera.CFrame.Position - from
		back = Vector3.new(back.X, 0, back.Z)
		back = if back.Magnitude > 0.01 then back.Unit else Vector3.zero
		for i = 1, count do
			local a = (i / count) * math.pi * 2 + chipRng:NextNumber(-0.3, 0.3)
			local out = Vector3.new(math.cos(a), 0, math.sin(a)) * spread * chipRng:NextNumber(0.6, 1)
			local facing = out:Dot(back)
			if facing > 0 then
				out -= back * facing * 1.8
			end
			local start = if toward then from + out * 0.6 else from
			local goal = if toward then toward + Vector3.new(chipRng:NextNumber(-0.25, 0.25), chipRng:NextNumber(-0.2, 0.2), chipRng:NextNumber(-0.25, 0.25)) else from + out + Vector3.new(0, spread * chipRng:NextNumber(0.5, 0.9), 0)
			local p = newPart("CashChip", Vector3.new(0.42, 0.05, 0.24) * k, CFrame.new(start) * CFrame.Angles(chipRng:NextNumber(0, 6.3), chipRng:NextNumber(0, 6.3), 0), if i % 2 == 0 then CHIP_GOLD else CHIP_GREEN, 0)
			local spin = CFrame.Angles(chipRng:NextNumber(3, 6), chipRng:NextNumber(3, 6), 0)
			TweenService:Create(p, TweenInfo.new(life, Enum.EasingStyle.Quad, if toward then Enum.EasingDirection.In else Enum.EasingDirection.Out), { CFrame = CFrame.new(goal) * spin }):Play()
			task.delay(life * 0.6, fadeOut, p, life * 0.4)
		end
	end
end

-- (Agent A, 2026-11-27, tools quality pass) an impact that reads on the green pile and the yellow floor: a dark disc
-- under a bright ring that snaps out, and a spray of gold and white sparks (one Emit, no running emitter)
local function burst(at: Vector3, radius: number, color: Color3, chips: number)
	-- (first Play check: full discs of the tool's radius covered the pile like a puddle) a small core that pops and
	-- fades fast, a faint dark disc, and a ring of dots that runs out to the radius as the shock
	local flat = CFrame.new(at + Vector3.new(0, 0.1, 0)) * CFrame.Angles(0, 0, math.rad(90))
	local dark = newPart("BurstDark", Vector3.new(0.08, radius * 0.4, radius * 0.4), flat, FX_DARK, 0.3, Enum.PartType.Cylinder)
	dark.Material = Enum.Material.SmoothPlastic
	fadeOut(dark, 0.3, { Size = Vector3.new(0.08, radius * 1.5, radius * 1.5) })
	-- (round 2: still too small on the busy pile) a white flash first, then the tool's colour and bigger dots
	local flash = newPart("BurstFlash", Vector3.new(0.16, radius * 0.5, radius * 0.5), flat * CFrame.new(0.07, 0, 0), Color3.new(1, 1, 1), 0, Enum.PartType.Cylinder)
	fadeOut(flash, 0.07, { Size = Vector3.new(0.16, radius * 0.8, radius * 0.8) }) -- (round 6: read as a pale puff)
	local core = newPart("BurstCore", Vector3.new(0.14, radius * 0.3, radius * 0.3), flat * CFrame.new(0.05, 0, 0), color, 0.05, Enum.PartType.Cylinder)
	fadeOut(core, 0.2, { Size = Vector3.new(0.14, radius * 1.1, radius * 1.1) })
	cashChips(at + Vector3.new(0, 0.3, 0), math.clamp(math.floor(radius * 3), 8, 16), radius * 0.9)
	-- (A, 2026-11-28, record A-2026-11-28-chip-effects) one shared spark emitter for every burst, made once: it is moved,
	-- then Emit (its sparks live in world space, so the next move does not carry them). Was a new Attachment +
	-- ParticleEmitter per burst, destroyed after 1 s.
	local shared = workspace.Terrain:FindFirstChild("WH_BurstSparks")
	local sharedPe = shared and shared:FindFirstChildOfClass("ParticleEmitter")
	if shared and shared:IsA("Attachment") and sharedPe then
		shared.WorldPosition = at + Vector3.new(0, 0.3, 0)
		sharedPe:Emit(math.floor(chips * 1.5))
		return
	end
	local a = Instance.new("Attachment")
	a.Name = "WH_BurstSparks"
	a.WorldPosition = at + Vector3.new(0, 0.3, 0)
	a.Parent = workspace.Terrain
	local pe = Instance.new("ParticleEmitter")
	pe.Enabled = false
	pe.Color = ColorSequence.new(GOLD, Color3.new(1, 1, 1))
	pe.LightEmission = 0.6
	pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 0) })
	pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.6, 0.1), NumberSequenceKeypoint.new(1, 1) })
	pe.Lifetime = NumberRange.new(0.35, 0.55)
	pe.Speed = NumberRange.new(9, 15) -- (2026-11-27: 14-24 threw sparks into the camera from a near hit)
	pe.SpreadAngle = Vector2.new(40, 40)
	pe.EmissionDirection = Enum.NormalId.Top
	pe.Acceleration = Vector3.new(0, -40, 0)
	pe.Drag = 3
	pe.Rotation = NumberRange.new(0, 360)
	pe.RotSpeed = NumberRange.new(-300, 300)
	pe.Parent = a
	pe:Emit(math.floor(chips * 1.5))
end

-- the electromagnet (user's 02_MagneteController phases): coils charge and glow, cyan lights flash, gold sparks at the
-- poles. Works on the own viewmodel and on another player's held model (same part names).
type MagnetParts = { Coils: { BasePart }, CoilColor: { Color3 }, Lights: { BasePart }, LightColor: { Color3 }, Sparks: { ParticleEmitter }, Tips: { Attachment } }
local magnetCache: { [Model]: MagnetParts } = setmetatable({}, { __mode = "k" }) :: any
local function magnetParts(model: Model): MagnetParts
	local m = magnetCache[model]
	if m then
		return m
	end
	m = { Coils = {}, CoilColor = {}, Lights = {}, LightColor = {}, Sparks = {}, Tips = {} }
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			if d.Name:match("^Bobina_%a_%d") then
				table.insert(m.Coils, d)
				table.insert(m.CoilColor, d.Color)
			elseif d.Name:match("^Luce_") then
				table.insert(m.Lights, d)
				table.insert(m.LightColor, d.Color)
			elseif d.Name == "Polo_S" or d.Name == "Polo_D" then
				local a = Instance.new("Attachment")
				a.Name = "Punta"
				a.Position = Vector3.new(0, -d.Size.Y / 2, 0)
				a.Parent = d
				table.insert(m.Tips, a)
				local fx = Instance.new("ParticleEmitter")
				fx.Enabled = false
				fx.Color = ColorSequence.new(MAGNET_SPARK)
				fx.LightEmission = 1
				fx.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.12), NumberSequenceKeypoint.new(1, 0) })
				fx.Lifetime = NumberRange.new(0.35, 0.6)
				fx.Speed = NumberRange.new(3, 7)
				fx.SpreadAngle = Vector2.new(180, 180)
				fx.Drag = 3
				fx.Acceleration = Vector3.new(0, -12, 0)
				fx.Parent = a
				table.insert(m.Sparks, fx)
			end
		end
	end
	magnetCache[model] = m
	return m
end
local function magnetPulse(model: Model?)
	if not model or not model.Parent then
		return
	end
	local m = magnetParts(model)
	for i, coil in m.Coils do
		coil.Material = Enum.Material.Neon
		TweenService:Create(coil, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Color = MAGNET_COPPER }):Play()
		task.delay(0.55, function()
			if coil.Parent then
				local t = TweenService:Create(coil, TweenInfo.new(0.5), { Color = m.CoilColor[i] })
				t.Completed:Once(function()
					coil.Material = Enum.Material.SmoothPlastic
				end)
				t:Play()
			end
		end)
	end
	task.delay(0.18, function()
		for i, light in m.Lights do
			if light.Parent then
				light.Color = Color3.new(1, 1, 1)
				TweenService:Create(light, TweenInfo.new(0.35), { Color = m.LightColor[i] }):Play()
			end
		end
		for _, fx in m.Sparks do
			if fx.Parent then
				fx:Emit(10)
			end
		end
		-- (Agent A, 2026-11-27 round 2: no field was visible) two electric arcs jump between the poles and flicker
		if #m.Tips == 2 then
			for a = 1, 2 do
				local beam = Instance.new("Beam")
				beam.Attachment0, beam.Attachment1 = m.Tips[1], m.Tips[2]
				beam.Color = ColorSequence.new(Color3.fromRGB(127, 233, 255), Color3.new(1, 1, 1))
				beam.LightEmission = 1
				beam.LightInfluence = 0
				beam.Width0, beam.Width1 = 0.1, 0.1
				beam.CurveSize0 = if a == 1 then -0.7 else 0.5
				beam.CurveSize1 = if a == 1 then 0.7 else -0.5
				beam.Segments = 12
				beam.FaceCamera = true
				beam.Parent = m.Tips[1]
				for f = 1, 4 do
					task.delay(f * 0.05, function()
						if beam.Parent then
							beam.Transparency = NumberSequence.new(if f % 2 == 0 then 0 else 0.55)
						end
					end)
				end
				task.delay(0.24, function()
					beam:Destroy()
				end)
			end
		end
	end)
end

-- the area of one pulse, drawn where the server measures it (eye = head, aim = camera direction)
local function drawArea(def: ToolConfig.ToolDef, s: { [string]: number }, eye: Vector3, aim: Vector3, hit: Vector3?, root: BasePart?, scale: number?)
	local color = def.Color:Lerp(Color3.new(1, 1, 1), 0.35)
	if def.Shape == "Box" then
		-- the paddle's blade sweeps from the far edge to the near edge
		local frame = CFrame.lookAt(eye, eye + aim)
		local blade = newPart("Sweep", Vector3.new(s.Width, 0.2, 0.35), frame * CFrame.new(0, -s.Height * 0.15, -s.Reach), GOLD, 0.25)
		local slab = newPart("SweepArea", Vector3.new(s.Width, 0.1, s.Reach), frame * CFrame.new(0, -s.Height * 0.2, -s.Reach / 2), color, 0.75)
		TweenService:Create(blade, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { CFrame = frame * CFrame.new(0, -s.Height * 0.15, -0.8) }):Play()
		fadeOut(blade, 0.42)
		fadeOut(slab, 0.35)
	elseif def.Id == "BandMagnet" then
		-- (A, 2026-12-22, record A-2026-12-22-magnet-aimed-pull) the pull starts where the magnet aims: at the snap of its
		-- motion a flash and bills leave the aimed point for the magnet. Was a wave on the ground round the player; a ring
		-- on the pile was tried and dropped (user, 2026-12-23: too big for the 32 nearest items a pull takes).
		if hit then
			task.delay(MAGNET_SNAP * (scale or 1), function()
				local mine = root ~= nil and player.Character ~= nil and root:IsDescendantOf(player.Character)
				local held = if not mine and root and root.Parent then root.Parent:FindFirstChild("WH_HeldTool") else nil
				local tip = held and held:FindFirstChild("Tip", true)
				local into = if tip and tip:IsA("Attachment") then tip.WorldPosition elseif root then root.Position else eye
				if mine then
					local rel = player:GetAttribute("WH_ToolIntake")
					into = camera.CFrame * (if typeof(rel) == "Vector3" then rel else Vector3.new(0, -1.15, -1.8))
				end
				burst(hit, 2, FX_COLOR.BandMagnet, 14)
				cashChips(hit, 18, 2.2, into, 0.42, 1.8)
			end)
		end
	elseif def.Shape == "Scoop" then
		if hit then
			-- (Agent A, 2026-11-27, quality pass: the translucent ball hid the scoop and washed out on the pile) a burst
			-- at the moment the tool's motion reaches the pile
			local rh = RHYTHM[def.Id]
			local big = def.Id == "JackpotGauntlet" -- (round 3) the end-game punch hits harder
			if def.Id == "CashBucket" and viewTip and viewTip.Parent then -- (round 5) the scoop visibly fills the bucket
				task.delay((if rh then rh.Start * (scale or 1) else 0) + 0.04, function()
					if viewTip and viewTip.Parent then
						cashChips(hit, 8, 1.2, viewTip.WorldPosition, 0.28, 1.6)
					end
				end)
			end
			task.delay(if rh then rh.Start * (scale or 1) else 0, burst, hit, s.Radius * (if big then 1.35 else 1), FX_COLOR[def.Id] or GOLD, if big then 22 else 12)
		end
	elseif def.Shape == "Strip" then
		-- rake marks on the pile along the strip, drawn far to near
		local flat = Vector3.new(aim.X, 0, aim.Z)
		if flat.Magnitude < 0.2 then
			flat = if root then Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z) else Vector3.new(0, 0, -1)
		end
		flat = flat.Unit
		local marks = 7
		-- (B, 2026-12-05) looking up, the strip's band rises with the aim (ToolShapes.StripRise): the marks follow the slope
		local rise = ToolShapes.StripRise(aim)
		for k = marks, 1, -1 do
			local d = k / marks * s.Reach
			local above = eye + flat * d + Vector3.new(0, s.Up + 2 + rise * d, 0)
			local result = workspace:Raycast(above, Vector3.new(0, -(s.Up + s.Down + 4), 0), pileRay)
			local y = if result then result.Position.Y + 0.15 else eye.Y - 2.5 + rise * d
			-- (Agent A, 2026-11-27 round 2: one full-width bar per row read as a stray line) tine grooves: short dashes in
			-- 4 lanes, drawn far to near during the drag (from the tines' bite at 0.15 s), and a puff where the pull ends
			task.delay(0.15 + (marks - k) * 0.04, function()
				local side = Vector3.new(-flat.Z, 0, flat.X)
				local lanes = 4
				cashChips(Vector3.new(above.X, y, above.Z), 2, 0.6, eye + flat * 1.6 - Vector3.new(0, 1.6, 0), 0.3) -- (round 4) bills ride in
				for l = 1, lanes do
					local x = ((l - 1) / (lanes - 1) - 0.5) * s.Width * 0.55
					local at = Vector3.new(above.X, y, above.Z) + side * x
					local dash = newPart("RakeMark", Vector3.new(0.24, 0.1, 0.6), CFrame.lookAt(at, at + flat), if l == 2 or l == 3 then FX_COLOR.BillRake else Color3.new(1, 1, 1), 0.05)
					fadeOut(dash, 0.36)
				end
				if k == 1 then
					burst(Vector3.new(above.X, y, above.Z), 1.3, FX_COLOR.BillRake, 10)
					cashChips(Vector3.new(above.X, y, above.Z), 8, 1, eye + flat * 1.6 - Vector3.new(0, 1.6, 0), 0.3) -- (round 3)
				end
			end)
		end
	end
end

-- streams: suction lines from the cone's far edge into the nozzle
type Stream = { Beams: { Beam }, Far: { Attachment }, Angles: { Vector2 } }
local function newStream(tip: Attachment, color: Color3): Stream
	local st: Stream = { Beams = {}, Far = {}, Angles = {} }
	local spread = { Vector2.new(0, 0), Vector2.new(0.8, 0.4), Vector2.new(-0.8, 0.4), Vector2.new(0.4, -0.8), Vector2.new(-0.4, -0.8) }
	for i, a in spread do
		local far = Instance.new("Attachment")
		far.Name = "WH_StreamFar"
		far.Parent = workspace.Terrain
		local beam = Instance.new("Beam")
		beam.Attachment0 = far
		beam.Attachment1 = tip
		beam.Texture = TEX_STREAK
		beam.TextureMode = Enum.TextureMode.Wrap
		beam.TextureLength = 2.5
		beam.TextureSpeed = 2.2 + i * 0.25
		beam.LightEmission = 1
		beam.LightInfluence = 0
		beam.Width0 = 1.8
		beam.Width1 = 0.15
		beam.Brightness = 2.5
		beam.FaceCamera = true
		beam.Color = ColorSequence.new(Color3.new(1, 1, 1), color) -- (A, 2026-11-27) white at the pile, the tool's colour at the nozzle
		beam.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.3, 0.35), NumberSequenceKeypoint.new(1, 0.05) })
		beam.Parent = far
		table.insert(st.Beams, beam)
		table.insert(st.Far, far)
		table.insert(st.Angles, a)
	end
	return st
end
local function updateStream(st: Stream, eye: Vector3, aim: Vector3, s: { [string]: number })
	local frame = CFrame.lookAt(eye, eye + aim)
	local spread = math.tan(math.rad(s.Angle)) * s.Reach * 0.85
	local wobble = os.clock() * 3
	for i, far in st.Far do
		local a = st.Angles[i]
		local x = a.X * spread + math.sin(wobble + i) * 0.3
		local y = a.Y * spread + math.cos(wobble * 1.3 + i) * 0.3
		far.WorldPosition = (frame * CFrame.new(x, y, -s.Reach)).Position
	end
end
local function dropStream(st: Stream?)
	if st then
		for _, far in st.Far do
			far:Destroy()
		end
	end
end

-- Domino Chip: the thrown chip (the user's chip, bigger) flies on an arc playing Volo, lands with Atterraggio, plays
-- Catena on every chain wave of its thrower and Limite once the waves stop
type Flight = { Player: ClipPlayer?, LastWave: number, Limited: boolean }
local flights: { [Player]: { [number]: Flight } } = {} -- per thrower, per chip (DOUBLE CHIP throws two)
local function throwChip(from: Vector3, to: Vector3, time: number, hitPile: boolean, who: Player?, chipIndex: number?)
	local k = chipIndex or 1
	local chip = ToolModels.BuildProjectile("DominoChip")
	if not chip or not chip.PrimaryPart then
		return
	end
	chip.Parent = fxFolder
	local handle = chip.PrimaryPart :: BasePart
	local tipA = handle:FindFirstChild("Tip")
	local tipLocal = if tipA and tipA:IsA("Attachment") then tipA.Position else Vector3.zero
	local cp = newPlayer(chip, "DominoChip")
	play(cp, "Volo")
	local flight: Flight = { Player = cp, LastWave = 0, Limited = false }
	local dir = Vector3.new(to.X - from.X, 0, to.Z - from.Z)
	dir = if dir.Magnitude > 0.1 then dir.Unit else Vector3.new(0, 0, -1)
	local face = CFrame.lookAt(Vector3.zero, dir)
	local start = os.clock()
	-- (Agent A, 2026-11-27, quality pass: the own chip filled half the screen as it left the hand) the own throw starts a
	-- few studs ahead of the camera; the hand's chip is hidden meanwhile (hideFrom / hideTo)
	if who == player and (to - from).Magnitude > 1 then
		from += (to - from).Unit * math.min(3.5, (to - from).Magnitude * 0.35)
	end
	local height = 2 + (to - from).Magnitude * 0.18
	local landed, landAt = false, 0
	local conn: RBXScriptConnection
	conn = RunService.RenderStepped:Connect(function(dt)
		local now = os.clock()
		local t = math.clamp((now - start) / time, 0, 1)
		local pos = if landed then to + Vector3.new(0, 0.15, 0) else from:Lerp(to, t) + Vector3.new(0, math.sin(t * math.pi) * height, 0)
		local cf = CFrame.new(pos) * face * CFrame.new(-tipLocal)
		if cp then
			handle.CFrame = cf
			stepPlayer(cp, dt)
		else
			chip:PivotTo(cf * CFrame.Angles(0, 0, t * 14))
		end
		if not landed and t >= 1 then
			landed, landAt = true, now
			play(cp, "Atterraggio")
			if hitPile then
				ring(to + Vector3.new(0, 0.3, 0), 0.8, 4.5, 0.4, GOLD, 22)
				burst(to, 2.2, FX_COLOR.DominoChip, 14) -- (A, 2026-11-27) was a pale red flash
			end
			-- (B, 2026-12-17, record B-2026-12-17-licensed-audio) the landing was GrabClink, an ElevenLabs free-plan clip:
			-- now Gambling Chips 2 (Pro Sound Effects), the chip clack the tool family already uses: its clack-CLACK (0.05 and
			-- 0.13 s, measured from the waveform), a little low. The layer is written here: this script is at Luau's 200-local
			-- limit, so a new top-level local breaks it
			local here = newPart("ChipSound", Vector3.new(0.2, 0.2, 0.2), CFrame.new(to), GOLD, 1)
			playUseLayer("ChipLand", { Ids = { USE_SND.Chips2 }, Volume = 1.0, Speed = 0.85, Offset = 0.04, Stop = 0.35 }, TOOL_SOUND_GAIN, here)
			task.delay(2, function()
				here:Destroy()
			end)
			if who and hitPile then
				local list = flights[who] or {}
				flights[who] = list
				list[k] = flight
			end
		end
		if landed then
			if flight.LastWave > 0 and not flight.Limited and now - flight.LastWave > 0.4 then
				flight.Limited = true
				play(cp, "Limite")
			end
			local last = math.max(landAt + 0.8, flight.LastWave)
			if now - last > 1.1 then
				conn:Disconnect()
				local mine = if who then flights[who] else nil
				if mine and mine[k] == flight then
					mine[k] = nil
				end
				for _, d in chip:GetDescendants() do
					if d:IsA("BasePart") then
						TweenService:Create(d, TweenInfo.new(0.35), { Transparency = 1 }):Play()
					end
				end
				task.delay(0.4, function()
					chip:Destroy()
				end)
			end
		end
	end)
end

local function waveFlashes(positions: { any }, wave: number)
	-- (A, 2026-11-28, record A-2026-11-28-chip-effects; user: the lag is the Chip's, "non avevo notate neanche onde od effetti
	-- della chip sulla montagna ... puoi togliere un po di cose che fanno male alle performance") every wave made up to 8
	-- bursts (3 discs, 8-16 flying chips and a new ParticleEmitter each) and 16 flashes: ~3,500 new instances per throw on
	-- every client (measured). Now 3 flat flashes a wave; the landing keeps its burst and the money still flies.
	local color = if wave % 2 == 0 then GOLD else FX_COLOR.DominoChip
	for i, pos in positions do
		if i > 3 then
			break
		end
		if typeof(pos) == "Vector3" then
			flashDisc(pos + Vector3.new(0, 0.35, 0), 1.8, color, 0.32)
		end
	end
end

----------------------------------------------------------------------------------------------------
-- Die number for other players (3D UI above their held die)
----------------------------------------------------------------------------------------------------

local ROLL_COLORS = {
	Color3.fromRGB(235, 235, 235), Color3.fromRGB(235, 235, 235), GOLD, GOLD,
	Color3.fromRGB(255, 140, 30), Color3.fromRGB(255, 64, 220), -- (A, 2026-11-27) no green/cyan on the green pile
}
local function showRoll(adornee: BasePart?, roll: number, roll2: number?)
	if not adornee then
		return
	end
	local gui = adornee:FindFirstChild("WH_DieRoll") :: BillboardGui?
	if not gui then
		local g = Instance.new("BillboardGui")
		g.Name = "WH_DieRoll"
		g.Adornee = adornee
		g.LightInfluence = 0
		g.MaxDistance = 90
		g.Size = UDim2.fromScale(3, 3)
		g.StudsOffset = Vector3.new(0, 1.8, 0)
		local label = Instance.new("TextLabel")
		label.Name = "Roll"
		label.BackgroundTransparency = 1
		label.Size = UDim2.fromScale(1, 1)
		label.FontFace = FONT
		label.TextScaled = true
		local stroke = Instance.new("UIStroke")
		stroke.Thickness = 4
		stroke.Color = Color3.fromRGB(40, 10, 15)
		stroke.Parent = label
		Instance.new("UIScale").Parent = label
		label.Parent = g
		g.Parent = adornee
		gui = g
	end
	local label = (gui :: BillboardGui):FindFirstChild("Roll") :: TextLabel
	label.Text = if roll2 then roll .. " + " .. roll2 else tostring(roll)
	label.TextColor3 = ROLL_COLORS[if roll2 then math.ceil((roll + roll2) / 2) else roll] or GOLD
	local scale = label:FindFirstChildOfClass("UIScale") :: UIScale
	scale.Scale = if roll >= 5 then 1.7 else 1.4
	TweenService:Create(scale, TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
end

----------------------------------------------------------------------------------------------------
-- Viewmodel (own tool in first person)
----------------------------------------------------------------------------------------------------

local viewModel: Model? = nil
local viewTip: Attachment? = nil
local viewFocus: BasePart? = nil -- the die's core (the rolled number floats above it)
local viewPlayer: ClipPlayer? = nil
local view2Model: Model? = nil -- the second die / chip (DOUBLE DIE / DOUBLE CHIP), in the left hand
local view2Player: ClipPlayer? = nil
local view2Tip: Attachment? = nil
local hoseEnd: Attachment? = nil
local hoseBeam: Beam? = nil
local ownStream: Stream? = nil
local rng = Random.new()

local function clearView()
	if viewModel then
		viewModel:Destroy()
		viewModel = nil
	end
	viewTip, viewFocus, viewPlayer = nil, nil, nil
	if view2Model then
		view2Model:Destroy()
	end
	view2Model, view2Player, view2Tip = nil, nil, nil
	if hoseEnd then
		hoseEnd:Destroy()
		hoseEnd, hoseBeam = nil, nil
	end
	dropStream(ownStream)
	ownStream = nil
	setStreamSound(false)
end

-- (Agent A, 2026-11-27 round 2: the bucket never showed what it caught) green notes that ride up out of its mouth
local bucketNotes: { { Part: BasePart, Local: CFrame, Rise: number } } = {}
local function buildView(id: string)
	clearView()
	bucketNotes = {}
	local def = ToolConfig.ById[id]
	if not def then
		return
	end
	local model = ToolModels.Build(id, VIEW_SCALE * (if id == "BandMagnet" then 0.72 else 1)) -- (A, 2026-11-27, user: the magnet a little smaller, to fit the camera)
	if not model then
		return
	end
	model.Name = "WH_ToolView"
	model.Parent = camera
	viewModel = model
	local tip = model:FindFirstChild("Tip", true)
	viewTip = if tip and tip:IsA("Attachment") then tip else nil
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d.Name:match("^core") then
			viewFocus = d
			break
		end
	end
	viewPlayer = newPlayer(model, id)
	play(viewPlayer, FIRST_CLIP[id])
	if id == "CashBucket" then
		local rim = model:FindFirstChild("Rim", true)
		if rim and rim:IsA("BasePart") then
			local pivot = model:GetPivot()
			local _, size = model:GetBoundingBox()
			local w = math.min(size.X, size.Z)
			local rimLocal = pivot:PointToObjectSpace(rim.Position)
			for i = 1, 3 do
				local base = CFrame.new(rimLocal + Vector3.new((i - 2) * w * 0.2, -w * 0.16, (i - 2) * w * 0.04)) * CFrame.Angles(0, math.rad((i - 2) * 28), math.rad((i - 2) * 14))
				for _, piece in { { Vector3.new(w * 0.42, w * 0.26, w * 0.04), Color3.fromRGB(46, 224, 106) }, { Vector3.new(w * 0.1, w * 0.265, w * 0.045), Color3.fromRGB(255, 242, 168) } } do
					local p = Instance.new("Part")
					p.Name = "WH_BucketNote"
					p.Size = piece[1]
					p.Color = piece[2]
					p.Material = Enum.Material.SmoothPlastic
					p.Anchored = true
					p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = false, false, false, false
					p.Transparency = 1
					p.Parent = model
					table.insert(bucketNotes, { Part = p, Local = base, Rise = w * (0.3 + 0.04 * (i % 2)) })
				end
			end
		end
	end
	-- DOUBLE DIE / DOUBLE CHIP (user 2026-11-13): a second one in the left hand
	if (id == "LuckyDie" and (currentStats.Dice or 1) >= 2) or (id == "DominoChip" and (currentStats.Chips or 1) >= 2) then
		local second = ToolModels.Build(id, VIEW_SCALE)
		if second then
			second.Name = "WH_ToolView2"
			second.Parent = camera
			view2Model = second
			local t2 = second:FindFirstChild("Tip", true)
			view2Tip = if t2 and t2:IsA("Attachment") then t2 else nil
			view2Player = newPlayer(second, id)
			play(view2Player, FIRST_CLIP[id])
		end
	end
	-- the industrial vacuum: its hose runs from the nozzle down to the backpack (behind the camera)
	local hoseIn = model:FindFirstChild("HoseIn", true)
	if hoseIn and hoseIn:IsA("Attachment") then
		local e = Instance.new("Attachment")
		e.Name = "WH_HoseEnd"
		e.Parent = workspace.Terrain
		local beam = Instance.new("Beam")
		beam.Attachment0 = hoseIn
		beam.Attachment1 = e
		beam.Color = ColorSequence.new(HOSE)
		beam.Width0 = 0.17 * TOOL_BOOST
		beam.Width1 = 0.3 * TOOL_BOOST
		beam.Segments = 20
		beam.CurveSize0 = -0.6
		beam.CurveSize1 = 0.8
		beam.FaceCamera = true
		beam.LightInfluence = 1
		beam.Transparency = NumberSequence.new(0)
		beam.Parent = e
		hoseEnd, hoseBeam = e, beam
	end
end

-- short motions of the static tools (the baked ones play their clips instead)
-- (Agent A, 2026-11-27, tools quality pass: the reviews found no anticipation, no impact and linear pulls) keyed poses,
-- in seconds, each with an anticipation, a fast action into the pile, a short hold on contact (the hit-stop, on the
-- tool only: the camera never moves) and an overshoot on the way back. A key is { time, x, y, z, pitch, yaw, roll, ease }
-- in the tool's view space; ease is how the motion arrives at that key.
local function easeOutBack(x: number, c: number): number
	return 1 + (c + 1) * (x - 1) ^ 3 + c * (x - 1) ^ 2
end
local function posed(v: { any }): CFrame
	return CFrame.new(v[2], v[3], v[4]) * CFrame.Angles(math.rad(v[5]), math.rad(v[6]), math.rad(v[7]))
end
local function track(keys: { { any } }, sec: number): CFrame
	local prev = keys[1]
	for i = 2, #keys do
		local k = keys[i]
		if sec < k[1] then
			local span = k[1] - prev[1]
			local x = if span > 0 then math.clamp((sec - prev[1]) / span, 0, 1) else 1
			local e = k[8]
			local y = if e == "in" then x * x * x elseif e == "out" then 1 - (1 - x) * (1 - x) elseif e == "back" then easeOutBack(x, 2.2) else x * x * (3 - 2 * x)
			local v = {}
			for j = 2, 7 do
				v[j] = prev[j] + (k[j] - prev[j]) * y
			end
			return posed(v)
		end
		prev = k
	end
	return posed(prev)
end
local KEYS: { [string]: { { any } } } = {
	-- the bucket: tips back, dives into the pile (contact 0.16 s), holds, lifts with a bounce, settles
	CashBucket = {
		{ 0, 0, 0, 0, 0, 0, 0 },
		{ 0.09, 0, 0.18, 0.18, 24, 0, 0, "out" },
		{ 0.17, 0, -0.3, -0.85, -62, 0, 0, "in" },
		{ 0.21, 0, -0.32, -0.88, -64, 0, 0, "out" },
		{ 0.35, 0, 0.14, -0.12, 12, 0, 6, "back" },
		{ 0.5, 0, 0, 0, 0, 0, 0, "out" },
	},
	-- the gauntlet: cocks back, punches into the pile (contact 0.16 s), holds, recoils
	JackpotGauntlet = {
		{ 0, 0, 0, 0, 0, 0, 0 },
		{ 0.1, 0.05, 0.06, 0.28, 10, 6, -4, "out" },
		{ 0.16, -0.05, -0.06, -1.1, -12, -4, 2, "in" },
		{ 0.22, -0.05, -0.07, -1.13, -13, -4, 2, "out" },
		{ 0.36, 0, 0.03, -0.05, 3, 0, 0, "back" },
		{ 0.5, 0, 0, 0, 0, 0, 0, "out" },
	},
	-- the rake: lifts, plunges its tines into the far pile (0.15 s), drags towards you on a slight arc, springs back
	BillRake = {
		{ 0, 0, 0, 0, 0, 0, 0 },
		{ 0.08, 0, 0.18, 0.16, 12, 0, 0, "out" },
		{ 0.15, 0, -0.14, -1.4, -16, 10, 0, "in" },
		{ 0.45, 0, -0.04, 0.08, -6, -8, 4, "out" },
		{ 0.6, 0, 0, 0, 0, 0, 0, "back" },
	},
	-- the magnet: charges back towards you (it shakes), snaps forward at MAGNET_SNAP, settles
	BandMagnet = {
		{ 0, 0, 0, 0, 0, 0, 0 },
		{ 0.14, 0, 0.1, 0.7, 15, 0, 0, "out" },
		{ 0.21, 0, -0.03, -0.38, -5, 0, 0, "back" }, -- (round 7: a deeper snap sank the magnet into the pile)
		{ 0.25, 0, -0.03, -0.35, -4, 0, 0, "out" },
		{ 0.36, 0, 0, 0.08, 3, 0, 0, "out" },
		{ 0.5, 0, 0, 0, 0, 0, 0 },
	},
}
local function actionCF(def: ToolConfig.ToolDef, t: number): CFrame
	local s = math.sin(t * math.pi)
	local keys = KEYS[def.Id]
	if keys then
		local sec = t * (ACTION_TIME[def.Shape] or 0.5)
		local cf = track(keys, sec)
		if def.Id == "BandMagnet" and sec < MAGNET_SNAP then
			local j = 0.045 * sec / MAGNET_SNAP -- the charge builds up as a shake
			cf = CFrame.new(rng:NextNumber(-j, j), rng:NextNumber(-j, j), 0) * cf
		end
		return cf
	end
	if def.Shape == "Box" then
		-- (Agent A, 2026-11-17) one clean sweep from right to left at a constant speed while the banknotes leave the pile in
		-- that order (RHYTHM.CroupierPaddle: 0.04-0.34 s of the 0.5 s), then back to rest.
		local yaw: number
		if t < 0.08 then
			yaw = -32 * (t / 0.08)
		elseif t < 0.68 then
			yaw = -32 + 64 * ((t - 0.08) / 0.6)
		else
			local k = (t - 0.68) / 0.32
			yaw = 32 * (1 - k * k * (3 - 2 * k))
		end
		return CFrame.new(0, 0, -0.3 * s) * CFrame.Angles(0, math.rad(yaw), 0)
	elseif def.Shape == "Scoop" then
		return CFrame.new(0, -0.15 * s, -0.35 * s) * CFrame.Angles(math.rad(-45) * s, 0, 0)
	end
	return CFrame.identity
end

----------------------------------------------------------------------------------------------------
-- HUD slot preview, cooldown fill, toast
----------------------------------------------------------------------------------------------------

local playerGui = player:WaitForChild("PlayerGui")
local slotStage: Frame? = nil
local slotIcon: ImageLabel? = nil
local slotFill: Frame? = nil
local preview: ViewportFrame? = nil
local badge: TextLabel? = nil
local fillTween: Tween? = nil

local function findSlot()
	local hud = playerGui:FindFirstChild("HeistHud")
	local slot = hud and hud:FindFirstChild("ToolSlot")
	local stage = slot and slot:FindFirstChild("Stage")
	if not stage or not stage:IsA("Frame") then
		return
	end
	slotStage = stage
	local icon = stage:FindFirstChild("Icon")
	slotIcon = if icon and icon:IsA("ImageLabel") then icon else nil
	local box = stage:FindFirstChild("Slot")
	local fill = box and box:FindFirstChild("Fill")
	slotFill = if fill and fill:IsA("Frame") then fill else nil
	local vp = stage:FindFirstChild("WH_ToolPreview")
	if not vp then
		local v = Instance.new("ViewportFrame")
		v.Name = "WH_ToolPreview"
		v.BackgroundTransparency = 1
		v.AnchorPoint = Vector2.new(0.5, 0.5)
		v.Position = UDim2.fromScale(0.5, 0.5)
		v.Size = UDim2.fromOffset(84, 84)
		v.ZIndex = 5
		v.Ambient = Color3.fromRGB(170, 170, 180)
		v.LightColor = Color3.fromRGB(255, 250, 240)
		v.LightDirection = Vector3.new(-1, -1.5, -1)
		v.Visible = false
		local cam = Instance.new("Camera")
		cam.FieldOfView = 35
		cam.Parent = v
		v.CurrentCamera = cam
		v.Parent = stage
		vp = v
	end
	preview = vp :: ViewportFrame
	local b = stage:FindFirstChild("WH_ToolNumber")
	if not b then
		local t = Instance.new("TextLabel")
		t.Name = "WH_ToolNumber"
		t.BackgroundTransparency = 1
		t.Position = UDim2.new(0.5, -46, 0.5, -48)
		t.Size = UDim2.fromOffset(26, 26)
		t.ZIndex = 6
		t.FontFace = FONT
		t.TextScaled = true
		t.TextColor3 = Color3.new(1, 1, 1)
		local stroke = Instance.new("UIStroke")
		stroke.Thickness = 2
		stroke.Parent = t
		t.Parent = stage
		b = t
	end
	badge = b :: TextLabel
end

-- (A, 2026-12-04, record A-2026-12-03-eight-item-list, item 7) is the MAX TOOL's lent tool (Systems/MaxToolShop:
-- LentTool) the one in hand? Slot 1 then keeps showing the player's own tool (OwnTool); MaxToolClient's slot is lit.
local function lentInHand(): boolean
	local lent = player:GetAttribute("LentTool")
	return typeof(lent) == "string" and lent ~= "" and lent == currentId
end

local function refreshSlot()
	if not slotStage or not slotStage.Parent then
		findSlot()
	end
	local def = currentDef
	if lentInHand() then
		local own = player:GetAttribute("OwnTool")
		def = if typeof(own) == "string" then ToolConfig.ById[own] else nil -- (nil: the Hand's icon)
	end
	if slotIcon then
		slotIcon.Visible = def == nil
	end
	if badge then
		badge.Text = "1" -- the slot's number (the tool's own number meant its key until 2026-11-19)
		Device.badge(badge, "Slot1")
	end
	local vp = preview
	if not vp then
		return
	end
	for _, c in vp:GetChildren() do
		if c:IsA("Model") then
			c:Destroy()
		end
	end
	vp.Visible = def ~= nil
	if def then
		local model = ToolModels.Build(def.Id)
		if model then
			model.Parent = vp
			local cf, size = model:GetBoundingBox()
			local cam = vp.CurrentCamera
			if cam then
				local dir = Vector3.new(1.1, 0.8, -1).Unit
				cam.CFrame = CFrame.lookAt(cf.Position + dir * (size.Magnitude * 1.55), cf.Position)
			end
		end
	end
	if slotFill and def then
		if fillTween then
			fillTween:Cancel()
		end
		slotFill.Size = UDim2.fromScale(1, 1)
	end
end

local function refillSlot(time: number)
	if not slotFill or not slotFill.Parent then
		findSlot()
	end
	local fill = slotFill
	if not fill or lentInHand() then -- (A, 2026-12-04) slot 1 is not the tool in hand during a MAX TOOL
		if lentInHand() then
			Feedback.cooldown(time)
		end
		return
	end
	if fillTween then
		fillTween:Cancel()
	end
	fill.Size = UDim2.fromScale(1, 0)
	local t = TweenService:Create(fill, TweenInfo.new(math.max(0.1, time), Enum.EasingStyle.Linear), { Size = UDim2.fromScale(1, 1) })
	fillTween = t
	t:Play()
	Feedback.cooldown(time) -- (Agent A, 2026-11-22) the same wait as a ring at the crosshair, a lime pop when ready
end

local toastGui = Instance.new("ScreenGui")
toastGui.Name = "WH_ToolToast"
toastGui.ResetOnSpawn = false
toastGui.IgnoreGuiInset = true
toastGui.DisplayOrder = 6
local toast = Instance.new("TextLabel")
toast.BackgroundTransparency = 1
toast.AnchorPoint = Vector2.new(0.5, 1)
toast.Position = UDim2.new(0.5, 0, 1, -142)
toast.Size = UDim2.fromOffset(560, 30)
toast.FontFace = FONT
toast.TextScaled = true
toast.TextColor3 = Color3.new(1, 1, 1)
toast.TextTransparency = 1
local toastStroke = Instance.new("UIStroke")
toastStroke.Thickness = 2.5
toastStroke.Transparency = 1
toastStroke.Parent = toast
toast.Parent = toastGui
toastGui.Parent = playerGui

-- own die: the rolled number floats just above the viewmodel die (screen label that follows it every frame)
local rollLabel = Instance.new("TextLabel")
rollLabel.Name = "DieRoll"
rollLabel.BackgroundTransparency = 1
rollLabel.AnchorPoint = Vector2.new(0.5, 0.5)
rollLabel.Size = UDim2.fromOffset(176, 176)
rollLabel.FontFace = FONT
rollLabel.TextScaled = true
rollLabel.TextColor3 = GOLD
rollLabel.Visible = false
local rollStroke = Instance.new("UIStroke")
rollStroke.Thickness = 7
rollStroke.LineJoinMode = Enum.LineJoinMode.Bevel
rollStroke.Color = Color3.fromHex("1A0A2E")
rollStroke.Parent = rollLabel
local rollScale = Instance.new("UIScale")
rollScale.Parent = rollLabel
rollLabel.Parent = toastGui
local function showOwnRoll(roll: number, roll2: number?)
	-- (Agent A, 2026-11-27, user: "Sì, applicalo") the number is about twice as big with a thick dark outline. It pops in
	-- with a white disc as the tossed die comes down, holds, then rises and fades. A newer roll cancels an older one.
	-- The stroke and the scale are found on the label: naming both locals here puts the main chunk over 200 registers.
	local seq = ((rollLabel:GetAttribute("RollSeq") :: number?) or 0) + 1
	rollLabel:SetAttribute("RollSeq", seq)
	task.delay(math.min(0.3, (currentStats.Interval or 1) * 0.4), function()
		if rollLabel:GetAttribute("RollSeq") ~= seq or not currentDef or currentDef.Mode ~= "Dice" then
			return
		end
		local stroke = rollLabel:FindFirstChildOfClass("UIStroke") :: UIStroke
		local scale = rollLabel:FindFirstChildOfClass("UIScale") :: UIScale
		rollLabel.Text = if roll2 then roll .. " + " .. roll2 else tostring(roll)
		-- (B, 2026-12-19, phone UI) a compact screen draws the number, its outline and its disc at the HUD's scale (176 pt was
		-- half of a 360 px phone's height); k = 1 elsewhere
		local k = if Device.compact() then Device.hudScale() else 1
		rollLabel.Size = UDim2.fromOffset((if roll2 then 330 else 176) * k, 176 * k)
		stroke.Thickness = 7 * k -- (B, 2026-12-19, phone UI)
		rollLabel.TextColor3 = ROLL_COLORS[if roll2 then math.ceil((roll + roll2) / 2) else roll] or GOLD
		rollLabel.Visible = true
		-- a zero-length tween cancels a fade still running from the roll before
		TweenService:Create(rollLabel, TweenInfo.new(0), { TextTransparency = 0, AnchorPoint = Vector2.new(0.5, 0.5) }):Play()
		TweenService:Create(stroke, TweenInfo.new(0), { Transparency = 0 }):Play()
		scale.Scale = if roll >= 5 then 2 else 1.6
		TweenService:Create(scale, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		-- the disc sits behind the number (a sibling one ZIndex lower), where the number is now
		local ring = toastGui:FindFirstChild("DieRollPop") :: Frame?
		if not ring then
			local disc = Instance.new("Frame")
			disc.Name = "DieRollPop"
			disc.AnchorPoint = Vector2.new(0.5, 0.5)
			disc.BackgroundColor3 = Color3.new(1, 1, 1)
			disc.BorderSizePixel = 0
			disc.ZIndex = 1
			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(0.5, 0)
			corner.Parent = disc
			disc.Parent = toastGui
			ring = disc
		end
		local pop = ring :: Frame
		rollLabel.ZIndex = 2
		pop.Position = rollLabel.Position
		pop.Size = UDim2.fromOffset(80 * k, 80 * k) -- (B, 2026-12-19, phone UI) x k
		pop.BackgroundTransparency = 0.15
		pop.Visible = true
		TweenService:Create(pop, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = UDim2.fromOffset(250 * k, 250 * k), -- (B, 2026-12-19, phone UI) x k
			BackgroundTransparency = 1,
		}):Play()
		task.delay(0.95, function()
			if rollLabel:GetAttribute("RollSeq") ~= seq then
				return
			end
			local fade = TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			TweenService:Create(rollLabel, fade, { TextTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.8) }):Play()
			TweenService:Create(stroke, fade, { Transparency = 1 }):Play()
			task.delay(0.36, function()
				if rollLabel:GetAttribute("RollSeq") == seq then
					rollLabel.Visible = false
				end
			end)
		end)
	end)
end

-- the own roll: the label and the Roll_N clip(s), sped up so a clip ends before the next roll (Agent A, 2026-11-13: the
-- 0.5 s clip was cut by the maxed die's 0.3 s rolls)
local function showRollAnim(roll: number, roll2: number?)
	showOwnRoll(roll, roll2)
	local clip = viewPlayer and viewPlayer.Anim.Clips["Roll_" .. roll]
	local length = if clip then clip.Duration else 0.5
	local speed = math.max(1, length / math.max(0.1, (currentStats.Interval or length) * 0.95))
	play(viewPlayer, "Roll_" .. roll, speed)
	if roll2 then
		play(view2Player, "Roll_" .. roll2, speed)
	end
end

local toastSeq = 0
local function showToast(text: string, color: Color3?)
	-- (B, 2026-12-19, phone UI) never on top of the HUD notice (WH_Notice; HUD sets the LocalPlayer attribute NoticeUp, nil =
	-- down): while it is up the newest toast waits on the label's attributes (the main chunk has no free local) and shows
	-- when the notice closes, unless it waited more than 4 s. All devices (an overlap bug)
	-- (B, 2026-12-19, phone UI, review) a compact screen only: HUD sets NoticeUp on every device, and a PC's toast (bottom)
	-- never met the notice (top), so a PC shows it at once as before
	-- (B, 2026-12-19, phone UI) a compact screen: no toast in a heist's first 3 s (the HUD notice's calm, NQ.CALM: from when
	-- the heist first shows after InGame came on, out of any menu or cutscene); the tool in hand at the start says nothing
	if Device.compact() and player:GetAttribute("InGame") == true then
		local calmAt = toast:GetAttribute("CalmAt")
		if toast:GetAttribute("CalmArmed") == true or (typeof(calmAt) == "number" and os.clock() - calmAt < 3) then
			return
		end
	end
	if player:GetAttribute("NoticeUp") == true and Device.compact() then
		toast:SetAttribute("QText", text)
		toast:SetAttribute("QColor", color or Color3.new(1, 1, 1))
		toast:SetAttribute("QAt", os.clock())
		return
	end
	toastSeq += 1
	local seq = toastSeq
	toast:SetAttribute("ShownAt", os.clock()) -- (B, 2026-12-19, phone UI)
	toast.Text = text
	toast.TextColor3 = color or Color3.new(1, 1, 1)
	toast.TextTransparency = 0
	toastStroke.Transparency = 0
	task.delay(1.6, function()
		if seq == toastSeq then
			TweenService:Create(toast, TweenInfo.new(0.35), { TextTransparency = 1 }):Play()
			TweenService:Create(toastStroke, TweenInfo.new(0.35), { Transparency = 1 }):Play()
		end
	end)
end
-- (B, 2026-12-19, phone UI) the notice opens: a toast still on screen goes away and waits like a new one (its first time
-- kept); the notice closes: the waiting toast shows if it is at most 4 s old
player:GetAttributeChangedSignal("NoticeUp"):Connect(function()
	if player:GetAttribute("NoticeUp") == true then
		local shownAt = toast:GetAttribute("ShownAt")
		if Device.compact() and typeof(shownAt) == "number" and os.clock() - shownAt < 1.6 and toast.TextTransparency < 1 then -- (B, 2026-12-19, phone UI, review) compact only
			toast:SetAttribute("QText", toast.Text)
			toast:SetAttribute("QColor", toast.TextColor3)
			toast:SetAttribute("QAt", shownAt)
			toastSeq += 1
			toast.TextTransparency = 1
			toastStroke.Transparency = 1
		end
		return
	end
	local text, at = toast:GetAttribute("QText"), toast:GetAttribute("QAt")
	toast:SetAttribute("QText", nil)
	if typeof(text) == "string" and typeof(at) == "number" and os.clock() - at <= 4 then
		showToast(text, toast:GetAttribute("QColor") :: Color3?)
	end
end)
-- (B, 2026-12-19, phone UI) a heist's first 3 s on a compact screen (showToast): InGame coming on arms the calm, which
-- starts once out of any menu or cutscene (the toast's attributes CalmArmed / CalmAt: the main chunk has no free local)
for _, key in { "InGame", "InMenu", "InCutscene" } do
	player:GetAttributeChangedSignal(key):Connect(function()
		if key == "InGame" then
			toast:SetAttribute("CalmArmed", player:GetAttribute("InGame") == true)
		end
		if toast:GetAttribute("CalmArmed") == true and not inMenu() then
			toast:SetAttribute("CalmArmed", false)
			toast:SetAttribute("CalmAt", os.clock())
			-- a toast up for under 1 s goes too (the Tool attribute can reach this client just before InGame)
			local shownAt = toast:GetAttribute("ShownAt")
			if Device.compact() and typeof(shownAt) == "number" and os.clock() - shownAt < 1 and toast.TextTransparency < 1 then
				toastSeq += 1
				toast.TextTransparency = 1
				toastStroke.Transparency = 1
			end
		end
	end)
end
toast:SetAttribute("CalmArmed", player:GetAttribute("InGame") == true and inMenu()) -- (B, 2026-12-19, phone UI) already in a heist
if player:GetAttribute("InGame") == true and not inMenu() then
	toast:SetAttribute("CalmAt", os.clock()) -- (B, 2026-12-19, phone UI)
end

----------------------------------------------------------------------------------------------------
-- Hold pose (the default "toolnone" arm pose, so other players see the tool held up)
----------------------------------------------------------------------------------------------------

local holdTrack: AnimationTrack? = nil
local function setHoldPose(on: boolean)
	if holdTrack then
		holdTrack:Stop(0.15)
		holdTrack = nil
	end
	-- (B, 2026-11-25) no tool pose in the hideout lobby: nothing is held there (the InLobby hook plays it again on leaving)
	if not on or player:GetAttribute("InLobby") == true then
		return
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		return
	end
	local id = "rbxassetid://507768375"
	local animate = character and character:FindFirstChild("Animate")
	local folder = animate and animate:FindFirstChild("toolnone")
	local anim = folder and folder:FindFirstChildWhichIsA("Animation")
	if anim and anim.AnimationId ~= "" then
		id = anim.AnimationId
	end
	local a = Instance.new("Animation")
	a.AnimationId = id
	local ok, track = pcall(function()
		return animator:LoadAnimation(a)
	end)
	if ok and track then
		track.Priority = Enum.AnimationPriority.Action
		track.Looped = true
		track:Play(0.15)
		holdTrack = track
	end
end

----------------------------------------------------------------------------------------------------
-- Equipping
----------------------------------------------------------------------------------------------------

local function release()
	streamCredit = 0
	local was = holding
	if holding then
		holding = false
		touchToggle = false
		toolUse:FireServer("Release", camera.CFrame.LookVector)
	end
	if ownStream then
		dropStream(ownStream)
		ownStream = nil
	end
	setStreamSound(false)
	if was and currentDef then
		if currentDef.Id == "BillVacuum" then
			play(viewPlayer, "4_Arresto")
		elseif currentDef.Id == "LuckyDie" then
			task.delay(0.7, function()
				if not holding and currentDef and currentDef.Id == "LuckyDie" then
					play(viewPlayer, "Idle")
					play(view2Player, "Idle")
				end
			end)
		end
	end
end

local function onToolChanged()
	local id = player:GetAttribute("Tool")
	release()
	currentId = if typeof(id) == "string" then id else HAND
	currentDef = ToolConfig.ById[currentId]
	currentStats = if currentDef then statsOf(player, currentId) else {}
	holding = false
	touchToggle = false
	-- localNext is kept (Agent A, 2026-11-13): the server's cooldown is per player, not per tool, so a pulse right after a
	-- switch would be predicted, refused and put back
	pulseQueued = false
	streamCredit = 0
	hideFrom, hideTo = 0, 0
	rollLabel.Visible = false
	if currentDef and not weaponOut() then
		buildView(currentId)
	else
		clearView()
	end
	refreshSlot()
	setHoldPose(currentDef ~= nil and not weaponOut())
	if currentDef then
		showToast(currentDef.Name, GOLD)
	elseif not inMenu() then
		showToast("HAND", Color3.new(1, 1, 1))
	end
	-- a switch sounds too (Agent A, 2026-11-22): a short whoosh, Pro Sound Effects (the intro's swing whoosh)
	if not inMenu() and player:GetAttribute("InGame") == true then
		Feedback.playId("rbxassetid://9120972444", 0.22, 1.3, 0.02)
	end
end

----------------------------------------------------------------------------------------------------
-- Using
----------------------------------------------------------------------------------------------------

-- Pre-rolled dice (Agent A, 2026-11-13): the server tells us the next pairs (attributes DiceNext, r1 * 10 + r2, and
-- DiceIndex), so the roll, its clip and every item it takes show at the click; the server's answer only confirms them.
local diceSent: { number } = {} -- send times of our dice pulses the server has not used yet
local diceShown: { number } = {} -- the pairs shown at the click, oldest first, waiting for the server's roll
local diceIndexSeen = (player:GetAttribute("DiceIndex") :: number?) or 1
player:GetAttributeChangedSignal("DiceIndex"):Connect(function()
	local now = (player:GetAttribute("DiceIndex") :: number?) or 1
	for _ = 1, math.max(0, now - diceIndexSeen) do
		table.remove(diceSent, 1)
	end
	diceIndexSeen = now
end)
local function nextDice(): number?
	local t = os.clock()
	while diceSent[1] and t - diceSent[1] > 2 do
		table.remove(diceSent, 1) -- never used: the server refused that pulse
	end
	local list = string.split(tostring(player:GetAttribute("DiceNext") or ""), " ")
	return tonumber(list[#diceSent + 1])
end

-- (Agent A, 2026-11-21) why a use took nothing, under the crosshair: a full bag ("BAG FULL", the refusal sound), or,
-- with the aim on the pile, "TOO FAR" past the reach / "NOTHING IN RANGE". Aiming elsewhere stays quiet. One cue per
-- 0.45 s at most.
local lastToolCue = 0
local function bagFull(): boolean
	local space, cap = player:GetAttribute("BagSpace"), player:GetAttribute("BagCapacity")
	return typeof(space) == "number" and typeof(cap) == "number" and cap > 0 and space >= cap
		and player:GetAttribute("BagUnlimited") ~= true -- (A, 2026-12-11) the MAX TOOL's bag has no limit
end
-- (Agent A, 2026-11-24) packs heavier than the equipped tool lifts: now and then "TOO HEAVY!" over one of them, with
-- the first tool that lifts it (Feedback.heavyProbe: at most every 15 s, rarer later)
local EconomyToolLift = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Economy")).ToolLift
local function toolLift(): number
	return if currentDef then EconomyToolLift(currentDef.Id) else 1
end
local function heavyLook(eye: Vector3, aim: Vector3, reach: number)
	if not Feedback.heavyReady() then
		return
	end
	local hit = workspace:Raycast(eye, aim * 90, pileRay)
	if hit then
		Feedback.heavyProbe(hit.Position, eye, reach, 5, toolLift())
	end
end
local function toolCue(eye: Vector3, aim: Vector3, reach: number, took: boolean): boolean
	heavyLook(eye, aim, reach)
	local now = os.clock()
	if now - lastToolCue < 0.45 or player:GetAttribute("InGame") ~= true then
		return false
	end
	if bagFull() then
		lastToolCue = now
		Feedback.tag(if ToolConfig.RackV2 then "FULL!" else "BAG FULL!", Feedback.Colors.Bad, "Refuse") -- (B, 2026-12-18, RackV2) no bags: the tool is full
		return true
	end
	if took then
		return false
	end
	local hit = workspace:Raycast(eye, aim * 90, pileRay)
	if not hit then
		if currentDef and currentDef.Id == "BandMagnet" then
			-- (A, 2026-12-22) it took the cash around the player before, wherever they looked: say what it wants now
			lastToolCue = now
			Feedback.tag("AIM AT THE CASH", Feedback.Colors.Gold, "Dud")
			return true
		end
		return false
	end
	lastToolCue = now
	-- (A, 2026-12-22) the magnet: no spare stud, or a hole just past its reach said NOTHING IN RANGE
	if (hit.Position - eye).Magnitude > reach + (if currentDef and currentDef.Id == "BandMagnet" then 0 else 1) then
		-- (B, 2026-12-19, phone UI) touch: a takeable item in reach below the aim (camera level, standing on the pile): look down
		local below = false
		if Device.input() == "touch" then
			local liftOf = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Economy")).LiftOfPart
			for _, part in workspace:GetPartBoundsInRadius(eye, reach, toolOverlap) do
				local to = part.Position - eye
				if part:GetAttribute("Grabbable") == true and to.Magnitude <= reach and to.Unit.Y < aim.Y and liftOf(part) <= toolLift() then
					below = true
					break
				end
			end
		end
		Feedback.tag(if below then "LOOK DOWN" else "TOO FAR", Feedback.Colors.Gold, "Dud")
	elseif Feedback.steepNear(hit.Position, eye, reach, 5) then
		Feedback.steepCue() -- (A, 2026-11-22) only the slope rule holds the items here: dig from another spot
	elseif Feedback.heavyNear(hit.Position, eye, reach, 5, toolLift()) then
		Feedback.tag("TOO HEAVY!", Feedback.Colors.Bad, "Dud") -- (A, 2026-11-24) only packs this tool can't lift here
	else
		Feedback.tag("NOTHING IN RANGE", Feedback.Colors.Grey, "Dud")
	end
	return true
end

-- a stream (the vacuums) with nothing in its cone for 0.6 s says why, at most every 1.6 s (Agent A, 2026-11-22)
local streamEmptySince: number? = nil
local lastStreamCue = 0

local function localPulse()
	local def = currentDef
	if not def or def.Mode == "Stream" then
		return
	end
	local now = os.clock()
	if now < localNext then
		return
	end
	local period = currentStats.Cooldown or currentStats.Interval or 1
	localNext = now + period
	actionAt = now
	-- (A, 2026-12-11, record A-2026-12-11-grab-feel-adjustments: the cooldowns are 40% shorter) a period shorter than the
	-- tool's motion (a GRAB SPEED reward on the fastest levels) plays its rhythm faster, as the RenderStepped motion
	local actionScale = if ACTION_TIME[def.Shape] then math.min(1, period * 0.95 / ACTION_TIME[def.Shape]) else 1
	refillSlot(period)
	local eye, root = alive()
	if not eye then
		return
	end
	local aim = camera.CFrame.LookVector
	-- client prediction (Agent A, 2026-11-13, user: the money must fly at the click): this pulse's items (the same
	-- shape as the server's) fly now; the server takes exactly these if its own selection agrees, or they go back
	local picks: { BasePart } = {}
	local requestId: number? = nil
	local diceCode: number? = nil
	local point: Vector3? = nil -- where a "Scoop" aim hit the pile: the server centres its shape there too (Agent A)
	if (def.Mode == "Pulse" or def.Mode == "Dice") and root then
		local parts, at = ToolShapes.Select(def.Shape, currentStats, eye, aim, root.CFrame, toolOverlap, pileRay)
		point = at
		local count = currentStats.Items or 1
		if def.Mode == "Dice" then
			-- the next pre-rolled pair: the whole roll flies now (Agent A, 2026-11-13). Not known yet: the smallest roll flies
			-- now and the rest with the server's answer, as before
			diceCode = nextDice()
			local double = (currentStats.Dice or 1) >= 2
			local pips = if diceCode then (diceCode // 10) + (if double then diceCode % 10 else 0) else (if double then 2 else 1)
			count = math.max(1, math.floor(pips * (currentStats.PerPip or 1) * (currentStats.Multiplier or 1) * (currentStats.Yield or 1) + 0.5))
		end
		-- (Agent A, 2026-11-17) the banknotes leave the pile at the tool's rhythm and in the order its motion passes them
		local rhythm: { [string]: any }? = nil
		local rh = RHYTHM[def.Id]
		if rh then
			local axis: Vector3? = nil
			if rh.Order == "Sweep" then
				axis = -camera.CFrame.RightVector
			elseif rh.Order == "Far" then
				local flat = Vector3.new(aim.X, 0, aim.Z)
				axis = if flat.Magnitude > 0.2 then -flat.Unit else -root.CFrame.LookVector
			end
			rhythm = { Start = rh.Start * actionScale, Span = rh.Span * actionScale, Origin = eye, Axis = axis }
		end
		picks, requestId = predict(parts, count, true, rhythm)
		toolCue(eye, aim, currentStats.Reach or LoopConfig.GrabRange, #parts > 0)
	end
	toolUse:FireServer("Pulse", aim, eye, slotIds(picks), requestId, point)
	if def.Mode == "Pulse" then
		local hit: Vector3? = nil
		if def.Shape == "Scoop" then
			local r = workspace:Raycast(eye, aim * currentStats.Reach, pileRay)
			hit = if r then r.Position else nil
		end
		drawArea(def, currentStats, eye, aim, hit, root, actionScale)
		toolSound(def, nil)
		if def.Id == "BandMagnet" then
			magnetPulse(viewModel)
		end
	elseif def.Mode == "Dice" then
		diceSound(nil)
		-- (Agent A, 2026-11-27, quality pass) the roll lands where you aim: a red burst, bigger for a bigger roll
		local landed = workspace:Raycast(eye, aim * (currentStats.Reach or 12), pileRay)
		if landed then
			local pips = if diceCode then diceCode // 10 else 1
			task.delay(0.3, burst, landed.Position, 1.2 + pips * 0.35, FX_COLOR.LuckyDie, 8 + pips * 4)
			if pips >= 6 then -- (round 2) a six earns a gold ring on top
				task.delay(0.34, ring, landed.Position + Vector3.new(0, 0.4, 0), 1, 5, 0.3, GOLD, 22, 0.55)
			end
		end
		table.insert(diceSent, os.clock())
		if diceCode then
			local double = (currentStats.Dice or 1) >= 2
			showRollAnim(diceCode // 10, if double then diceCode % 10 else nil)
			table.insert(diceShown, diceCode)
		end
	elseif def.Mode == "Chain" then
		toolSound(def, nil)
		-- the chip leaves the hand (Lancio), flies (same ray as the server) and comes back (Ritorno); the waves come
		-- from the server
		play(viewPlayer, "Lancio")
		play(view2Player, "Lancio")
		hideFrom, hideTo = now + 0.3, now + 0.45 -- (A, 2026-11-27 round 3: was 0.6, the hand sat empty)
		local skip: { Instance } = { fxFolder, camera }
		if player.Character then
			table.insert(skip, player.Character :: Instance)
		end
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = skip
		-- DOUBLE CHIP: chip 1 left of the aim (left hand), chip 2 right (right hand), as the server throws them
		local chips = math.min(2, math.max(1, math.floor(currentStats.Chips or 1)))
		local spread = math.rad(currentStats.ChipSpread or 8)
		for k = 1, chips do
			local turn = if chips >= 2 then (if k == 1 then spread else -spread) else 0
			local dir = CFrame.Angles(0, turn, 0):VectorToWorldSpace(aim)
			local r = workspace:Raycast(eye, dir * currentStats.Reach, pileRay)
			local to = if r then r.Position else eye + dir * currentStats.Reach
			if not r then
				local any = workspace:Raycast(eye, dir * currentStats.Reach, params)
				to = if any then any.Position else to
			end
			local hand = if chips >= 2 and k == 1 then view2Tip else viewTip
			local flightTime = math.clamp((to - eye).Magnitude / currentStats.Speed, 0.15, 1.2)
			if not r and k == 1 then
				-- (Agent A, 2026-11-22) a chip that lands off the pile says so when it lands
				task.delay(flightTime + 0.28, function()
					if currentDef == def and player:GetAttribute("InGame") == true then
						Feedback.tag("MISSED THE PILE", Feedback.Colors.Grey, "Dud")
					end
				end)
			end
			if r then
				-- the chain's first wave flies when the chip lands (the server's wave 1: the nearest SeedCount items)
				local landing = r.Position
				local stats = currentStats
				task.delay(flightTime, function()
					if currentDef == def then
						local seed = ToolShapes.ChainSeed(landing, stats.SeedRadius or 3, math.max(1, math.floor((stats.SeedCount or 4) + 0.5)), toolOverlap)
						predict(seed, #seed, false)
					end
				end)
			end
			task.delay(0.28, function()
				local from = if hand and hand.Parent then hand.WorldPosition else eye + dir * 1.5 + Vector3.new(0, -0.6, 0)
				throwChip(from, to, math.max(0.12, flightTime - 0.2), r ~= nil, player, k)
			end)
		end
	end
end

local streamHeldAt = 0 -- when the current stream started (the nozzle's shudder eases in from there)
local lastIntakeRing = 0
local function press(aim: Vector3)
	if not currentDef or inMenu() or not alive() or weaponOut() then
		return
	end
	holding = true
	lastAim = aim
	lastAimSent = os.clock()
	if currentDef.Mode ~= "Stream" and os.clock() < localNext - 0.25 then
		Feedback.cooldownNudge() -- (Agent A, 2026-11-22: a press during the cooldown did nothing visible)
	end
	toolUse:FireServer("Press", aim)
	if currentDef.Mode == "Stream" and bagFull() then
		local eye = alive()
		if eye then
			toolCue(eye, aim, currentStats.Reach or LoopConfig.GrabRange, true) -- (the vacuum with a full bag)
		end
	end
	if currentDef.Mode == "Stream" then
		-- the first item flies at the press (the server allows a predicting stream STREAM_DEBT items ahead of its credit)
		streamCredit = 1
		streamCreditAt = os.clock()
		streamHeldAt = os.clock()
		streamTickAt = 0
		setStreamSound(true, currentDef)
		if currentDef.Id == "BillVacuum" then
			play(viewPlayer, "2_Avvio")
		end
	else
		local before = localNext
		localPulse()
		if localNext == before and localNext - os.clock() <= PRESS_EARLY then
			pulseQueued = true -- pulses as soon as the cooldown ends, even if released by then
		end
	end
end

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	if currentDef and Device.is("Use", input) then
		press(camera.CFrame.LookVector)
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if Device.is("Use", input) then
		if not touchToggle then
			release()
		end
	end
end)
-- (A, 2026-12-23, record A-2026-12-22-magnet-aimed-pull round 4) the window loses focus (Alt-Tab) while Use is held: the
-- key's end may never arrive, so the hold ends here. A vacuum toggled on by touch stays on, as above
UserInputService.WindowFocusReleased:Connect(function()
	if not touchToggle then
		pulseQueued = false
		release()
	end
end)

-- the touch pad's button (Device's action bus): held like the mouse button
Device.on("Use", function(down)
	if down then
		if currentDef then
			touchToggle = false
			press(camera.CFrame.LookVector)
			-- (Agent A, 2026-11-23) the pad's vacuum button is a toggle (DeviceControls): its "up" comes only at the next
			-- press, so a mouse button lifting (Studio, a touch-screen laptop) must not end the stream
			if currentDef.Mode == "Stream" then
				touchToggle = holding
			end
		end
	elseif not touchToggle or (currentDef ~= nil and currentDef.Mode == "Stream") then
		release()
	end
end)
Device.Changed:Connect(function()
	if badge then
		Device.badge(badge, "Slot1")
	end
end)

-- touch (B, 2026-12-05): a finger down on the world uses the tool at the crosshair while it is held (RenderStepped,
-- Shared/TouchHold); only the vacuums keep a tap toggle: a tap starts the stream and the next tap stops it
UserInputService.TouchTapInWorld:Connect(function(_position, processedByUI)
	if processedByUI or not currentDef or currentDef.Mode ~= "Stream" then
		return
	end
	if touchToggle then
		touchToggle = false
		release()
	else
		press(camera.CFrame.LookVector)
		touchToggle = holding
	end
end)

----------------------------------------------------------------------------------------------------
-- Other players: held die rolls, pulses, throws, waves, streams
----------------------------------------------------------------------------------------------------

local function heldModel(who: Player): Model?
	local character = who.Character
	local held = character and character:FindFirstChild("WH_HeldTool")
	return if held and held:IsA("Model") then held else nil
end
local function heldPart(who: Player, name: string): BasePart?
	local held = heldModel(who)
	local p = held and held:FindFirstChild(name, true)
	return if p and p:IsA("BasePart") then p else nil
end

toolFx.OnClientEvent:Connect(function(kind: unknown, who: unknown, id: unknown, data: unknown)
	if typeof(kind) ~= "string" or typeof(who) ~= "Instance" or not (who :: Instance):IsA("Player") or typeof(id) ~= "string" or typeof(data) ~= "table" then
		return
	end
	local grabber = who :: Player
	local def = ToolConfig.ById[id :: string]
	if not def then
		return
	end
	local d = data :: { [string]: any }
	local own = grabber == player
	local s = statsOf(grabber, def.Id)
	if kind == "Pulse" then
		if not own and typeof(d.Eye) == "Vector3" and typeof(d.Aim) == "Vector3" then
			local character = grabber.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			drawArea(def, s, d.Eye, d.Aim, if typeof(d.Hit) == "Vector3" then d.Hit else nil, if root and root:IsA("BasePart") then root else nil)
			toolSound(def, heldPart(grabber, "Handle"))
			if def.Id == "BandMagnet" then
				magnetPulse(heldModel(grabber))
			end
		end
	elseif kind == "Dice" then
		local roll = if typeof(d.Roll) == "number" then math.clamp(math.floor(d.Roll), 1, 6) else 1
		local roll2: number? = if typeof(d.Roll2) == "number" then math.clamp(math.floor(d.Roll2), 1, 6) else nil
		if own then
			-- already shown at the click (pre-rolled pair); shown now only if it was not known then or differs
			local shown = table.remove(diceShown, 1)
			if shown == nil or shown // 10 ~= roll or (roll2 ~= nil and shown % 10 ~= roll2) then
				table.clear(diceShown)
				showRollAnim(roll, roll2)
			end
		else
			showRoll(heldPart(grabber, "Handle"), roll, roll2)
			diceSound(heldPart(grabber, "Handle"))
		end
		if typeof(d.Hit) == "Vector3" then
			drawArea(ToolConfig.ById.CashBucket, s, Vector3.zero, Vector3.zero, d.Hit, nil)
		end
	elseif kind == "Throw" then
		if not own and typeof(d.From) == "Vector3" and typeof(d.To) == "Vector3" and typeof(d.Time) == "number" then
			throwChip(d.From, d.To, d.Time, d.Hit == true, grabber, if typeof(d.Chip) == "number" then d.Chip else 1)
			toolSound(def, heldPart(grabber, "Handle"))
		end
	elseif kind == "Wave" then
		if typeof(d.Positions) == "table" then
			waveFlashes(d.Positions, if typeof(d.Wave) == "number" then d.Wave else 1)
			-- money rush: the own chain's later waves (wave 1 was predicted at the landing)
			if own and typeof(d.Wave) == "number" and d.Wave > 1 then
				MoneyRush.Positions(d.Positions, MoneyRush.TierOf(def.Id))
			end
		end
		local list = flights[grabber]
		local flight = if list then list[if typeof(d.Chip) == "number" then d.Chip else 1] else nil
		if flight then
			flight.LastWave = os.clock()
			play(flight.Player, "Catena")
		end
	elseif kind == "Bought" and own then
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			ring(root.Position - Vector3.new(0, 2.5, 0), 1, 6, 0.6, GOLD, 26)
		end
		local cascade = soundsFolder:FindFirstChild("CoinCascade")
		playSound(nil, cascade, 0.6, 1, nil)
	end
end)

local otherStreams: { [Player]: Stream } = {}

----------------------------------------------------------------------------------------------------
-- Rack: per-player prompt texts, turning display models
----------------------------------------------------------------------------------------------------

local rack = casino:WaitForChild("ToolRack", 10)
local rackPrompts: { ProximityPrompt } = {}
local function formatNumber(n: number): string
	local str = tostring(math.floor(n))
	return (str:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end
-- Black Market gear (Agent B, 2026-11-20, record B-2026-11-20-black-market-gear): the player attribute Gear lists the
-- items this account unlocked with gems ("JackpotGauntlet,RoyalFlush"); a locked one's pad says "Black Market"
local function gearUnlocked(id: string): boolean
	local text = player:GetAttribute("Gear")
	return typeof(text) == "string" and table.find(string.split(text, ","), id) ~= nil
end
local function refreshRack()
	-- B (user 2026-11-17: "togli questo menu ... quando ti avvicini al tool lo prendi e lo equipaggi"): the pad buys or
	-- equips again (A's TOOLS window no longer opens). Tools are still bought in order (A): a tool whose previous one
	-- is not owned says "Locked" (the server refuses it with a notice).
	local set = owned()
	for _, prompt in rackPrompts do
		local id = prompt:GetAttribute("ToolId")
		local def = if typeof(id) == "string" then ToolConfig.ById[id] else nil
		if def then
			local before = ToolConfig.ByNumber[def.Number - 1]
			if def.Id == currentId then
				prompt.ActionText = "Equipped"
			elseif set[def.Id] then
				prompt.ActionText = "Equip"
			elseif (def :: any).BlackMarket and not gearUnlocked(def.Id) then
				prompt.ActionText = "Black Market"
			elseif before and before.Id ~= HAND and not set[before.Id] then
				prompt.ActionText = "Locked"
			else
				prompt.ActionText = "Buy: " .. formatNumber((require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ShopPrice")) :: any).For(Players.LocalPlayer, def.Cost)) .. " tokens" -- VIP: 20% off (B, 2026-11-21)
			end
		end
	end
end
if rack then
	for _, d in rack:GetDescendants() do
		if d:IsA("ProximityPrompt") and d:GetAttribute("Action") == "ToolRack" then
			table.insert(rackPrompts, d)
		end
	end
	-- the display models turn in StarterPlayerScripts.RackDisplay (Agent A, 2026-11-24, record A-2026-11-24-rack-display-spin):
	-- turned here as whole models, a part that streamed in later stayed behind and the tool came apart
end
player:GetAttributeChangedSignal("ToolsOwned"):Connect(refreshRack)
player:GetAttributeChangedSignal("Gear"):Connect(refreshRack)
-- Economy v5 (Agent A, 2026-11-16): prices follow the crew's price factor (def.Cost), set at the first PLAY
require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Economy")).OnPrices(function()
	refreshRack()
end)

----------------------------------------------------------------------------------------------------
-- Frame loop
----------------------------------------------------------------------------------------------------

----------------------------------------------------------------------------------------------------
-- First-person hands (B, 2026-11-21, record B-2026-11-21-first-person-hands; user: "il player deve far vedere una mano
-- che raccoglie il cash / che utilizza i tool. adatta la mano/mani in base al tool e animazioni")
-- The right hand holds the tool (HandGrips.Tools: where and with which fingers), a second die / chip sits in the left
-- hand, and with no tool the bare right hand reaches, closes on the cash and pulls back at every grab (MountainGrab sets
-- the player attributes WH_HandGrabAt, then WH_HandGrab). The hands are HandRig models in the camera, in the avatar's
-- skin colour.
----------------------------------------------------------------------------------------------------

local handRigs: { [number]: any } = {}
local handSleeveOnly: { [number]: boolean } = {}
local handSkin: Color3? = nil
local handSkinAt = 0
local leftGrips: { [string]: any } = {}
local grabAt = -10
local grabDir = Vector3.new(0, 0, -1) -- toward the grabbed cash, camera space
local HAND_SLEEVE = Color3.fromRGB(34, 32, 42)

-- the hands on the tools (scale TOOL_BOOST); the bare hand has its own rig at size 1 (bareRig)
local function handRig(side: number): any
	local rig = handRigs[side]
	if not rig or not rig.Model.Parent then
		rig = HandRig.new(side, camera, TOOL_BOOST)
		handRigs[side] = rig
		handSleeveOnly[side] = false
		if handSkin then
			HandRig.setColors(rig, handSkin, HAND_SLEEVE)
		end
	end
	return rig
end

local function hideHand(side: number)
	local rig = handRigs[side]
	if rig and rig.Model.Parent then
		HandRig.hide(rig, camera)
	end
end

local bareRigRef: any = nil
local function bareRig(): any
	if not bareRigRef or not bareRigRef.Model.Parent then
		bareRigRef = HandRig.new(1, camera)
		if handSkin then
			HandRig.setColors(bareRigRef, handSkin, HAND_SLEEVE)
		end
	end
	return bareRigRef
end
local function hideBare()
	if bareRigRef and bareRigRef.Model.Parent then
		HandRig.hide(bareRigRef, camera)
	end
end

local function setSleeveOnly(side: number, on: boolean)
	if handSleeveOnly[side] ~= on then
		handSleeveOnly[side] = on
		HandRig.sleeveOnly(handRig(side), on)
	end
end

-- the avatar's skin, read once a second (the character loads late and can change)
local function refreshHandSkin(now: number)
	if now - handSkinAt < 1 then
		return
	end
	handSkinAt = now
	local skin = HandRig.skinOf(player.Character)
	if skin and skin ~= handSkin then
		handSkin = skin
		for _, rig in handRigs do
			HandRig.setColors(rig, skin, HAND_SLEEVE)
		end
		if bareRigRef then
			HandRig.setColors(bareRigRef, skin, HAND_SLEEVE)
		end
	end
end

local function elbowOf(g: any, side: number): Vector3
	local e = g.Elbow
	if not e then
		local d = HandGrips.Elbow
		e = Vector3.new(d.X * side, d.Y, d.Z)
	end
	return (camera.CFrame * CFrame.new(e)).Position
end

-- the hand on the shown tool: side 1 = the tool (right hand), -1 = the second die / chip (left hand). frame is where the
-- viewmodel is; while the chip flies the open hand waits where the chip will come back.
local function handOnTool(def: ToolConfig.ToolDef, side: number, frame: CFrame, visible: boolean, dt: number)
	local grips = HandGrips.Tools[def.Id]
	local g: any = grips and grips[1]
	local now = os.clock()
	local flying = not visible and def.Mode == "Chain" and now >= hideFrom and now < hideTo and alive() ~= nil and not inMenu()
	if not g or not (visible or flying) then
		hideHand(side)
		return
	end
	if side < 0 then
		local m = leftGrips[def.Id]
		if not m then
			m = HandGrips.mirror(g)
			leftGrips[def.Id] = m
		end
		g = m
	end
	setSleeveOnly(side, g.SleeveOnly == true)
	local pose = HandRig.Poses[g.Pose]
	local extra = CFrame.identity
	if flying then
		local v = VIEW[def.Id] or CFrame.new(0.9, -0.9, -1.7)
		if side < 0 then
			local rx, ry, rz = v:ToOrientation()
			v = CFrame.new(-v.X, v.Y, v.Z) * CFrame.fromOrientation(rx, -ry, -rz)
		end
		frame = camera.CFrame * v
		pose = HandRig.Poses.Open
	else
		local vp: ClipPlayer? = if side > 0 then viewPlayer else view2Player
		local clip = if vp then vp.Clip else nil
		if vp and clip then
			if clip:sub(1, 4) == "Roll" and vp.T < 0.3 then
				-- the die is tossed: the palm flicks up and opens
				pose = HandRig.Poses.Toss
				extra = CFrame.new(0, 0.08 * TOOL_BOOST * math.sin(math.pi * vp.T / 0.3), 0)
			elseif clip == "Lancio" then
				-- the chip is thrown: a flick forward, the fingers let go
				pose = HandRig.Poses.Toss
				extra = CFrame.new(0, 0, -0.14 * TOOL_BOOST * math.sin(math.pi * math.min(vp.T / 0.28, 1)))
			elseif clip == "Ritorno" then
				pose = HandRig.Poses.Open -- open for the catch; Idle closes it again
			end
		end
	end
	-- extra: in the tool's frame (up, forward); the grip, the hand and the sleeve at the tools' size
	HandRig.update(handRig(side), frame * extra * HandGrips.scaled(g.CF, TOOL_BOOST), pose, elbowOf(g, side), dt, 22, (g.Length or HandRig.SleeveLength) * TOOL_BOOST)
end

-- no tool: the bare right hand. At rest it hangs open at the bottom right. A grab (HandGrips.grab): it lunges open to
-- the cash, closes on a bundle, lifts it palm up into view, tucks it into the bag below and comes back empty. The bundle
-- in the hand is a copy of the grabbed kind's model; the real flying banknotes end in the hand too (WH_ToolIntake).
local handCash: BasePart? = nil
local handCashKind = ""
local grabKind = "" -- the kind grabbed ("" = nothing was taken: the hand closes on nothing)
local bareIntake: Vector3? = nil
local handAssets = ReplicatedStorage:WaitForChild("Assets")
local handKinds = (require(shared:WaitForChild("Economy")) :: any).Kinds

local function cashInHand(kind: string, palm: CFrame?, scale: number)
	if not palm or kind == "" or scale <= 0 then
		if handCash then
			handCash.Parent = nil
		end
		return
	end
	if not handCash or handCashKind ~= kind then
		if handCash then
			handCash:Destroy()
			handCash = nil
		end
		local def = handKinds[kind]
		local t = handAssets:FindFirstChild(if def then def.Template else "MoneyBundle") or handAssets:FindFirstChild("MoneyBundle")
		if not t or not t:IsA("BasePart") then
			return
		end
		local c = t:Clone()
		c.Name = "WH_HandCash"
		c.Anchored = true
		c.CanCollide = false
		c.CanQuery = false
		c.CanTouch = false
		c.CastShadow = false
		c:SetAttribute("Grabbable", nil)
		c:SetAttribute("BaseSize", t.Size)
		handCash, handCashKind = c, kind
	end
	local cash = handCash :: BasePart
	local base = cash:GetAttribute("BaseSize") :: Vector3
	local B = HandGrips.Bare
	local k = B.CashLength / math.max(base.X, base.Z) * scale
	cash.Size = base * k
	cash.CFrame = palm * CFrame.new(B.CashAt + Vector3.new(0, -base.Y * k / 2, 0))
	if cash.Parent ~= camera then
		cash.Parent = camera
	end
end

local function bareHand(show: boolean, now: number, dt: number)
	hideHand(-1)
	hideHand(1) -- the tools' hands
	if not show then
		hideBare()
		cashInHand("", nil, 0)
		bareIntake = nil
		return
	end
	local B = HandGrips.Bare
	local rig = bareRig()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local moving = humanoid and humanoid.MoveDirection.Magnitude > 0.1
	local bob = if moving then CFrame.new(math.sin(now * 9) * 0.03, math.abs(math.cos(now * 9)) * 0.035, 0) else CFrame.new(0, math.sin(now * 1.6) * 0.012, 0)
	local cd = player:GetAttribute("GrabCooldown")
	local gm = player:GetAttribute("BuffGrabSpeed") -- (A, 2026-12-03) the raid reward's GRAB SPEED, as MountainGrab
	local length = math.clamp((if typeof(cd) == "number" then cd else 1.25) / (if typeof(gm) == "number" and gm >= 1 and gm < 10 then gm else 1) * 0.7, 0.25, B.GrabTime)
	local u = (now - grabAt) / length
	local cf, cash = B.Rest, 0
	local pose: any
	local rate = 34
	if u >= 0 and u < 1 then
		local poseName: string
		cf, poseName, cash = HandGrips.grab(u, grabDir)
		pose = HandRig.Poses[poseName]
		-- (Agent A, 2026-11-27 round 2: a far lunge left a long dark sleeve and a tiny hand) the lunge stays within 1.1
		-- studs of the rest pose; the cash still flies to the hand
		local off = cf.Position - B.Rest.Position
		if off.Magnitude > 0.95 then -- (safety net: the redesigned scoop in HandGrips.grab stays within about 0.8)
			cf = CFrame.new(B.Rest.Position + off.Unit * 0.95) * cf.Rotation
		end
	else
		-- at rest: breathing, a slow finger roll, a drum of the fingers now and then
		local offset: CFrame
		offset, pose = HandGrips.idle(now, HandRig.Poses.Relaxed)
		cf = cf * offset
		rate = 14
	end
	local palm = camera.CFrame * bob * cf
	-- (Agent A, 2026-11-27 round 3: the sleeve swept across the view as a black bar) the elbow follows the hand most of
	-- the way, so the forearm moves with it instead of pivoting
	local shift = cf.Position - B.Rest.Position
	HandRig.update(rig, palm, pose, (camera.CFrame * CFrame.new(B.Elbow + shift * 0.8)).Position, dt, rate, 1.5)
	cashInHand(grabKind, palm, cash)
	bareIntake = (palm * CFrame.new(B.CashAt + Vector3.new(0, -0.08, 0))).Position
end

player:GetAttributeChangedSignal("WH_HandGrab"):Connect(function()
	local at = player:GetAttribute("WH_HandGrabAt")
	local kind = player:GetAttribute("WH_HandGrabKind")
	grabAt = os.clock()
	grabKind = if typeof(kind) == "string" then kind else ""
	local dir = if typeof(at) == "Vector3" then camera.CFrame:PointToObjectSpace(at) else Vector3.new(0, 0, -1)
	grabDir = if dir.Magnitude > 0.01 then dir.Unit else Vector3.new(0, 0, -1)
	-- (Agent A, 2026-11-27 round 2) the grab is felt: a swish, a chip pat and a few gold sparks at the cash
	playUseLayer("HandA", HAND_SWISH, TOOL_SOUND_GAIN)
	task.delay(0.2, playUseLayer, "HandB", HAND_PAT, TOOL_SOUND_GAIN)
	if typeof(at) == "Vector3" then
		task.delay(0.21, burst, at, 0.7, GOLD, 6)
		task.delay(0.2, cashChips, at, 8, 0.8, nil, 0.35) -- (round 3) bills spring off the pile at the scoop's contact
	end
end)

-- (B, 2026-12-05, record B-2026-12-05-five-item-list) a finger down on the world = Use held (Shared/TouchHold). Holding: the
-- hold comes from it; ProbeAt: when the next look for something to take is. In a block with the RenderStepped below
-- that uses it: the script is at Luau's 200 locals.
do
local touchUse = { Hold = require(shared:WaitForChild("TouchHold")), Holding = false, ProbeAt = 0,
	Told = false, StillAt = 0, StillLook = Vector3.zero } -- (A, 2026-12-22) a still finger the magnet can't use: said once
-- would a use at the crosshair take something now? (the shapes the pulse itself selects with; the chip: the aim reaches
-- the pile)
local function touchTakes(def: ToolConfig.ToolDef, eye: Vector3, root: BasePart?): boolean
	local aim = camera.CFrame.LookVector
	if (def.Mode == "Pulse" or def.Mode == "Dice") and root then
		local parts = ToolShapes.Select(def.Shape, currentStats, eye, aim, root.CFrame, toolOverlap, pileRay)
		return #parts > 0
	end
	return workspace:Raycast(eye, aim * (currentStats.Reach or LoopConfig.GrabRange), pileRay) ~= nil
end

RunService.RenderStepped:Connect(function(dt)
	local now = os.clock()
	local eye, root = alive()
	local menu = inMenu()
	local def = currentDef
	refreshHandSkin(now)

	-- (B, 2026-12-05, record B-2026-12-05-five-item-list) a finger down on the world (TouchHold) holds the tool at the
	-- crosshair, but only while a use takes something: it presses when the cooldown is ready and the aim would take cash,
	-- and lets go when a ready use would take none, so a finger turning the view off the pile swings nothing
	if def and def.Mode ~= "Stream" and eye and not menu and not weaponOut() and touchUse.Hold.down() then
		if not (touchUse.Holding and holding) then
			touchUse.Holding = false
			if now >= localNext and now >= touchUse.ProbeAt then
				touchUse.ProbeAt = now + 0.1
				if touchTakes(def, eye, root) then
					touchUse.Holding = true
					press(camera.CFrame.LookVector)
				end
			end
		elseif now >= localNext and not touchTakes(def, eye, root) then
			touchUse.Holding = false
			release()
		end
	elseif touchUse.Holding then
		touchUse.Holding = false
		if holding then
			release()
		end
	end

	-- own viewmodel
	if viewModel then
		-- (B, 2026-11-25) never in the hideout lobby (InLobby), even if InMenu is off there: nothing is held in the lobby
		local visible = def ~= nil and eye ~= nil and not menu and not (now >= hideFrom and now < hideTo)
			and player:GetAttribute("InLobby") ~= true
		local d = def :: ToolConfig.ToolDef
		-- (A, 2026-12-11, record A-2026-12-11-grab-feel-adjustments: the cooldowns are 40% shorter) a period shorter than the
		-- tool's motion (a GRAB SPEED reward on the fastest levels) plays the motion, the dice toss and the bucket's notes
		-- faster, so the next use never cuts them (localPulse scales the rhythm the same way)
		local actionScale = if def then math.min(1, (currentStats.Cooldown or currentStats.Interval or 1) * 0.95 / (if def.Mode == "Dice" then 0.645 else ACTION_TIME[def.Shape] or 0.64)) else 1
		local target: CFrame
		if not visible then
			target = camera.CFrame * CFrame.new(0, -50, 0)
			if not def or not eye or menu then
				rollLabel.Visible = false
			end
		else
			local character = player.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			local moving = humanoid and humanoid.MoveDirection.Magnitude > 0.1
			-- (Agent A, 2026-11-27 round 5: reviewers read the tools as static between uses) a readable idle: a 0.03 bob at
			-- 1.2 Hz and a slow 1.5-degree sway
			local bob = if moving then CFrame.new(math.sin(now * 9) * 0.025, math.abs(math.cos(now * 9)) * 0.03, 0) else CFrame.new(0, math.sin(now * 7.5) * 0.03, 0) * CFrame.Angles(0, 0, math.rad(math.sin(now * 3.1) * 1.5))
			local anim = CFrame.identity
			if not viewPlayer then
				local length = if ACTION_TIME[d.Shape] then ACTION_TIME[d.Shape] * actionScale else nil
				if length and now - actionAt < length then
					anim = actionCF(d, (now - actionAt) / length)
				end
			end
			if d.Mode == "Stream" and holding then
				-- (Agent A, 2026-11-27, quality pass) the suction shudders the nozzle and pulls it back, easing in over 0.4 s,
				-- also while a baked clip plays (the industrial vacuum had no shudder at all)
				local k = math.clamp((now - streamHeldAt) / 0.4, 0, 1)
				anim = anim * CFrame.new(math.sin(now * 75) * 0.035 * k, math.cos(now * 63) * 0.03 * k, 0.12 * k) -- (round 4: random jitter did not read)
					* CFrame.Angles(0, 0, math.rad(math.sin(now * 38) * 0.7 * k))
			end
			target = camera.CFrame * (VIEW[d.Id] or CFrame.new(0.9, -0.9, -1.7)) * bob * anim
		end
		local vp = viewPlayer
		if vp and viewModel.PrimaryPart then
			local toss = CFrame.identity
			if d.Mode == "Dice" and visible then
				-- (Agent A, 2026-11-27 round 3: the die never left the hand) the roll tosses it up off the palm.
				-- (user, 2026-11-27: both dice jump, never in step) each toss gets a random speed (0.85-1.15) and
				-- height (0.9-1.1), picked from the roll's time, so no extra state and never the same twice
				local seed = actionAt * 7.31
				local k = (now - actionAt) / (0.5 * actionScale * (0.85 + 0.3 * ((math.sin(seed) * 43758.5453) % 1)))
				if k >= 0 and k < 1 then
					local h = 0.75 * (0.9 + 0.2 * ((math.sin(seed + 1.7) * 24634.6345) % 1))
					toss = CFrame.new(0, math.sin(k * math.pi) * h * TOOL_BOOST, -math.sin(k * math.pi) * 0.12)
				end
			end
			viewModel.PrimaryPart.CFrame = target * toss
			stepPlayer(vp, dt)
		else
			viewModel:PivotTo(target)
			if #bucketNotes > 0 then
				-- the scooped notes pop up out of the mouth on the lift, then fade (round 2)
				-- (A, 2026-12-11, review) their own 0.64 s window follows the scoop pace, so a fast scoop (a GRAB SPEED buff) never
				-- cuts them mid-fade
				local k = (now - actionAt) / math.min(1, (currentStats.Cooldown or 1) * 0.95 / 0.64)
				local show = visible and k >= 0.18 and k < 0.64
				local up = if show then easeOutBack(math.clamp((k - 0.18) / 0.14, 0, 1), 2) else 0
				for _, n in bucketNotes do
					n.Part.Transparency = if show then math.clamp((k - 0.5) / 0.14, 0, 1) else 1
					n.Part.CFrame = target * n.Local * CFrame.new(0, up * n.Rise, 0)
				end
			end
		end
		-- the hand that holds it (B, 2026-11-21)
		if def then
			handOnTool(def, 1, target, visible, dt)
		else
			hideHand(1)
		end
		if not view2Model then
			hideHand(-1)
		end
		-- the second die / chip: the same placement mirrored to the left hand
		if view2Model then
			local target2 = target
			if visible then
				local v = VIEW[d.Id] or CFrame.new(0.9, -0.9, -1.7)
				local rx, ry, rz = v:ToOrientation()
				local character = player.Character
				local humanoid = character and character:FindFirstChildOfClass("Humanoid")
				local moving = humanoid and humanoid.MoveDirection.Magnitude > 0.1
				local bob2 = if moving then CFrame.new(-math.sin(now * 9) * 0.025, math.abs(math.cos(now * 9 + 0.5)) * 0.03, 0) else CFrame.new(0, math.sin(now * 1.6 + 1) * 0.01, 0)
				target2 = camera.CFrame * CFrame.new(-v.X, v.Y, v.Z) * CFrame.fromOrientation(rx, -ry, -rz) * bob2
			end
			local vp2 = view2Player
			if vp2 and view2Model.PrimaryPart then
				-- (user, 2026-11-27) the second die jumps too, with its own random speed, height and a late start of
				-- up to 0.07 s, so the two never move together
				local toss2 = CFrame.identity
				if d.Mode == "Dice" and visible then
					local seed = actionAt * 7.31 + 3.3
					local k = (now - actionAt - 0.07 * actionScale * ((math.sin(seed + 2.9) * 31871.17) % 1)) / (0.5 * actionScale * (0.85 + 0.3 * ((math.sin(seed) * 43758.5453) % 1)))
					if k >= 0 and k < 1 then
						local h = 0.75 * (0.9 + 0.2 * ((math.sin(seed + 1.7) * 24634.6345) % 1))
						toss2 = CFrame.new(0, math.sin(k * math.pi) * h * TOOL_BOOST, -math.sin(k * math.pi) * 0.12)
					end
				end
				view2Model.PrimaryPart.CFrame = target2 * toss2
				stepPlayer(vp2, dt)
			else
				view2Model:PivotTo(target2)
			end
			if def then
				handOnTool(def, -1, target2, visible, dt) -- the left hand under the second one
			end
		end
		if visible and rollLabel.Visible and d.Mode == "Dice" then
			local focus: Vector3? = if viewFocus then viewFocus.Position elseif viewTip then viewTip.WorldPosition else nil
			if focus then
				local at = camera:WorldToViewportPoint(focus + camera.CFrame.UpVector * 0.42 * TOOL_BOOST)
				rollLabel.Position = UDim2.fromOffset(at.X, at.Y)
			end
		end
		if hoseEnd and hoseBeam then
			hoseEnd.WorldPosition = (camera.CFrame * CFrame.new(0.55, -2.4, 0.9)).Position
			local sucking = holding and def ~= nil and def.Mode == "Stream"
			hoseBeam.CurveSize0 = -0.6 + math.sin(now * (if sucking then 15 else 2)) * (if sucking then 0.22 else 0.08)
			hoseBeam.CurveSize1 = 0.8 + math.cos(now * (if sucking then 12 else 1.6)) * (if sucking then 0.18 else 0.06)
		end
	end

	-- no tool in view: the bare Hand (only with the Hand equipped, in the heist, no weapon out)
	if viewModel then
		hideBare()
		cashInHand("", nil, 0)
	else
		bareHand(def == nil and eye ~= nil and not menu and not weaponOut() and player:GetAttribute("InGame") == true
			and player:GetAttribute("InLobby") ~= true, now, dt)
	end

	-- money rush (B, 2026-11-17): the intake of the shown tool, for MoneyRush and for MountainGrab's own flyers
	local intakeWorld: Vector3? = nil
	if viewModel and def and eye and not menu and not weaponOut() and not (now >= hideFrom and now < hideTo) then
		intakeWorld = if viewTip and viewTip.Parent then viewTip.WorldPosition elseif viewFocus then viewFocus.Position else nil
	end
	MoneyRush.SetIntake(intakeWorld, if def then MoneyRush.TierOf(def.Id) else 0)
	local riverAt: Vector3? = nil
	if intakeWorld and def and def.Mode == "Stream" and holding and eye then
		local hitRiver = workspace:Raycast(eye, camera.CFrame.LookVector * (currentStats.Reach or 12), pileRay)
		riverAt = if hitRiver then hitRiver.Position else nil
	end
	MoneyRush.River(riverAt)
	local intakeAt = intakeWorld or (if not viewModel then bareIntake else nil) -- the bare hand takes the flying cash too (B, 2026-11-21)
	local intakeRel = if intakeAt then camera.CFrame:PointToObjectSpace(intakeAt) else nil
	local oldIntake = player:GetAttribute("WH_ToolIntake")
	if intakeRel then
		if typeof(oldIntake) ~= "Vector3" or (oldIntake - intakeRel).Magnitude > 0.03 then
			player:SetAttribute("WH_ToolIntake", intakeRel)
		end
	elseif oldIntake ~= nil then
		player:SetAttribute("WH_ToolIntake", nil)
	end

	-- (A, 2026-12-22, record A-2026-12-22-magnet-aimed-pull) a finger that takes nothing swings nothing (above). Held still
	-- for 0.3 s with the magnet, it hears why, once per touch
	if not touchUse.Hold.down() then
		touchUse.Told, touchUse.StillLook = false, Vector3.zero
	elseif intakeWorld and def and def.Id == "BandMagnet" and eye and not touchUse.Holding and not touchUse.Told and not menu and not weaponOut() then
		local look = camera.CFrame.LookVector
		if touchUse.StillLook:Dot(look) < 0.9994 then
			touchUse.StillAt, touchUse.StillLook = now, look
		elseif now - touchUse.StillAt > 0.3 and now >= localNext then
			touchUse.Told = toolCue(eye, look, currentStats.Reach or 0, false)
		end
	end

	-- a press shortly before the cooldown ended pulses when it ends
	if pulseQueued and (menu or not eye or not def or def.Mode == "Stream") then
		pulseQueued = false
	elseif pulseQueued and now >= localNext then
		pulseQueued = false
		if not holding then
			localPulse()
		end
	end

	-- held: keep pulsing locally at the tool's pace, keep the server's aim fresh
	if holding and (menu or not eye or not def) then
		release()
	elseif holding and def and eye then
		if def.Mode ~= "Stream" and now >= localNext then
			localPulse()
		end
		local aim = camera.CFrame.LookVector
		if def.Mode == "Stream" and root then
			-- client prediction (Agent A, 2026-11-13): the stream's items fly at once, at the server's items per second;
			-- their slot ids go to the server ("Want"), which takes them within the same credit
			local rate = currentStats.ItemsPerSecond or 0
			-- time since the last frame, counted from the press (the server's credit starts when the press arrives)
			streamCredit = math.min(streamCredit + rate * math.max(0, now - streamCreditAt), rate * STREAM_TICK * 2 + 1)
			streamCreditAt = now
			if now >= streamTickAt then
				streamTickAt = now + STREAM_TICK
				local n = math.floor(streamCredit)
				if n >= 1 then
					local parts = ToolShapes.Select(def.Shape, currentStats, eye, aim, root.CFrame, toolOverlap, pileRay)
					heavyLook(eye, aim, currentStats.Reach or LoopConfig.GrabRange) -- (A, 2026-11-24) TOO HEAVY! now and then
					-- (Agent A, 2026-11-17) a stream's cash sound is one smooth flow at its items per second
					local chosen = predict(parts, n, false, { Flow = true, Rate = rate })
					if #chosen > 0 then
						streamEmptySince = nil
						streamCredit -= #chosen
						lastAimSent = now
						lastAim = aim
						toolUse:FireServer("Want", aim, eye, slotIds(chosen))
					else
						streamCredit = math.min(streamCredit, 1) -- nothing in the cone: no burst saved up (as the server)
						streamEmptySince = streamEmptySince or now
						if now - (streamEmptySince :: number) > 0.6 and now - lastStreamCue > 1.6 then
							lastStreamCue = now
							toolCue(eye, aim, currentStats.Reach or LoopConfig.GrabRange, false)
						end
					end
				end
			end
		end
		if (now - lastAimSent >= 0.1 and aim:Dot(lastAim) < 0.9995) or now - lastAimSent >= 1 then
			lastAimSent = now
			lastAim = aim
			toolUse:FireServer("Aim", aim, eye)
		end
	end

	-- own stream visuals
	if def and def.Mode == "Stream" and holding and eye and viewTip then
		if not ownStream then
			ownStream = newStream(viewTip, FX_COLOR[def.Id] or def.Color)
		end
		updateStream(ownStream, eye, camera.CFrame.LookVector, currentStats)
		-- (Agent A, 2026-11-27 round 2: the tool itself showed no suction) magenta rings rush into the nozzle
		if now - lastIntakeRing > 0.2 then
			lastIntakeRing = now
			-- (round 3: a flat disc read as a stray orb) a ring of dots that closes into the nozzle
			local cf = camera.CFrame
			local tipAt = viewTip.WorldPosition
			local centre = tipAt + cf.LookVector * 1.8
			-- (round 4) bills visibly stream from the pile into the nozzle
			local eyeAt = cf.Position
			local onPile = workspace:Raycast(eyeAt, cf.LookVector * (currentStats.Reach or 12), pileRay)
			if onPile then
				cashChips(onPile.Position, 4, 1.6, tipAt, 0.34, 1.6)
			end
			for i = 1, 10 do
				local a = i / 10 * math.pi * 2
				local off = cf.RightVector * math.cos(a) + cf.UpVector * math.sin(a)
				local dot = newPart("IntakeDot", Vector3.new(0.14, 0.14, 0.14), CFrame.new(centre + off * 0.8), FX_COLOR.IndustrialVacuum, 0.1, Enum.PartType.Ball)
				fadeOut(dot, 0.22, { CFrame = CFrame.new(tipAt + off * 0.12) })
			end
		end
		if slotFill then
			slotFill.Size = UDim2.fromScale(1, 0.75 + 0.25 * math.abs(math.sin(now * 6)))
		end
	elseif ownStream then
		dropStream(ownStream)
		ownStream = nil
		if slotFill then
			slotFill.Size = UDim2.fromScale(1, 1)
		end
	end

	-- other players' streams
	for _, other in Players:GetPlayers() do
		if other ~= player then
			local on = other:GetAttribute("ToolStream") == true
			local st = otherStreams[other]
			-- (the tool and its nozzle are looked up only while that player streams: no deep search per player per frame)
			local tool = if on then other:GetAttribute("Tool") else nil
			local odef = if typeof(tool) == "string" then ToolConfig.ById[tool] else nil
			local tipPart = if odef then heldPart(other, "Handle") else nil
			local tip = tipPart and tipPart:FindFirstChild("Tip")
			if on and odef and tip and tip:IsA("Attachment") then
				if not st then
					st = newStream(tip, FX_COLOR[odef.Id] or odef.Color)
					otherStreams[other] = st
				end
				local s = statsOf(other, odef.Id)
				local character = other.Character
				local head = character and character:FindFirstChild("Head")
				local from = if head and head:IsA("BasePart") then head.Position else tip.WorldPosition
				local look = tip.WorldCFrame.LookVector
				updateStream(st :: Stream, from, (look + Vector3.new(0, -0.15, 0)).Unit, s)
			elseif st then
				dropStream(st)
				otherStreams[other] = nil
			end
		end
	end

	-- (the rack displays turn in RackDisplay since 2026-11-24)
end)
end -- (B, 2026-12-05) the touchUse block

-- first person: while a tool is equipped the raised right arm and the held model (seen by the others) would float in
-- front of the camera; the viewmodel stands in for them, so they are hidden on this client only (after the camera
-- module, which sets the character's transparency every frame)
local ARM_PARTS = { "RightUpperArm", "RightLowerArm", "RightHand", "Right Arm" }
local armHidden = false
-- (Agent A, 2026-11-13, performance audit) a held model's parts and hose, listed once instead of GetDescendants every
-- frame; the list is rebuilt if anything is added to the model later (streaming)
-- (A, 2026-11-29, record A-2026-11-29-floating-jackpot-text; user: a "JACKPOT" writing and some "7"s floating in the air
-- now and then) LocalTransparencyModifier hides a held model's parts but not text drawn on them: the Jackpot Gauntlet's
-- Marquee ("JACKPOT") and reel symbols ("7") are SurfaceGuis, so they floated wherever the character's hand was. Guis and
-- Decals are listed too, and hidden with the parts (this client only; other players still see the whole held tool).
type HeldInfo = { Parts: { BasePart }, Hose: Beam?, Guis: { LayerCollector }, Decals: { Decal } }
local heldInfoCache: { [Instance]: HeldInfo } = setmetatable({}, { __mode = "k" }) :: any
local function heldInfo(m: Instance): HeldInfo
	local info = heldInfoCache[m]
	if info then
		return info
	end
	local parts: { BasePart } = {}
	local guis: { LayerCollector } = {}
	local decals: { Decal } = {}
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then
			table.insert(parts, d)
		elseif d:IsA("SurfaceGui") or d:IsA("BillboardGui") then
			table.insert(guis, d)
		elseif d:IsA("Decal") then -- (Texture is a Decal too)
			table.insert(decals, d)
		end
	end
	local hose = m:FindFirstChild("Hose", true)
	local fresh: HeldInfo = { Parts = parts, Hose = if hose and hose:IsA("Beam") then hose else nil, Guis = guis, Decals = decals }
	if heldInfoCache[m] == nil and not m:GetAttribute("WH_HeldWatched") then
		m:SetAttribute("WH_HeldWatched", true)
		m.DescendantAdded:Connect(function()
			heldInfoCache[m] = nil
		end)
	end
	heldInfoCache[m] = fresh
	return fresh
end
RunService:BindToRenderStep("WH_ToolHideArm", Enum.RenderPriority.Camera.Value + 1, function()
	local character = player.Character
	if not character then
		return
	end
	-- (B, 2026-11-25, user: "sono senza braccio") never in the hideout lobby (InLobby): the camera is third person there and
	-- no tool is held, so the right arm stays visible
	local hide = currentDef ~= nil and player:GetAttribute("InLobby") ~= true
	if not hide and not armHidden then
		return
	end
	armHidden = hide
	local value = if hide then 1 else 0
	for _, name in ARM_PARTS do
		local p = character:FindFirstChild(name)
		if p and p:IsA("BasePart") then
			p.LocalTransparencyModifier = value
		end
	end
	for _, name in { "WH_HeldTool", "WH_HeldPack" } do
		local m = character:FindFirstChild(name)
		if m then
			local info = heldInfo(m)
			for _, d in info.Parts do
				d.LocalTransparencyModifier = value
			end
			for _, g in info.Guis do -- (A, 2026-11-29) the text on the held model (JACKPOT, 7) hides with it
				g.Enabled = not hide
			end
			for _, dc in info.Decals do
				dc.LocalTransparencyModifier = value
			end
			local hose = info.Hose
			if hose then
				hose.Enabled = not hide
			end
		end
	end
end)

Players.PlayerRemoving:Connect(function(other)
	dropStream(otherStreams[other])
	otherStreams[other] = nil
	flights[other] = nil
end)

player:GetAttributeChangedSignal("Tool"):Connect(function()
	onToolChanged()
	refreshRack()
end)
-- an upgrade bought for the equipped tool: its new stats apply at once (cooldown fill, areas, stream cone)
player.AttributeChanged:Connect(function(name)
	if currentDef and (name:sub(1, 3) == "Up_" or name == "BuffGrabSpeed") then -- (A, 2026-12-03) and the raid reward
		currentStats = statsOf(player, currentDef.Id)
		-- DOUBLE DIE / DOUBLE CHIP bought while holding the tool: the second one appears in the left hand at once
		if name == "Up_DieDouble" or name == "Up_ChipDouble" then
			buildView(currentDef.Id)
		end
	end
end)
player.CharacterAdded:Connect(function(character)
	character:WaitForChild("Humanoid", 10)
	release()
	setHoldPose(currentDef ~= nil)
end)
-- the weapon slot: while a weapon is out the tool is put away; it comes back as it was
-- (A, 2026-12-13, record A-2026-12-13-throwable-slot) the weapon drawn or the PIGGY POP in hand (PiggyArmed). One
-- AttributeChanged listener, not a named local: this chunk is at Luau's 200-local limit.
player.AttributeChanged:Connect(function(attr: string)
	if attr ~= "WeaponOut" and attr ~= "PiggyArmed" then
		return
	end
	release()
	pulseQueued = false
	if weaponOut() then
		clearView()
		setHoldPose(false)
	elseif currentDef then
		buildView(currentDef.Id)
		setHoldPose(true)
		-- (A, 2026-12-03, record A-2026-12-03-four-adjustments) the tool coming back out (key 1, the slot, the D-pad) clacks
		-- like a casino chip; weapons already have their own equip sound
		if player:GetAttribute("InGame") == true and not inMenu() then
			Feedback.play("ToolSwitch")
		end
	end
end)
-- a player joined or left: the co-op share of every grab changed (ToolSystem publishes it), so does what we predict
ReplicatedStorage:GetAttributeChangedSignal("CoopYield"):Connect(function()
	if currentDef then
		currentStats = statsOf(player, currentDef.Id)
	end
end)
player:GetAttributeChangedSignal("InMenu"):Connect(function()
	toastGui.Enabled = not inMenu()
	if inMenu() then
		release()
	end
end)
-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) the rack viewer opening lets go of a held tool too (RackV2 only)
player:GetAttributeChangedSignal("InRackView"):Connect(function()
	if inMenu() then
		release()
	end
end)
toastGui.Enabled = not inMenu()
-- the hideout lobby (B, 2026-11-25): entering it puts the tool away on this client too (no use, no hold pose; the right arm
-- shows again through WH_ToolHideArm); the equipped tool stays equipped and comes back in the hand when a pad sends the
-- player in (InLobby -> false: the hold pose plays again, the viewmodel shows once InMenu turns false after the intro).
-- Also needed at join: Tool and InLobby reach this client in either order, and a pose started first is stopped here.
player:GetAttributeChangedSignal("InLobby"):Connect(function()
	release()
	pulseQueued = false
	setHoldPose(currentDef ~= nil and not weaponOut())
end)

-- (A, 2026-12-04, item 7) a MAX TOOL starts or ends without a tool change (the Gauntlet bought during it): slot 1 again
player:GetAttributeChangedSignal("LentTool"):Connect(function()
	if currentDef then -- (A, 2026-12-22) the lent tool's levels (statsOf)
		currentStats = statsOf(player, currentDef.Id)
	end
	refreshSlot()
end)
player:GetAttributeChangedSignal("OwnTool"):Connect(function()
	refreshSlot()
end)

-- tapping the tool slot puts the tool in hand (the weapon away)
task.spawn(function()
	playerGui:WaitForChild("HeistHud", 30)
	findSlot()
	local stage = slotStage
	if stage then
		stage.Active = true
		stage.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
				Device.fire("Slot1", true) -- the weapon goes away (WeaponController)
			end
		end)
	end
	onToolChanged()
	refreshRack()
end)
