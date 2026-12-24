--!strict
-- LightingBase (Agent A, 2026-11-26, record A-2026-11-26-looted-yields-light; user: "anche skippando tutti i caricamenti e
-- animazioni possibili voglio sempre che la luce ... deve essere sempre caricata appena entro, nonostante quante animazioni
-- o cutscene skippate"): the place's own light, as Lighting's attributes BaseAmbient, BaseOutdoorAmbient and BaseExposure
-- keep it (set in Edit from the place's values: change them with the place's light). Client scripts that darken or tint the
-- light for a moment (the menu's vault intro, the lobby) put these back instead of what they found when they began, so no
-- order of skips can leave a borrowed light behind. Apply() puts it back at once (MainMenu, on arriving in the heist).
local Lighting = game:GetService("Lighting")

local LightingBase = {}

export type Base = { Ambient: Color3, OutdoorAmbient: Color3, Exposure: number }

function LightingBase.Get(): Base
	local a, o, e = Lighting:GetAttribute("BaseAmbient"), Lighting:GetAttribute("BaseOutdoorAmbient"), Lighting:GetAttribute("BaseExposure")
	return {
		Ambient = if typeof(a) == "Color3" then a else Lighting.Ambient,
		OutdoorAmbient = if typeof(o) == "Color3" then o else Lighting.OutdoorAmbient,
		Exposure = if typeof(e) == "number" then e else Lighting.ExposureCompensation,
	}
end

-- the place's own light at once, and no leftover of the vault intro's grade
function LightingBase.Apply()
	local b = LightingBase.Get()
	Lighting.Ambient = b.Ambient
	Lighting.OutdoorAmbient = b.OutdoorAmbient
	Lighting.ExposureCompensation = b.Exposure
	local grade = Lighting:FindFirstChild("WH_IntroGrade")
	if grade then
		grade:Destroy()
	end
end

return LightingBase
