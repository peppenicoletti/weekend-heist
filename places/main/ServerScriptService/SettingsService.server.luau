--!strict
-- SettingsService (B, 2026-11-27, save data v2; vault "Save Data Design" ## Settings, the user approved "sull'account, con la
-- grafica separata per telefono, PC e console"): the player's menu settings on the account. The client side is
-- ReplicatedStorage/Shared/Menu/MenuSettings; the saved values live in ServerScriptService/Systems/PlayerData (Settings).
-- Remotes.Settings (a RemoteEvent made here):
--   client -> server ("Get"): send me my saved settings. The answer ("Load", settings) goes once the save has loaded
--     (Cloud, Memory, ReadOnly, Lost, Released hold the stored values; never while Loading or Error, whose profile has only
--     defaults), and again when a later load replaces the profile (PlayerData.OnLoaded: Error -> Cloud, a resumed teleport).
--     settings = PlayerData.GetSettings: { MusicVolume, EffectsVolume, MasterVolume (0..10), ReduceEffects, SkipIntro,
--     Graphics = { Phone, PC, Console } (1..3) }; the client keeps its own device class's Graphics.
--   client -> server ("Set", partial): any of MusicVolume / EffectsVolume / MasterVolume (0..10), ReduceEffects /
--     SkipIntro (booleans), Graphics = { Phone? | PC? | Console?: 1..3 }. Checked here (shape, key count, types, finite,
--     ranges) and again by PlayerData.SetSettings. It only marks the profile dirty: the 60 s autosave or the travel / leave
--     save writes it, never one DataStore write per click. Sent while the save is still loading, the change waits here and
--     is applied when it has loaded.
--   Rate limit, checked first: a bucket of BUCKET messages per player refilled at one every REFILL s (the client batches
--     its changes into at most one "Set" every 2 s), and "Get" at most once every GET_GAP s. Extra messages are dropped
--     quietly (one warning per player, not one per message).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local PlayerData = require(script.Parent:WaitForChild("Systems"):WaitForChild("PlayerData"))

local BUCKET = 6 -- messages
local REFILL = 2 -- s per message
local GET_GAP = 10 -- s between two "Get" of one player
local MAX_KEYS = 8 -- a "Set" with more keys than this is dropped
local WARN_AT = 20 -- dropped messages before the one warning

local VOLUMES: { [string]: boolean } = { MasterVolume = true, MusicVolume = true, EffectsVolume = true }
local SWITCHES: { [string]: boolean } = { ReduceEffects = true, SkipIntro = true }
local CLASSES: { [string]: boolean } = {}
for _, c in PlayerData.DeviceClasses do
	CLASSES[c] = true
end
-- the modes whose profile holds the stored settings
local SENDABLE: { [string]: boolean } = { Cloud = true, Memory = true, ReadOnly = true, Lost = true, Released = true }

type Rate = { Tokens: number, At: number, GetAt: number, Dropped: number }
local rates: { [Player]: Rate } = {}
local asked: { [Player]: boolean } = {} -- the client asked for its settings ("Get")
local waiting: { [Player]: { [string]: any } } = {} -- a change sent while the save was loading

local function finite(v: any): boolean
	return type(v) == "number" and v == v and v > -math.huge and v < math.huge
end

-- the rate limit: true when this message may go on
local function allow(player: Player, kind: string): boolean
	local now = os.clock()
	local r = rates[player]
	if not r then
		r = { Tokens = BUCKET, At = now, GetAt = -math.huge, Dropped = 0 }
		rates[player] = r
	end
	local rate = r :: Rate
	rate.Tokens = math.min(BUCKET, rate.Tokens + (now - rate.At) / REFILL)
	rate.At = now
	if rate.Tokens < 1 or (kind == "Get" and now - rate.GetAt < GET_GAP) then
		rate.Dropped += 1
		if rate.Dropped == WARN_AT then
			warn("[SettingsService] " .. player.Name .. " sends too many settings messages: the extra ones are dropped")
		end
		return false
	end
	rate.Tokens -= 1
	if kind == "Get" then
		rate.GetAt = now
	end
	return true
end

-- a clean copy of a "Set" payload: only the known keys, the right types, finite numbers in range; nil when nothing is left
local function cleanPartial(raw: unknown): { [string]: any }?
	if type(raw) ~= "table" then
		return nil
	end
	local out: { [string]: any } = {}
	local n, any = 0, false
	for k, v in raw :: { [any]: any } do
		n += 1
		if n > MAX_KEYS or type(k) ~= "string" then
			return nil
		end
		if VOLUMES[k] and finite(v) then
			out[k] = math.clamp(math.floor(v + 0.5), 0, 10)
			any = true
		elseif SWITCHES[k] and type(v) == "boolean" then
			out[k] = v
			any = true
		elseif k == "Graphics" and type(v) == "table" then
			local g: { [string]: number } = {}
			local m = 0
			for c, t in v :: { [any]: any } do
				m += 1
				if m > 3 then
					return nil
				end
				if type(c) == "string" and CLASSES[c] and finite(t) then
					g[c] = math.clamp(math.floor(t + 0.5), 1, 3)
				end
			end
			if next(g) ~= nil then
				out.Graphics = g
				any = true
			end
		end
	end
	return if any then out else nil
end

-- b over a (Graphics merged per device class)
local function merge(a: { [string]: any }?, b: { [string]: any }): { [string]: any }
	local out: { [string]: any } = if a then table.clone(a) else {}
	for k, v in b do
		if k == "Graphics" then
			local g: { [string]: number } = if type(out.Graphics) == "table" then table.clone(out.Graphics) else {}
			for c, t in v :: { [string]: number } do
				g[c] = t
			end
			out.Graphics = g
		else
			out[k] = v
		end
	end
	return out
end

local remote = Instance.new("RemoteEvent")
remote.Name = "Settings"

-- the saved settings to a client that asked, when its profile holds them
local function send(player: Player)
	if player.Parent and asked[player] and SENDABLE[PlayerData.Mode(player)] then
		remote:FireClient(player, "Load", PlayerData.GetSettings(player))
	end
end

-- a change that waited for the load
local function applyWaiting(player: Player)
	local c = waiting[player]
	if c and PlayerData.Mode(player) ~= "Loading" then
		waiting[player] = nil
		PlayerData.SetSettings(player, c)
	end
end

remote.OnServerEvent:Connect(function(player: Player, kind: unknown, payload: unknown)
	if kind ~= "Get" and kind ~= "Set" then
		return
	end
	if not allow(player, kind :: string) then
		return
	end
	if kind == "Get" then
		asked[player] = true
		send(player) -- now if loaded; otherwise PlayerData.OnLoaded sends it
		return
	end
	local c = cleanPartial(payload)
	if not c then
		return
	end
	if PlayerData.Mode(player) == "Loading" then
		waiting[player] = merge(waiting[player], c)
	else
		PlayerData.SetSettings(player, c) -- refused (false) only when the save is not ours (Lost / ReadOnly)
	end
end)

-- every finished load (and a later one that replaces the profile): a waiting change first, then the settings
PlayerData.OnLoaded(function(player: Player)
	applyWaiting(player)
	send(player)
end)

-- (B, 2026-11-27, review fix) a resume after a failed teleport that keeps this server's copy fires no OnLoaded: a
-- change that waited is applied when the mode leaves Loading
local function watchMode(player: Player)
	player:GetAttributeChangedSignal("TalState"):Connect(function()
		if player.Parent and waiting[player] and PlayerData.Mode(player) ~= "Loading" then
			applyWaiting(player)
			send(player)
		end
	end)
end
Players.PlayerAdded:Connect(watchMode)
for _, p in Players:GetPlayers() do
	watchMode(p)
end

Players.PlayerRemoving:Connect(function(player: Player)
	rates[player] = nil
	asked[player] = nil
	waiting[player] = nil
end)

remote.Parent = ReplicatedStorage:WaitForChild("Remotes", math.huge)
