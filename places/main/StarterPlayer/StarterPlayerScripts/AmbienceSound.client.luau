--!strict
-- AmbienceSound (A, 2026-11-29 sound pass): a quiet looped casino bed for the LOBBY only (light distant crowd and slots).
-- Source: Pro Sound Effects "Las Vegas Casino 1 (SFX)", asset 9112817712 (50.8 s), Roblox-licensed (Creator Store audio
-- courtesy of Pro Sound Effects). Plays in SoundService.SFX.Ambience, so the EFFECTS slider scales it.
-- It is silent in a heist, in the intro story cutscene and in the ending: it plays only while the server says the player
-- is in the lobby (player attribute InLobby, LobbyService; false from the pad departure until the return) and no cutscene
-- runs (attribute InCutscene, EndingCutscene; and a scene in ReplicatedStorage.IntroScenes whose Crew lists this player).
-- Fades in over 3 s (from a random point of the file), out over 1.5 s.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer

local SOUND_ID = "rbxassetid://9112817712"
local VOLUME = 0.12
local FADE_IN = 3
local FADE_OUT = 1.5

local group = SoundService:WaitForChild("SFX"):WaitForChild("Ambience", 10) :: SoundGroup?

local sound = Instance.new("Sound")
sound.Name = "WH_LobbyAmbience"
sound.SoundId = SOUND_ID
sound.Volume = 0
sound.Looped = true
if group then
	sound.SoundGroup = group
end
sound.Parent = SoundService

local started = false
local wanted = false
local tween: Tween? = nil

local function introActive(): boolean
	local scenes = ReplicatedStorage:FindFirstChild("IntroScenes")
	if not scenes then
		return false
	end
	local me = tostring(player.UserId)
	for _, f in scenes:GetChildren() do
		local crew = f:GetAttribute("Crew")
		if typeof(crew) == "string" and table.find(string.split(crew, ","), me) then
			return true
		end
	end
	return false
end

local function shouldPlay(): boolean
	return player:GetAttribute("InLobby") == true
		and player:GetAttribute("InCutscene") ~= true
		and not introActive()
end

local function fadeTo(volume: number, time: number, done: (() -> ())?)
	if tween then
		tween:Cancel()
	end
	local t = TweenService:Create(sound, TweenInfo.new(time, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), { Volume = volume })
	tween = t
	t.Completed:Once(function(state)
		if state == Enum.PlaybackState.Completed and done then
			done()
		end
	end)
	t:Play()
end

local function refresh()
	local want = shouldPlay()
	if want == wanted then
		return
	end
	wanted = want
	if want then
		if not started then
			started = true
			if not sound.IsLoaded then
				local t0 = os.clock()
				while not sound.IsLoaded and os.clock() - t0 < 10 do
					task.wait(0.2)
				end
			end
			if sound.TimeLength > 0 then
				sound.TimePosition = math.random() * sound.TimeLength -- a random start, so a rejoin never opens the same way
			end
			sound:Play()
		else
			sound:Resume()
		end
		fadeTo(VOLUME, FADE_IN)
	else
		fadeTo(0, FADE_OUT, function()
			if not wanted then
				sound:Pause()
			end
		end)
	end
end

player:GetAttributeChangedSignal("InLobby"):Connect(refresh)
player:GetAttributeChangedSignal("InCutscene"):Connect(refresh)
task.spawn(function()
	while true do
		refresh() -- (the intro scene folder has no signal of its own that matters here: a cheap poll)
		task.wait(0.25)
	end
end)
