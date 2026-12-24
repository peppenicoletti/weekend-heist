--!strict
-- GraphicsQuality (Agent A, 2026-11-22, record A-2026-11-22-perf-tier1; perf audit #9, user: "Alta per tutti"): the
-- GRAPHICS setting on this client. Shared/Menu/MenuSettings key Graphics: 3 HIGH (the default: the game exactly as built),
-- 2 MEDIUM, 1 LOW. A lower tier only cuts visual cost here; gameplay and everything that informs the player (prompts, labels,
-- the tutorial guide, the HUD, raid and event cues, effect lights driven by scripts) stay as they are.
--   HIGH   : nothing changes.
--   MEDIUM : no shadows (Lighting.GlobalShadows off on this client; lights that cast shadows stop casting them).
--   LOW    : MEDIUM, plus Lighting's Bloom off and the 55 decorative SurfaceLights of Workspace.Casino.Map.Lights off.
-- The row: StarterGui/WH_LobbySettings.Root.Stage.RowGraphics (- / +, Offer "Graphics"); LobbyHud and GameSettings call
-- MenuSettings.Set on it like the volumes, and this script writes its value (HIGH / MEDIUM / LOW) in both windows.
-- The LocalPlayer attribute GraphicsTier (1..3) is set for effect scripts that want to scale down later.
-- (B, 2026-11-27, save data v2) Saved on the account per device class (Phone / PC / Console, MenuSettings.DeviceClass()):
-- MenuSettings loads this device's tier from the server (and from the last server's copy after a hop) and fires Changed,
-- so it is applied here exactly like a press on the row. No code change was needed here.

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MenuSettings = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Menu"):WaitForChild("MenuSettings")) :: any
local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local NAMES = { [1] = "LOW", [2] = "MEDIUM", [3] = "HIGH" }

local tier = 3
local baseGlobalShadows: boolean? = nil -- Lighting.GlobalShadows as the place has it (read the first time it is changed)
local baseBloom: boolean? = nil -- the Bloom's Enabled as the place has it (same)
local shadowLights: { [Light]: boolean } = {} -- lights that cast shadows as built
local decorLights: { [Light]: boolean } = {} -- the casino's decorative SurfaceLights: their own Enabled as built

local function applyLight(l: Light)
	if shadowLights[l] then
		l.Shadows = tier >= 3
	end
	if decorLights[l] ~= nil then
		l.Enabled = if tier >= 2 then decorLights[l] else false
	end
end

local function track(d: Instance)
	if not d:IsA("Light") then
		return
	end
	if d.Shadows and shadowLights[d] == nil then
		shadowLights[d] = true
	end
	if d:IsA("SurfaceLight") and decorLights[d] == nil then
		local map = workspace:FindFirstChild("Casino")
		local lights = map and map:FindFirstChild("Map")
		lights = lights and lights:FindFirstChild("Lights")
		if lights and d:IsDescendantOf(lights) then
			decorLights[d] = d.Enabled
		end
	end
	if tier < 3 then
		applyLight(d)
	end
	d.AncestryChanged:Once(function()
		if not d:IsDescendantOf(game) then
			shadowLights[d] = nil
			decorLights[d] = nil
		end
	end)
end

local function applyAll()
	if tier < 3 and baseGlobalShadows == nil then
		baseGlobalShadows = Lighting.GlobalShadows
	end
	if baseGlobalShadows ~= nil then
		Lighting.GlobalShadows = if tier >= 3 then baseGlobalShadows else false
	end
	local bloom = Lighting:FindFirstChildOfClass("BloomEffect")
	if bloom then
		if tier < 2 and baseBloom == nil then
			baseBloom = bloom.Enabled
		end
		if baseBloom ~= nil then
			bloom.Enabled = if tier >= 2 then baseBloom else false
		end
	end
	for l in shadowLights do
		applyLight(l)
	end
	for l in decorLights do
		applyLight(l)
	end
	player:SetAttribute("GraphicsTier", tier)
end

-- the value on the settings rows (the lobby's window and the in-game copy)
local function paintRow(gui: Instance?)
	local stage = gui and gui:FindFirstChild("Root")
	stage = stage and stage:FindFirstChild("Stage")
	local row = stage and stage:FindFirstChild("RowGraphics")
	if not row then
		return
	end
	for _, n in { "Value", "ValueDrop" } do
		local l = row:FindFirstChild(n)
		if l and l:IsA("TextLabel") and l.Text ~= NAMES[tier] then
			l.Text = NAMES[tier]
		end
	end
end
local function paintRows()
	paintRow(playerGui:FindFirstChild("WH_LobbySettings"))
	paintRow(playerGui:FindFirstChild("WH_GameSettings"))
end
playerGui.ChildAdded:Connect(function(c)
	if c.Name == "WH_LobbySettings" or c.Name == "WH_GameSettings" then
		task.defer(paintRow, c)
	end
end)

local function setTier(v: any)
	local t = math.clamp(math.floor((tonumber(v) or 3) + 0.5), 1, 3)
	if t == tier then
		paintRows()
		return
	end
	tier = t
	applyAll()
	paintRows()
end

-- lights stream in and out (StreamingEnabled): watch the two places that have them
for _, name in { "Casino", "Lobby" } do
	task.spawn(function()
		local root = workspace:WaitForChild(name, 60)
		if not root then
			return
		end
		for _, d in root:GetDescendants() do
			track(d)
		end
		root.DescendantAdded:Connect(track)
	end)
end

MenuSettings.Changed:Connect(function(key: string, value: any)
	if key == "Graphics" then
		setTier(value)
	end
end)
setTier(MenuSettings.Get("Graphics"))
paintRows()
