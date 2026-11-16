--!strict
-- EventMusic (Agent B, 2026-11-16, record B-2026-11-16-world-events): one music track per world event (user 2026-11-16:
-- "per ogni evento aggiungi una musica coerente all'evento"; tracks in EventConfig.Music, Roblox-licensed APM Music).
--   * Driven by the event state, so a player who joins mid-event hears it too: during the 10 s warning the lounge
--     playlist (A's GameplayMusic) dips to Music.DuckWarn; when the event starts its track fades in (looped) and the
--     lounge goes silent; when it ends the track fades out and the lounge comes back. In the menu or at game over the
--     event music stops and the duck is released.
--   * The duck is the LocalPlayer attribute MusicDuck (0..1), which GameplayMusic eases into its own volume.
--   * Plays in SoundService.Music, so the menu's music slider controls it.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local EventConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Events"):WaitForChild("EventConfig"))
local M = EventConfig.Music

local player = Players.LocalPlayer

local EventMusic = {}

function EventMusic.start(state: Instance, inMenu: () -> boolean)
	local group = SoundService:FindFirstChild("Music")
	local sound = Instance.new("Sound")
	sound.Name = "WH_EventMusic"
	sound.Looped = true
	sound.Volume = 0
	if group and group:IsA("SoundGroup") then
		sound.SoundGroup = group
	end
	sound.Parent = SoundService
	local fader = Instance.new("NumberValue")
	fader.Value = 0
	local gain = 1
	fader.Changed:Connect(function()
		sound.Volume = M.Volume * gain * fader.Value
	end)
	local current: string? = nil
	local fadeTween: Tween? = nil
	local function fadeTo(to: number, time: number, done: (() -> ())?)
		if fadeTween then
			fadeTween:Cancel()
		end
		local tw = TweenService:Create(fader, TweenInfo.new(time, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), { Value = to })
		fadeTween = tw
		tw.Completed:Once(function(st)
			if st == Enum.PlaybackState.Completed and done then
				done()
			end
		end)
		tw:Play()
	end
	local function setDuck(v: number)
		if player:GetAttribute("MusicDuck") ~= v then
			player:SetAttribute("MusicDuck", v)
		end
	end
	-- preload every track (only a few)
	task.spawn(function()
		local list = {}
		for _, t in M.Tracks do
			local s = Instance.new("Sound")
			s.SoundId = "rbxassetid://" .. t.Id
			table.insert(list, s)
		end
		pcall(function()
			game:GetService("ContentProvider"):PreloadAsync(list)
		end)
	end)

	local function sync()
		local phase = state:GetAttribute("Phase")
		local id = state:GetAttribute("Event")
		local off = inMenu() or state:GetAttribute("GameOver") == true
		local want: string? = nil
		if not off and phase == "Active" and typeof(id) == "string" and M.Tracks[id] then
			want = id
		end
		if want ~= current then
			if want then
				local t = M.Tracks[want]
				current = want
				gain = t.Gain or 1
				sound:Stop()
				sound.SoundId = "rbxassetid://" .. t.Id
				sound.TimePosition = t.Start or 0
				fader.Value = 0
				sound:Play()
				fadeTo(1, M.FadeIn)
			else
				current = nil
				fadeTo(0, if off then 0.6 else M.FadeOut, function()
					if current == nil then
						sound:Stop()
					end
				end)
			end
		end
		-- the lounge: silent under an event's track, lower during a warning, back otherwise
		if off then
			setDuck(1)
		elseif want then
			setDuck(0)
		elseif phase == "Warning" then
			setDuck(M.DuckWarn)
		else
			setDuck(1)
		end
	end
	for _, a in { "Phase", "Event", "GameOver" } do
		state:GetAttributeChangedSignal(a):Connect(sync)
	end
	player:GetAttributeChangedSignal("InMenu"):Connect(sync)
	sync()
end

return EventMusic
