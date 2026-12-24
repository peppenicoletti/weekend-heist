--!strict
-- MenuSettings (Agent B): the player's menu settings, applied on this client.
--   EffectsVolume 0..10  -> SoundService.SFX volume   = its base volume * (v / 10)^2
--   MusicVolume   0..10  -> SoundService.Music volume = its base volume * (v / 10)^2
--   ReduceEffects bool   -> LocalPlayer attribute ReduceEffects (VFX scripts cut particles when true)
--   SkipIntro     bool   -> LocalPlayer attribute SkipIntro (MainMenu skips the vault intro)
--   Graphics      1..3   -> 3 HIGH (default: the game as built), 2 MEDIUM, 1 LOW; StarterPlayerScripts/GraphicsQuality
--                           applies it on this client (Agent A, 2026-11-22, perf audit #9, user: "Alta per tutti")
-- Saved on the account since 2026-11-27 (B, save data v2; vault "Save Data Design" ## Settings; the user approved "sull'account,
-- con la grafica separata per telefono, PC e console"):
--   * At the first require on this client (MainMenu, at the join) it asks ServerScriptService/SettingsService for the saved
--     settings (Remotes.Settings "Get"). The answer ("Load", settings) is applied like Set (Changed fires) without being
--     sent back. It can come again (a late load after an error): the player's own changes made here stay.
--   * Set sends the change to the server: batched, at most one "Set" every SEND_GAP s, only the keys the player changed
--     (never the defaults). A change made before the saved settings arrive is sent too (the server holds it until the save
--     has loaded) and stays over them when they come.
--   * Graphics is saved per device class ("Phone" phones and tablets | "PC" | "Console": MenuSettings.DeviceClass(), from
--     Shared/Device); this client reads and writes only its own class. Values.Graphics stays this device's tier.
--   * The values also go into the client's teleport settings (TeleportService "WH_Settings"), so after a server hop they
--     apply at once, before the server answers; a change the server may not have yet rides along and is sent again.
--   * MenuSettings.WaitForSaved(timeout) yields until they are in (true) or the timeout (false), for a script that
--     decides on one at the join (the vault intro's SkipIntro).
-- A new account starts from the same defaults as before: volumes 10, reduce effects off, skip intro off, graphics HIGH.

local GuiService = game:GetService("GuiService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TeleportService = game:GetService("TeleportService")

export type Key = "EffectsVolume" | "MusicVolume" | "ReduceEffects" | "SkipIntro" | "Graphics"

local MenuSettings = {}

MenuSettings.Values = {
	EffectsVolume = 10,
	MusicVolume = 10,
	ReduceEffects = false,
	SkipIntro = false,
	Graphics = 3,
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

-- the value Set keeps for key: volumes 0..10 and Graphics 1..3 as whole numbers, the switches as booleans
local function clean(key: string, value: any): any
	if key == "EffectsVolume" or key == "MusicVolume" then
		return math.clamp(math.floor((value :: number) + 0.5), 0, 10)
	elseif key == "Graphics" then
		return math.clamp(math.floor((tonumber(value) or 3) + 0.5), 1, 3)
	end
	return value == true
end

-- ===== saved on the account (B, 2026-11-27, save data v2) =====
local SEND_GAP = 2 -- s: at most one "Set" this often (ServerScriptService/SettingsService allows about that)
local HOP_KEY = "WH_Settings" -- the teleport setting that carries this client's copy across server hops
local KEYS: { string } = { "EffectsVolume", "MusicVolume", "ReduceEffects", "SkipIntro", "Graphics" }

local saved = false -- the account's settings arrived from this server ("Load")
local fromHop = false -- this client's copy from the last server was read (before the server answers)
local unsent: { [string]: boolean } = {} -- changed here, not sent to this server yet
local mine: { [string]: boolean } = {} -- changed on this client and not yet seen back in a "Load" (survives a hop)
local remote: RemoteEvent? = nil
local sendQueued = false
local lastSend = -math.huge
local deviceClass: string? = nil

-- a value of the right type for key (a finite number for the volumes and Graphics, a boolean for the switches)
local function valid(key: string, v: any): boolean
	if key == "ReduceEffects" or key == "SkipIntro" then
		return type(v) == "boolean"
	end
	return type(v) == "number" and v == v and v > -math.huge and v < math.huge
end

-- the device class whose GRAPHICS this client uses: "Console" (a TV / console), "Phone" (a phone or a tablet) or "PC",
-- from Shared/Device (the screen family the game already uses); decided once per session
function MenuSettings.DeviceClass(): string
	if deviceClass then
		return deviceClass
	end
	local cls = "PC"
	local okTen, ten = pcall(function()
		return GuiService:IsTenFootInterface()
	end)
	local okKind, kind = pcall(function()
		return (require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Device")) :: any).kind()
	end)
	if (okTen and ten == true) or (okKind and kind == "tv") then
		cls = "Console"
	elseif okKind and (kind == "phone" or kind == "tablet") then
		cls = "Phone"
	end
	deviceClass = cls
	return cls
end

-- this client's copy for the next server: the values, and the keys the account may not have yet
local function keepForHop()
	pcall(function()
		local list: { string } = {}
		for k in mine do
			table.insert(list, k)
		end
		TeleportService:SetTeleportSetting(HOP_KEY, HttpService:JSONEncode({ Values = MenuSettings.Values, Mine = list }))
	end)
end

local function readHop()
	local ok, raw = pcall(function()
		return TeleportService:GetTeleportSetting(HOP_KEY)
	end)
	if not ok or type(raw) ~= "string" then
		return
	end
	local okJson, data = pcall(function()
		return HttpService:JSONDecode(raw)
	end)
	if not okJson or type(data) ~= "table" or type(data.Values) ~= "table" then
		return
	end
	for _, k in KEYS do
		if valid(k, data.Values[k]) then
			MenuSettings.Values[k] = clean(k, data.Values[k])
		end
	end
	if type(data.Mine) == "table" then
		for _, k in data.Mine do
			if type(k) == "string" and table.find(KEYS, k) then
				mine[k] = true
			end
		end
	end
	fromHop = true
end

-- a value from the server: applied as Set does, without sending it back
local function setValue(key: string, value: any)
	if MenuSettings.Values[key] ~= value then
		MenuSettings.Values[key] = value
		apply(key, value)
		changed:Fire(key, value)
	end
end

local function flush()
	sendQueued = false
	local r = remote
	if not r or next(unsent) == nil then
		return
	end
	local partial: { [string]: any } = {}
	for k in unsent do
		if k == "Graphics" then
			partial.Graphics = { [MenuSettings.DeviceClass()] = MenuSettings.Values.Graphics }
		else
			partial[k] = MenuSettings.Values[k]
		end
	end
	table.clear(unsent)
	lastSend = os.clock()
	r:FireServer("Set", partial)
end

local function queueSend()
	if sendQueued or not remote or next(unsent) == nil then
		return
	end
	sendQueued = true
	task.delay(math.max(SEND_GAP - (os.clock() - lastSend), 0.5), flush)
end

-- the account's settings ("Load"): applied, except a key this client changed that the account does not have yet (that
-- one stays and is sent)
local function onLoad(data: any)
	if type(data) ~= "table" then
		return
	end
	local cls = MenuSettings.DeviceClass()
	for _, k in KEYS do
		local v = if k == "Graphics" then (if type(data.Graphics) == "table" then data.Graphics[cls] else nil) else data[k]
		if valid(k, v) then
			local c = clean(k, v)
			if not mine[k] then
				setValue(k, c)
			elseif c == MenuSettings.Values[k] then
				mine[k] = nil -- the account has it
			else
				unsent[k] = true -- not saved yet (or lost in a hop): this client's value stays and is sent
			end
		end
	end
	saved = true
	keepForHop()
	queueSend()
end

function MenuSettings.Get(key: Key): any
	return MenuSettings.Values[key]
end

function MenuSettings.Set(key: Key, value: any)
	value = clean(key, value)
	MenuSettings.Values[key] = value
	apply(key, value)
	changed:Fire(key, value)
	-- (B, 2026-11-27, save data v2) sent to the account (batched) and kept for the next server
	mine[key] = true
	unsent[key] = true
	keepForHop()
	queueSend()
end

function MenuSettings.ApplyAll()
	for k, v in MenuSettings.Values do
		apply(k, v)
	end
end

-- (B, 2026-11-27, save data v2) yields until the account's settings (or this client's copy from the last server) are in:
-- true, or false after timeout s (default 5)
function MenuSettings.WaitForSaved(timeout: number?): boolean
	local stop = os.clock() + (timeout or 5)
	while not (saved or fromHop) and os.clock() < stop do
		task.wait(0.05)
	end
	return saved or fromHop
end

-- (B, 2026-11-27, save data v2) the first require on this client: the copy from the last server at once, then the
-- account's settings from the server
if Players.LocalPlayer and RunService:IsClient() then
	readHop()
	task.spawn(function()
		local r = ReplicatedStorage:WaitForChild("Remotes", math.huge):WaitForChild("Settings", math.huge)
		if not r:IsA("RemoteEvent") then
			return
		end
		local ev = r :: RemoteEvent
		remote = ev
		ev.OnClientEvent:Connect(function(kind: unknown, data: unknown)
			if kind == "Load" then
				onLoad(data)
			end
		end)
		ev:FireServer("Get")
		queueSend() -- a change made before the remote was there
	end)
end

return MenuSettings
