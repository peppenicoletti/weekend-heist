--!strict
-- MapLighting (Agent A, 2026-12-18, Christmas update XU-15, record A-2026-12-17-xu15-workshop-map): a heist map's own light.
-- A map may carry Map/LightingProfile (a Configuration) whose attributes say how the place should be lit while that map runs:
--   ClockTime (0-24), Brightness (0-10), Ambient, OutdoorAmbient (Color3), ExposureCompensation (-3..3, optional),
--   AtmosphereDensity (0-1), AtmosphereColor (Color3), AtmosphereHaze (0-10, optional), AtmosphereGlare (0-10, optional).
-- Apply(map) (server: MapBoot calls it right after the map is mounted) sets Lighting and Lighting.Atmosphere from it and also
-- writes Lighting's BaseAmbient / BaseOutdoorAmbient / BaseExposure attributes, so LightingBase (the client resets after the
-- vault intro and the cutscenes) brings back the map's light instead of the casino's. Missing or wrong-typed values are
-- skipped; numbers are clamped. No profile: nothing changes and Apply returns false.
-- Restore() puts back exactly what the last Apply changed (Studio and tests; a match server runs one map, so it never needs it).
local Lighting = game:GetService("Lighting")

local MapLighting = {}

local saved: { [Instance]: { [string]: any } } = {}
local savedAttrs: { [string]: any } = {}
local applied = false

local function remember(obj: Instance, prop: string)
	local t = saved[obj]
	if not t then
		t = {}
		saved[obj] = t
	end
	if t[prop] == nil then
		t[prop] = (obj :: any)[prop]
	end
end

local function setProp(obj: Instance, prop: string, value: any)
	remember(obj, prop)
	;(obj :: any)[prop] = value
end

local function num(v: any, lo: number, hi: number): number?
	if typeof(v) == "number" and v == v then
		return math.clamp(v, lo, hi)
	end
	return nil
end

local function col(v: any): Color3?
	return if typeof(v) == "Color3" then v else nil
end

local function setBase(name: string, value: any)
	if savedAttrs[name] == nil then
		savedAttrs[name] = Lighting:GetAttribute(name) or false -- false = it was not set
	end
	Lighting:SetAttribute(name, value)
end

-- the map's profile, or nil
function MapLighting.Profile(map: Instance): Configuration?
	local root = map:FindFirstChild("Map")
	local p = if root then root:FindFirstChild("LightingProfile") else map:FindFirstChild("LightingProfile")
	return if p and p:IsA("Configuration") then p else nil
end

function MapLighting.Apply(map: Instance): boolean
	local p = MapLighting.Profile(map)
	if not p then
		return false
	end
	if applied then
		MapLighting.Restore()
	end
	local clock = num(p:GetAttribute("ClockTime"), 0, 24)
	if clock then
		setProp(Lighting, "ClockTime", clock)
	end
	local bright = num(p:GetAttribute("Brightness"), 0, 10)
	if bright then
		setProp(Lighting, "Brightness", bright)
	end
	local amb = col(p:GetAttribute("Ambient"))
	if amb then
		setProp(Lighting, "Ambient", amb)
		setBase("BaseAmbient", amb)
	end
	local out = col(p:GetAttribute("OutdoorAmbient"))
	if out then
		setProp(Lighting, "OutdoorAmbient", out)
		setBase("BaseOutdoorAmbient", out)
	end
	local expo = num(p:GetAttribute("ExposureCompensation"), -3, 3)
	if expo then
		setProp(Lighting, "ExposureCompensation", expo)
		setBase("BaseExposure", expo)
	end
	local atmo = Lighting:FindFirstChildOfClass("Atmosphere")
	if atmo then
		local d = num(p:GetAttribute("AtmosphereDensity"), 0, 1)
		if d then
			setProp(atmo, "Density", d)
		end
		local c = col(p:GetAttribute("AtmosphereColor"))
		if c then
			setProp(atmo, "Color", c)
		end
		local h = num(p:GetAttribute("AtmosphereHaze"), 0, 10)
		if h then
			setProp(atmo, "Haze", h)
		end
		local g = num(p:GetAttribute("AtmosphereGlare"), 0, 10)
		if g then
			setProp(atmo, "Glare", g)
		end
	end
	applied = true
	Lighting:SetAttribute("MapLighting", map:GetAttribute("MapId") or map.Name)
	return true
end

function MapLighting.Restore()
	for obj, props in saved do
		if obj.Parent then
			for prop, v in props do
				(obj :: any)[prop] = v
			end
		end
	end
	for name, v in savedAttrs do
		Lighting:SetAttribute(name, if v == false then nil else v)
	end
	table.clear(saved)
	table.clear(savedAttrs)
	applied = false
	Lighting:SetAttribute("MapLighting", nil)
end

return MapLighting
