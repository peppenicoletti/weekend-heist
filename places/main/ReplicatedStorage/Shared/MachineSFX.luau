--!strict
-- MachineSFX (Agent B): 3D slot-machine sounds for the burn and upgrade machines, played on each client from the
-- same clip events that drive their animations and VFX.
-- Sources: Roblox Creator Store, Roblox-licensed audio, "Courtesy of Pro Sound Effects" (Slot Machine series and
-- Metal Box Set Down), free for use inside Roblox experiences; nothing uploaded. Checked 2026-11-12.
-- Offsets come from measured loudness envelopes (PlaybackLoudness every 0.1 s in a playtest), so each sound's main
-- hit lands on the clip frame it belongs to. The AI could not listen: swap an id or a volume here if one sounds wrong.
-- Coins are NOT here on purpose: Agent A's MachineSounds plays the coin loop while burning and the HUD plays the
-- purchase / payout "ching".

local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local Feedback = require(script.Parent:WaitForChild("Feedback")) -- random pitch 0.92-1.08 (Agent A, 2026-11-21)

export type Def = {
	id: string,
	source: string,
	offset: number, -- TimePosition to start from (skips the file's silent lead-in)
	volume: number,
	stopAfter: number?, -- seconds of playback before a short fade-out (nil = play to the end)
}

local PSE = "Creator Store, Roblox-licensed (Courtesy of Pro Sound Effects), "

local MachineSFX = {}

MachineSFX.Defs = {
	-- upgrade machine: lever clunk at +0.20 s, then servo/reel whirr ~2 s
	UpgradeLever = { id = "rbxassetid://9119218533", source = PSE .. "Slot Machine 17 (SFX)", offset = 0.4, volume = 0.6, stopAfter = 2.0 },
	-- upgrade machine: landing clunk (first hit only)
	UpgradeLand = { id = "rbxassetid://9116527992", source = PSE .. "Metal Box Set Down Metal Drawer 5 (SFX)", offset = 0.05, volume = 0.35, stopAfter = 0.22 },
	-- upgrade machine: celebration, ascending pings ~1.2 s
	UpgradeWin = { id = "rbxassetid://9119220836", source = PSE .. "Slot Machine 3 (SFX)", offset = 0.25, volume = 0.6 },
	-- burn machine: deposit = lever + coins going in + servo, main hits ~0.6-0.9 s after start
	BurnStart = { id = "rbxassetid://9119218550", source = PSE .. "Slot Machine 15 (SFX)", offset = 0.3, volume = 0.5, stopAfter = 2.3 },
	-- burn machine: one batch finished (short ping)
	BurnComplete = { id = "rbxassetid://9119220620", source = PSE .. "Slot Machine 19 (SFX)", offset = 0.1, volume = 0.55 },
	-- burn machine: queue emptied, a big burn. (A, 2026-12-07, record A-2026-12-07-gambling-review: was Slot Machine 8,
	-- a casino jackpot jingle) a fire whoosh instead
	BurnJackpot = { id = "rbxassetid://9114428742", source = PSE .. "Fireball Burning Whoosh By 1 (SFX)", offset = 0, volume = 0.5, stopAfter = 2.2 },
	-- (A, 2026-11-29 sound pass) upgrade milestone layer (levels 5, 10, 15): Slot Machine 11, ding at 0.65 s
	UpgradeMilestone = { id = "rbxassetid://9119222499", source = PSE .. "Slot Machine 11 (SFX)", offset = 0.62, volume = 1.0 },
	-- (A, 2026-11-29 sound pass) the extra layer, only for the biggest burns. (A, 2026-12-07, gambling review: was Slot
	-- Machine 2, casino ascending scales) coins pouring instead
	BurnJackpotSting = { id = "rbxassetid://9113849583", source = PSE .. "Coin Throws 2 (SFX)", offset = 0, volume = 0.6, stopAfter = 2.0 },
} :: { [string]: Def }

-- (A, 2026-11-29 sound pass) end-of-burn finish by size (items in the machine at most, or the Completes of the burn):
-- small < BIG_FROM items, big < JACKPOT_FROM, jackpot from there (about a full vault of bundles)
local BIG_FROM, JACKPOT_FROM = 4, 12
MachineSFX.Tiers = {
	Small = { { t = 0, def = "BurnComplete", speed = 1.12 } },
	Big = { { t = 0, def = "BurnJackpot", stopAfter = 1.4 } },
	Jackpot = { { t = 0, def = "BurnJackpot" }, { t = 0.12, def = "BurnJackpotSting" } },
} :: { [string]: { any } }

-- clip -> { { t = seconds after the clip starts, def = name } }
MachineSFX.Timelines = {
	Upgrade = {
		LeverPull = { { t = 0, def = "UpgradeLever", stopAfter = 1.1 } },
		Upgrade = { { t = 0, def = "UpgradeLever" }, { t = 0.85, def = "UpgradeLand" }, { t = 1.8, def = "UpgradeWin" } },
	},
	Burn = {
		Start = { { t = 0, def = "BurnStart" } },
		Complete = { { t = 0, def = "BurnComplete" } },
		Jackpot = { { t = 0, def = "BurnJackpot" } },
	},
}

local ROLLOFF_MIN, ROLLOFF_MAX = 10, 90
local CULL = 100 -- studs from the camera: nothing starts beyond (it would be inaudible)
local FADE = 0.2

export type Controller = {
	Play: (event: string, level: number?) -> (), -- (A, 2026-11-29 sound pass) level: upgrade count, for the Upgrade win ladder
	Destroy: () -> (),
}

-- anchor: the part the sounds sit on (machine PrimaryPart); timeline: MachineSFX.Timelines.Upgrade / .Burn
function MachineSFX.new(anchor: BasePart, timeline: { [string]: { any } }): Controller
	local group = SoundService:FindFirstChild("SFX")
	local sounds: { [string]: Sound } = {}
	local fades: { [string]: Tween } = {}
	local tokens: { [string]: number } = {} -- per sound: only the latest start may fade it out
	local alive = true
	local generation = 0

	local function soundFor(name: string): Sound?
		local def = MachineSFX.Defs[name]
		if not def then
			return nil
		end
		local s = sounds[name]
		if not s then
			local ns = Instance.new("Sound")
			ns.Name = "SFX_" .. name
			ns.SoundId = def.id
			ns.RollOffMode = Enum.RollOffMode.InverseTapered
			ns.RollOffMinDistance = ROLLOFF_MIN
			ns.RollOffMaxDistance = ROLLOFF_MAX
			if group and group:IsA("SoundGroup") then
				ns.SoundGroup = group
			end
			ns.Parent = anchor
			sounds[name] = ns
			s = ns
		end
		return s
	end

	local function start(name: string, stopAfter: number?, speed: number?)
		local def = MachineSFX.Defs[name]
		local s = soundFor(name)
		if not (def and s) then
			return
		end
		local f = fades[name]
		if f then
			f:Cancel()
		end
		s.Volume = def.volume
		s.PlaybackSpeed = Feedback.pitch() * (speed or 1) -- (Agent A, 2026-11-21: a fresh pitch 0.92-1.08 on every play)
		s.TimePosition = def.offset
		s:Play()
		local token = (tokens[name] or 0) + 1
		tokens[name] = token
		local limit = stopAfter or def.stopAfter
		if limit then
			task.delay(limit, function()
				if not alive or tokens[name] ~= token or not s.IsPlaying then
					return
				end
				local tw = TweenService:Create(s, TweenInfo.new(FADE), { Volume = 0 })
				fades[name] = tw
				tw.Completed:Once(function(state)
					if state == Enum.PlaybackState.Completed then
						s:Stop()
					end
				end)
				tw:Play()
			end)
		end
	end

	-- (A, 2026-11-29 sound pass) burn tiers: Complete climbs a semitone per consecutive batch (cap +5, reset after the burn
	-- or 4 s idle); the finish is tiered by size. Size = the most items the machine held in this burn (Model attribute
	-- ItemsLeft, MachineSystem) or, if larger, the Completes counted. A diamond is not known client-side.
	local isBurn = timeline == MachineSFX.Timelines.Burn
	local model = anchor:FindFirstAncestorOfClass("Model")
	local completes, lastComplete, peakItems = 0, -math.huge, 0
	local itemsConn: RBXScriptConnection? = nil
	if isBurn and model then
		itemsConn = model:GetAttributeChangedSignal("ItemsLeft"):Connect(function()
			local n = model:GetAttribute("ItemsLeft")
			if typeof(n) == "number" and n > peakItems then
				peakItems = n
			end
		end)
	end
	local function resetBurn()
		completes, lastComplete, peakItems = 0, -math.huge, 0
	end

	local self = {} :: Controller
	function self.Play(event: string, level: number?)
		local steps = timeline[event]
		if not steps or not alive then
			return
		end
		local cam = workspace.CurrentCamera
		local dist = if cam then (cam.CFrame.Position - anchor.Position).Magnitude else 0
		if dist > CULL then
			if isBurn and event == "Jackpot" then
				resetBurn()
			end
			return
		end
		if event == "Upgrade" and level and not isBurn then
			-- (A, 2026-11-29 sound pass) the win climbs with the level (cap 12); milestones add a ding layer
			local ladder = {}
			for _, step in steps do
				local copy = table.clone(step)
				if copy.def == "UpgradeWin" then
					copy.speed = 0.9 + 0.025 * math.min(level, 12)
				end
				table.insert(ladder, copy)
			end
			if level == 5 or level == 10 or level == 15 then
				table.insert(ladder, { t = 1.8, def = "UpgradeMilestone" })
			end
			steps = ladder
		end
		if isBurn then
			local now = os.clock()
			if event == "Start" then
				resetBurn()
				local n = model and model:GetAttribute("ItemsLeft")
				peakItems = if typeof(n) == "number" then n else 0
			elseif event == "Complete" then
				if now - lastComplete > 4 then
					completes = 0
				end
				lastComplete = now
				steps = { { t = 0, def = "BurnComplete", speed = 2 ^ (math.min(completes, 5) / 12) } }
				completes += 1
			elseif event == "Jackpot" then
				local size = math.max(peakItems, completes + 1)
				local tier = if size >= JACKPOT_FROM then "Jackpot" elseif size >= BIG_FROM then "Big" else "Small"
				steps = MachineSFX.Tiers[tier]
				if dist < 45 then -- the 2D extras only when you are at the machine
					if tier == "Small" then
						Feedback.play("Ching")
					elseif tier == "Jackpot" then
						Feedback.play("Cascade")
						Feedback.duck(0.5, 2.5)
					end
				end
				resetBurn()
			end
		end
		generation += 1 -- a new event replaces the pending steps of the previous one
		local gen = generation
		for _, step in steps do
			if step.t <= 0 then
				start(step.def, step.stopAfter, step.speed)
			else
				task.delay(step.t, function()
					if alive and gen == generation then
						start(step.def, step.stopAfter, step.speed)
					end
				end)
			end
		end
	end
	function self.Destroy()
		alive = false
		if itemsConn then
			itemsConn:Disconnect()
		end
		for _, s in sounds do
			s:Destroy()
		end
		table.clear(sounds)
	end
	return self
end

return MachineSFX
