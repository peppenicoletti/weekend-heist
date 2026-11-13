--!strict
-- MenuSettings (Agent B): the player's menu settings, applied on this client.
--   EffectsVolume 0..10  -> SoundService.SFX volume   = its base volume * (v / 10)^2
--   MusicVolume   0..10  -> SoundService.Music volume = its base volume * (v / 10)^2
--   ReduceEffects bool   -> LocalPlayer attribute ReduceEffects (VFX scripts cut particles when true)
--   SkipIntro     bool   -> LocalPlayer attribute SkipIntro (MainMenu skips the vault intro)
-- Per session for now: saving between sessions needs the user's decision on persistence (open in the brief).

local Players = game:GetService("Players")
local SoundService = game:GetService("SoundService")

export type Key = "EffectsVolume" | "MusicVolume" | "ReduceEffects" | "SkipIntro"

local MenuSettings = {}

MenuSettings.Values = {
	EffectsVolume = 10,
	MusicVolume = 10,
	ReduceEffects = false,
	SkipIntro = false,
} :: { [string]: any }

local changed = Instance.new("BindableEvent")
MenuSettings.Changed = changed.Event -- (key, value)

local baseVolume: { [string]: number } = {}
local function group(name: string): SoundGroup?
	local g = SoundService:FindFirstChild(name)
	if g and g:IsA("SoundGroup") then
		if baseVolume[name] == nil then
			baseVolume[name] = g.Volume
		end
		return g
	end
	return nil
end

local function apply(key: string, value: any)
	local player = Players.LocalPlayer
	if key == "EffectsVolume" or key == "MusicVolume" then
		local g = group(if key == "EffectsVolume" then "SFX" else "Music")
		if g then
			local v = math.clamp(value :: number, 0, 10) / 10
			g.Volume = baseVolume[g.Name] * v * v
		end
	elseif key == "ReduceEffects" or key == "SkipIntro" then
		player:SetAttribute(key, value == true)
	end
end

function MenuSettings.Get(key: Key): any
	return MenuSettings.Values[key]
end

function MenuSettings.Set(key: Key, value: any)
	if key == "EffectsVolume" or key == "MusicVolume" then
		value = math.clamp(math.floor((value :: number) + 0.5), 0, 10)
	else
		value = value == true
	end
	MenuSettings.Values[key] = value
	apply(key, value)
	changed:Fire(key, value)
end

function MenuSettings.ApplyAll()
	for k, v in MenuSettings.Values do
		apply(k, v)
	end
end

return MenuSettings
