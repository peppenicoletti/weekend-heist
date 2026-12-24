--!strict
-- RejoinCache (Agent A, 2026-11-16, economy v5; user: "a player who comes back within 5 minutes keeps their state").
-- Each system puts its part of a leaving player's state under its own key (LoopState: tokens, bags, upgrades, tool;
-- ToolSystem: tools owned; WeaponSystem: weapons owned). When the player joins this server again within
-- Economy.RejoinSeconds, each system takes its part back. Nothing is saved anywhere else: one server, one match.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Economy = require(ReplicatedStorage.Shared.Economy)
-- (A, 2026-11-30, record A-2026-11-30-quit-points-data-safety, heist save slots) with the save slots on, the window is the
-- whole match (SaveSlotConfig.RejoinWindow); off: Economy.RejoinSeconds as before
local SaveSlotConfig = require(ReplicatedStorage.Shared.SaveSlotConfig)
local _ = Economy

local RejoinCache = {}

type Entry = { At: number, Parts: { [string]: any } }
local store: { [number]: Entry } = {}

local function fresh(entry: Entry?): boolean
	return entry ~= nil and os.clock() - entry.At <= SaveSlotConfig.RejoinWindow()
end

function RejoinCache.Put(userId: number, key: string, value: any)
	local entry = store[userId]
	if not entry or not fresh(entry) then
		entry = { At = os.clock(), Parts = {} }
		store[userId] = entry
	end
	entry.At = os.clock()
	entry.Parts[key] = value
end

-- the part kept under `key` if the player left less than RejoinSeconds ago (taken once)
function RejoinCache.Take(userId: number, key: string): any?
	local entry = store[userId]
	if not entry then
		return nil
	end
	if not fresh(entry) then
		store[userId] = nil
		return nil
	end
	local value = entry.Parts[key]
	entry.Parts[key] = nil
	if next(entry.Parts) == nil then
		store[userId] = nil
	end
	return value
end

-- (A-match, 2026-11-25, record A-2026-11-25-match-flow; user: "la partita anche se è vinta quando il player rientra per
-- rigiocare si deve resettare la partita") a finished heist (won or lost) is never handed back: MatchService drops it all
function RejoinCache.Clear()
	table.clear(store)
end

return RejoinCache
