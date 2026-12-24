--!strict
-- PlaceRole (Agent B, 2026-11-30, record B-2026-11-30-two-places; user: "ora separa la lobby dal heist in due server
-- diversi" -> two places of one universe, one Studio file published to both; the join intro lands in the lobby).
-- Which map this place runs:
--   * "Lobby": the start place (LOBBY_PLACE). Its servers park the casino once they have started
--     (ServerScriptService/PlaceRoleBoot), so no client loads it; a pad's crew goes to a reserved server of HEIST_PLACE.
--   * "Heist": HEIST_PLACE. Only a crew's reserved match server runs there (Systems/MatchFlow); any other server sends
--     its players to the lobby place. It keeps both maps (MainMenu and the lobby scripts wait for the lobby).
--   * "Both": HEIST_PLACE still 0, any other place id (a test copy), and Studio: the single place as before (lobby and
--     casino; a crew's match server is a reserved server of this same place).
-- Studio test switch: the ReplicatedStorage attribute DevPlaceRole = "Lobby" or "Heist", set in Edit before Play (with
-- "Heist", DevMatchServer as well: see MatchFlow). Studio can't teleport, so a lobby's pad then stays in the lobby.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

export type Role = "Lobby" | "Heist" | "Both"

local PlaceRole = {}
PlaceRole.LOBBY_PLACE = 116841450681214 -- the start place (the lobby)
PlaceRole.HEIST_PLACE = 0 -- the heist place of the same universe, once it exists (0: not yet = the single place)

-- pure (unit-testable): the role of `placeId`; `dev` = the Studio switch, `studio` = running in Studio
function PlaceRole.Of(placeId: number, heistPlace: number, dev: any, studio: boolean): Role
	if studio then
		return if dev == "Lobby" or dev == "Heist" then dev else "Both"
	end
	if heistPlace == 0 then
		return "Both"
	elseif placeId == heistPlace then
		return "Heist"
	elseif placeId == PlaceRole.LOBBY_PLACE then
		return "Lobby"
	end
	return "Both"
end

function PlaceRole.Get(): Role
	local studio = RunService:IsStudio()
	return PlaceRole.Of(game.PlaceId, PlaceRole.HEIST_PLACE, if studio then ReplicatedStorage:GetAttribute("DevPlaceRole") else nil, studio)
end

-- where a crew's match server runs: the heist place (from the lobby place), else this place
function PlaceRole.HeistPlace(): number
	return if PlaceRole.Get() == "Lobby" and PlaceRole.HEIST_PLACE ~= 0 then PlaceRole.HEIST_PLACE else game.PlaceId
end

-- where "back to the lobby" goes: the lobby place (from the heist place), else this place
function PlaceRole.LobbyPlace(): number
	return if PlaceRole.Get() == "Heist" then PlaceRole.LOBBY_PLACE else game.PlaceId
end

-- whether this place has a heist of its own (the lobby place has none: its pads only teleport)
function PlaceRole.HasHeist(): boolean
	return PlaceRole.Get() ~= "Lobby"
end

return PlaceRole
