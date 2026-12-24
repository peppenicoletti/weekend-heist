--!strict
-- LobbyPlayClient (Agent A, 2026-12-10, record A-2026-12-10-tutorial-camera-play-button; vault note "Weekend Heist - Lobby",
-- ## PLAY button). User: "aggiungere un tasto play in basso al centro dello schermo che lo teletrasporta in automatico su
-- un pad libero ... e ogni volta che lo preme le freccie hanno una sorta di animazione che evidenzia o anima le freccie che
-- puntano la direzione".
--   * The button: StarterGui/WH_LobbyPlay (built in Edit in FolkStudUI's style: lime face, black outline, a lip, the
--     guide's chevron, PLAY), bottom centre. It shows while the lobby's own HUD does (WH_LobbyTop on), the camera is the
--     player's, the player is not on a pad and no lobby window is open (a kit window: FolkStud "lobby" / "upgrade"). It
--     breathes and a light band sweeps it now and then (not with Reduce effects).
--   * A press asks the server (Remotes.LobbyPlay "Play"; ServerScriptService/LobbyPlay picks the pad and moves the
--     character). Its answer ("Go", pad, "pad" | "front", seconds) turns the camera toward that pad and tells
--     TutorialClient (local attributes LobbyPlayPad, LobbyPlayMode, LobbyPlayPulse) to show the way with pulsing arrows.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local M = require(ReplicatedStorage:WaitForChild("FolkStudUI")) :: any
local Config = require(Shared:WaitForChild("TutorialConfig")) :: any
local Feedback = require(Shared:WaitForChild("Feedback")) :: any

local gui = playerGui:WaitForChild("WH_LobbyPlay") :: ScreenGui
local stage = (gui:WaitForChild("Root") :: Frame):WaitForChild("Stage") :: Frame
local pop = stage:WaitForChild("Pop") :: UIScale
local holder = stage:WaitForChild("Holder") :: Frame
local breath = holder:WaitForChild("Breath") :: UIScale
local button = holder:WaitForChild("Play") :: TextButton
local shine = (button:WaitForChild("Face") :: Frame):FindFirstChild("Shine")
local shineGrad = if shine then shine:FindFirstChildOfClass("UIGradient") else nil
local remote = ReplicatedStorage:WaitForChild("Remotes", math.huge):WaitForChild("LobbyPlay", math.huge) :: RemoteEvent

local LobbyCfg = Config.Lobby or {}
local PADS: string = LobbyCfg.Pads or "Lobby.HeistGate.Pads"
local TURN_BIND = "WH_LobbyPlayTurn"
local TURN_SECONDS = 0.4
-- degrees: down, and a little to the side of the pad. Straight behind the character and level, the arrows from it to the
-- pad lie along the view, hidden behind the character (seen in Studio, 2026-12-10)
local TURN_PITCH = -28
local TURN_YAW = 9

local function reduced(): boolean
	return Feedback.reduced ~= nil and Feedback.reduced() == true
end
local function padPart(name: string): BasePart?
	local folder: Instance? = workspace
	for _, part in string.split(PADS, ".") do
		folder = if folder then folder:FindFirstChild(part) else nil
	end
	local model = if folder then folder:FindFirstChild(name) else nil
	local part = if model then model:FindFirstChild("Pad") else nil
	return if part and part:IsA("BasePart") then part else nil
end

-- ===== the camera: toward the pad, round the character (third person in the lobby; first person works the same) =====
local function turnToward(part: BasePart)
	local seconds = if reduced() then 0 else TURN_SECONDS
	local fromRot: CFrame? = nil
	local t0 = os.clock()
	local giveUp = os.clock() + 3
	pcall(function()
		RunService:UnbindFromRenderStep(TURN_BIND)
	end)
	RunService:BindToRenderStep(TURN_BIND, Enum.RenderPriority.Camera.Value + 1, function()
		local c = workspace.CurrentCamera
		if not c or c.CameraType ~= Enum.CameraType.Custom or os.clock() > giveUp or not part.Parent then
			RunService:UnbindFromRenderStep(TURN_BIND)
			return
		end
		local focus = c.Focus.Position
		local flat = Vector3.new(part.Position.X - focus.X, 0, part.Position.Z - focus.Z)
		if flat.Magnitude < 1 then
			RunService:UnbindFromRenderStep(TURN_BIND)
			return
		end
		local p = math.rad(TURN_PITCH)
		local side = CFrame.Angles(0, math.rad(TURN_YAW), 0):VectorToWorldSpace(flat.Unit)
		local want = side * math.cos(p) + Vector3.new(0, math.sin(p), 0)
		if not fromRot then
			fromRot = CFrame.lookAt(Vector3.zero, c.CFrame.LookVector)
			t0 = os.clock()
		end
		local a = if seconds <= 0 then 1 else math.clamp((os.clock() - t0) / seconds, 0, 1)
		local e = 1 - (1 - a) ^ 3
		local rot = (fromRot :: CFrame):Lerp(CFrame.lookAt(Vector3.zero, want), e)
		local dist = (c.CFrame.Position - focus).Magnitude
		c.CFrame = CFrame.new(focus) * rot * CFrame.new(0, 0, dist)
		if a >= 1 then
			RunService:UnbindFromRenderStep(TURN_BIND)
		end
	end)
end

-- ===== the press and the server's answer =====
local busyUntil = 0
local pulses = 0
local function onPress()
	if os.clock() < busyUntil then
		return
	end
	busyUntil = os.clock() + 1.1
	remote:FireServer("Play")
end
M.live(gui, { play = onPress })

remote.OnClientEvent:Connect(function(kind: unknown, padName: unknown, mode: unknown, seconds: unknown)
	if kind ~= "Go" or typeof(padName) ~= "string" then
		return
	end
	local part = padPart(padName)
	local lead = if typeof(seconds) == "number" then seconds else 0
	busyUntil = math.max(busyUntil, os.clock() + lead + 0.4)
	local function tell()
		pulses += 1
		player:SetAttribute("LobbyPlayPad", padName)
		player:SetAttribute("LobbyPlayMode", if mode == "front" then "front" else "pad")
		player:SetAttribute("LobbyPlayPulse", pulses) -- TutorialClient: the way to this pad, the arrows pulse
	end
	if mode == "front" then
		-- every pad busy: the server has put the character in front of this one; turn and show the way once it is there
		task.delay(0.25, function()
			if part then
				turnToward(part)
			end
			tell()
		end)
	else
		if part then
			turnToward(part)
		end
		tell()
	end
end)

-- ===== when it shows =====
-- a window: the kit's lobby and upgrade windows (attribute FolkStud), the ones FolkStudUI's cover blur tracks. (Not by
-- DisplayOrder: WH_PassSpotCards, the pass cards' screen at 35, is on all the time.)
local function windowUp(): boolean
	for _, g in playerGui:GetChildren() do
		if g:IsA("ScreenGui") and g.Enabled then
			local kind = g:GetAttribute("FolkStud")
			if kind == "lobby" or kind == "upgrade" then
				return true
			end
		end
	end
	return false
end
local function wanted(): boolean
	local top = playerGui:FindFirstChild("WH_LobbyTop")
	local cam = workspace.CurrentCamera
	return top ~= nil and top:IsA("ScreenGui") and top.Enabled
		and player:GetAttribute("InLobby") == true and player:GetAttribute("InCutscene") ~= true
		and player:GetAttribute("PadName") == nil
		and cam ~= nil and cam.CameraType == Enum.CameraType.Custom
		and not windowUp()
end
local shown = false
local function setShown(on: boolean)
	if on == shown then
		return
	end
	shown = on
	if on then
		pop.Scale = 0.6
		gui.Enabled = true
		TweenService:Create(pop, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	else
		gui.Enabled = false
	end
end
gui.Enabled = false

local checkAt = 0
local shineAt = os.clock() + 1.5
RunService.RenderStepped:Connect(function()
	local now = os.clock()
	if now >= checkAt then
		checkAt = now + 0.15
		setShown(wanted())
	end
	if not shown then
		return
	end
	if reduced() then
		breath.Scale = 1
		return
	end
	-- breathing, and a light band across the face every few seconds
	breath.Scale = 1 + 0.035 * (0.5 + 0.5 * math.sin(now * 3.4))
	if shineGrad then
		local k = (now - shineAt) / 0.7
		if k >= 1 then
			shineAt = now + 2.6
			shineGrad.Offset = Vector2.new(-1.2, 0)
		elseif k >= 0 then
			shineGrad.Offset = Vector2.new(-1.2 + 2.4 * k, 0)
		end
	end
end)
