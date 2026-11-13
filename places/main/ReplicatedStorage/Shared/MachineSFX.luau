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
	-- burn machine: queue emptied (jackpot pings/music), cut to the 2.6 s clip
	BurnJackpot = { id = "rbxassetid://9119221465", source = PSE .. "Slot Machine 8 (SFX)", offset = 0.2, volume = 0.5, stopAfter = 2.7 },
} :: { [string]: Def }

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
	Play: (event: string) -> (),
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

	local function start(name: string, stopAfter: number?)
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

	local self = {} :: Controller
	function self.Play(event: string)
		local steps = timeline[event]
		if not steps or not alive then
			return
		end
		local cam = workspace.CurrentCamera
		if cam and (cam.CFrame.Position - anchor.Position).Magnitude > CULL then
			return
		end
		generation += 1 -- a new event replaces the pending steps of the previous one
		local gen = generation
		for _, step in steps do
			if step.t <= 0 then
				start(step.def, step.stopAfter)
			else
				task.delay(step.t, function()
					if alive and gen == generation then
						start(step.def, step.stopAfter)
					end
				end)
			end
		end
	end
	function self.Destroy()
		alive = false
		for _, s in sounds do
			s:Destroy()
		end
		table.clear(sounds)
	end
	return self
end

return MachineSFX
