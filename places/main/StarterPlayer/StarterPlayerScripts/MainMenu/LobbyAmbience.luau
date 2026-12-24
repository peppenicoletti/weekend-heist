--!strict
-- LobbyAmbience (Agent B, 2026-11-18; Agent A 2026-11-21 added the compact lobby's glows): small client-only life for the hideout lobby while the player is in it
-- (user: "più atmosfera"): this client's light and bloom, the gate's glow and the pads pulsing, the beacons blinking,
-- the monitors' scan lines moving. LobbyAmbience.start() returns a function that stops it and puts everything back.

local Lighting = game:GetService("Lighting")
-- (A, 2026-11-26, record A-2026-11-26-looted-yields-light) the place's own light, to put back
local LightingBase = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("LightingBase"))
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local LobbyAmbience = {}

-- 2026-11-19 (user: "rendi il lighting della mappa costante"; record B-2026-11-19-lobby-even-light): a little brighter
-- (was 88, 82, 108). In this lighting style the ambient helps little indoors: the even light comes from the nine lamps,
-- set wide and soft so they overlap (Workspace/Lobby/Atmosphere/LampSpot).
-- (Agent A, 2026-11-26, record A-2026-11-26-lobby-even-light; user: "la puoi modificare in lobby per farlo piu uniforme ovunque,
-- ma senza riflettere su cose come il personaggio?") an even light: a higher ambient (it was 112, 104, 132, darker since
-- 2026-11-21 so the lamps made pools), the lamps softer and wider so their light overlaps (LAMP; they were 3.8 / 34 / 70
-- degrees), no environment reflections or sky light (shiny highlights on the characters) and the bloom only on the neon
-- (threshold 2.4, as the casino; it was 1.5, which made white clothes glow). Checked in Play, before/after captures.
local AMBIENT = Color3.fromRGB(150, 145, 170) -- (A, 2026-12-13, with the lamps at 0.7 so white clothes no longer clip: the room keeps its level; 140, 135, 160 before, plan H had 166, 160, 186, before that 128, 124, 150)
local BLOOM = { Intensity = 0.2, Size = 24, Threshold = 3 } -- (A, 2026-12-13, user's reference: no halo on white characters, the neon keeps a soft glow; 0.24 / 24 / 2.4 before, plan H had 0.42, before that 0.3 / 24 / 2.4, and 0.45 / 24 / 1.5)
local LAMP = { Brightness = 0.7, Range = 48, Angle = 180 } -- every SpotLight under Workspace.Lobby.Lights -- (A, 2026-12-13: 8 lamps reach a player at the spawn and summed to a clipped, glowing white at 1.1; plan H had 1.6 / 60 / 180, before that 1.2 / 48 / 120)

function LobbyAmbience.start(): () -> ()
	local lobby = workspace:FindFirstChild("Lobby")
	local tweens: { Tween } = {}
	local restore: { () -> () } = {}
	local conns: { RBXScriptConnection } = {}

	-- light and bloom, on this client only
	Lighting.Ambient = AMBIENT
	Lighting.OutdoorAmbient = AMBIENT
	table.insert(restore, function()
		-- (A, 2026-11-26) back to the place's own light, not what was on at the start (it could be a skipped intro's dark)
		local base = LightingBase.Get()
		Lighting.Ambient = base.Ambient
		Lighting.OutdoorAmbient = base.OutdoorAmbient
	end)
	local bloom = Lighting:FindFirstChildOfClass("BloomEffect")
	if bloom then
		local was = { Intensity = bloom.Intensity, Size = bloom.Size, Threshold = bloom.Threshold }
		bloom.Intensity, bloom.Size, bloom.Threshold = BLOOM.Intensity, BLOOM.Size, BLOOM.Threshold
		table.insert(restore, function()
			bloom.Intensity, bloom.Size, bloom.Threshold = was.Intensity, was.Size, was.Threshold
		end)
	end
	-- (2026-11-26) no reflections or sky light in the lobby, and the lamps soft and wide (see LAMP); put back on leaving
	local envSpec, envDiff = Lighting.EnvironmentSpecularScale, Lighting.EnvironmentDiffuseScale
	Lighting.EnvironmentSpecularScale = 0
	Lighting.EnvironmentDiffuseScale = 0
	table.insert(restore, function()
		Lighting.EnvironmentSpecularScale = envSpec
		Lighting.EnvironmentDiffuseScale = envDiff
	end)
	local lampFolder = lobby and lobby:FindFirstChild("Lights")
	local function soften(d: Instance)
		if d:IsA("SpotLight") then
			local was = { Brightness = d.Brightness, Range = d.Range, Angle = d.Angle }
			d.Brightness, d.Range, d.Angle = LAMP.Brightness, LAMP.Range, LAMP.Angle
			table.insert(restore, function()
				d.Brightness, d.Range, d.Angle = was.Brightness, was.Range, was.Angle
			end)
		end
	end
	if lampFolder then
		for _, d in lampFolder:GetDescendants() do
			soften(d)
		end
		table.insert(conns, lampFolder.DescendantAdded:Connect(soften))
	end

	local reduce = Players.LocalPlayer:GetAttribute("ReduceEffects") == true
	local function pulse(inst: Instance, prop: string, to: any, time: number)
		if reduce then
			return
		end
		local from = (inst :: any)[prop]
		local t = TweenService:Create(inst, TweenInfo.new(time, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { [prop] = to })
		t:Play()
		table.insert(tweens, t)
		table.insert(restore, function()
			(inst :: any)[prop] = from
		end)
	end
	if lobby then
		local gate = lobby:FindFirstChild("HeistGate")
		if gate then
			for _, d in gate:GetDescendants() do
				if d:IsA("BasePart") then
					if d.Name == "Glow" then
						pulse(d, "Transparency", 0.5, 1.7)
					elseif d.Name == "GlowBand" then
						pulse(d, "Transparency", 0.8, 1.1)
					elseif d.Name == "PadGlow" then
						pulse(d, "Transparency", 0.82, 1.3)
					-- the compact lobby's gate (Agent A, 2026-11-21, record A-2026-11-21-compact-lobby): the HEIST
					-- marquee's bulbs blink, the post lamps breathe; the letters stay steady so they read
					elseif d.Name == "Glow_GateBulbs" then
						pulse(d, "Transparency", 0.55, 0.7)
					elseif d.Name == "Glow_GateLamps" then
						pulse(d, "Transparency", 0.45, 1.4)
					end
				end
			end
		end
		-- the shops' sign bulbs and shelf lights pulse slowly (Agent A, 2026-11-21)
		for _, shopName in { "RobuxShop", "Shop" } do
			local shop = lobby:FindFirstChild(shopName)
			if shop then
				for _, d in shop:GetDescendants() do
					if d:IsA("BasePart") and d.Name:sub(1, 9) == "Glow_Back" then
						pulse(d, "Transparency", 0.4, 2.2)
					end
				end
			end
		end
		local details = lobby:FindFirstChild("Details")
		if details then
			local scans: { { Part: BasePart, Base: CFrame, Phase: number } } = {}
			for _, d in details:GetDescendants() do
				if d:IsA("BasePart") then
					if d.Name == "Beacon" then
						pulse(d, "Color", Color3.fromRGB(110, 50, 10), 0.55)
					elseif d.Name == "MonitorScan" then
						table.insert(scans, { Part = d, Base = d.CFrame, Phase = #scans * 0.37 })
					end
				end
			end
			if #scans > 0 and not reduce then
				-- a scan line travels down each monitor
				table.insert(conns, RunService.Heartbeat:Connect(function()
					local now = os.clock()
					for _, s in scans do
						local k = (now * 0.35 + s.Phase) % 1
						s.Part.CFrame = s.Base + Vector3.new(0, 1.1 - 2.2 * k, 0)
					end
				end))
				table.insert(restore, function()
					for _, s in scans do
						s.Part.CFrame = s.Base
					end
				end)
			end
		end
	end

	local stopped = false
	return function()
		if stopped then
			return
		end
		stopped = true
		for _, c in conns do
			c:Disconnect()
		end
		for _, t in tweens do
			t:Cancel()
		end
		for _, r in restore do
			r()
		end
	end
end

return LobbyAmbience
