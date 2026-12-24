-- SaveSlotConfig (Agent A, 2026-11-30, record A-2026-11-30-quit-points-data-safety; user: a heist goes on after a quit, "3 slot in
-- totale", chosen in the pad's window beside CREW). Read by Systems/HeistSave, LobbyService and the lobby's window.
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SaveSlotConfig = {}

-- (B, 2026-12-20, record B-2026-12-20-rejoin-match-popup; user: the REJOIN card for solo heists too, saves "Solo per il
-- popup"; edited without waiting for A on the user's word: "non aspettare l'agente a ... tu vai avanti") POPUP MODE: the
-- save ENGINE (collect / continue, Systems/HeistSave) runs without the slot UI, as ONE automatic save that only the REJOIN
-- card uses (ReleaseFlags.RejoinPopup). Read once here: PlayerData's collector must not yield.
local POPUP = (require(script.Parent:WaitForChild("ReleaseFlags")) :: any).RejoinPopup == true

-- The live switch. FALSE until the whole feature is tested (the window, the restore, the trip between the places): with it
-- off nothing is saved, nothing is shown and every heist starts as before.
SaveSlotConfig.Enabled = false
SaveSlotConfig.Slots = 3
-- (user 2026-11-30: a crew member who drops out while the others play goes back into the live match while it runs) with the
-- feature on, a dropped player's state waits on the match server (RejoinCache) and their rejoin record lives (MatchFlow)
-- this long instead of Economy.RejoinSeconds (5 min). The lobby still sends them back only to a match that is alive (its
-- server beat recently) and that they belong to; a finished heist empties the cache as before.
SaveSlotConfig.RejoinSeconds = 6 * 3600

-- Studio tests: the ReplicatedStorage attribute DevSaveSlots = true (set in Edit before Play) turns it on in Studio only
function SaveSlotConfig.IsOn(): boolean
	if SaveSlotConfig.Enabled then
		return true
	end
	return RunService:IsStudio() and ReplicatedStorage:GetAttribute("DevSaveSlots") == true
end

-- (B, 2026-12-20, popup mode) IsOn() keeps meaning the whole slot feature, its UI included (the pad's SLOT 1-2-3, CONTINUE,
-- DELETE SAVE, AUTO CONTINUE, the settings' PAUSE / ABANDON). EngineOn(): heists are saved and can go on (the slot feature,
-- or popup mode). PopupOnly(): the engine without the slot UI. SlotCount(): the slots in use (popup mode: one).
function SaveSlotConfig.EngineOn(): boolean
	return SaveSlotConfig.IsOn() or POPUP
end
function SaveSlotConfig.PopupOnly(): boolean
	return POPUP and not SaveSlotConfig.IsOn()
end
function SaveSlotConfig.SlotCount(): number
	return if SaveSlotConfig.PopupOnly() then 1 else SaveSlotConfig.Slots
end

-- how long a player who dropped out of a running match can go back into it with their state
-- (B, 2026-12-20) the long window with the engine on, popup mode too (the REJOIN card has no expiry)
function SaveSlotConfig.RejoinWindow(): number
	if SaveSlotConfig.EngineOn() then
		return SaveSlotConfig.RejoinSeconds
	end
	local Economy = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Economy")) :: any
	return Economy.RejoinSeconds
end

return SaveSlotConfig
