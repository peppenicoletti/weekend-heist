--!strict
-- CrewClient (Agent A, 2026-11-22, record A-2026-11-22-ideas-1-3-4-5; vault note "Weekend Heist - Video Tips", ideas 4
-- and 5): the crew cues on this client.
--   * Downed (Systems/LifeSystem, Shared/CrewConfig.Revive): the downed player sees a red edge, DOWNED and the seconds
--     left ("a teammate can revive you"); their own revive prompt is hidden for them. Teammates see a REVIVE marker with
--     the seconds over every downed player, at any distance (the prompt itself appears within Range studs).
--   * Back up: "REVIVED BY <name>!" for the revived player, "YOU REVIVED <name>!" for the reviver (EventFx "Revived"), as
--     HUD notices (big outlined words, Shared/NoticeText; Agent A, 2026-11-24).
--   * The lobby after a heist: "YOU BANKED N GEMS" (teleport data WH_Banked from LifeSystem.ToLobby / EndingService).
--   * (A, 2026-11-29, record A-2026-11-29-robux-revive) nobody up to revive (DownedSolo, held for the Robux REVIVE): the
--     words say KNOCKED OUT; while StarterPlayerScripts/ReviveClient's card is up (local attribute ReviveCard) it shows
--     those words and the seconds itself, so this box hides (the red edge stays).
-- Folk look: Montserrat Heavy, black outlines, Back-eased pops; Reduce effects keeps every cue but stops the motion.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Feedback = require(Shared:WaitForChild("Feedback")) :: any
local Device = require(Shared:WaitForChild("Device")) :: any -- (B, 2026-12-19, phone UI) up from the notices: the downed box scales with it

local FONT = Font.fromEnum(Enum.Font.FredokaOne)
local hex = Color3.fromHex
local WHITE, BLACK = Color3.new(1, 1, 1), Color3.new(0, 0, 0)
local RED, GOLD, LIME = hex("FF3040"), hex("FFE600"), hex("8CFF00")

local function new(class: string, props: { [string]: any }, parent: Instance?): any
	local o = Instance.new(class)
	for k, v in props do
		(o :: any)[k] = v
	end
	if o:IsA("GuiObject") then
		o.BorderSizePixel = 0
	end
	o.Parent = parent
	return o
end
local function text(parent: Instance, name: string, str: string, size: number, color: Color3, props: { [string]: any }): TextLabel
	local l = new("TextLabel", { Name = name, BackgroundTransparency = 1, FontFace = FONT, Text = str, TextSize = size, TextColor3 = color, Size = UDim2.new(1, 0, 0, size * 1.25) }, parent)
	new("UIStroke", { Thickness = if size >= 28 then 3.5 else 2.2, Color = BLACK, LineJoinMode = Enum.LineJoinMode.Bevel }, l)
	for k, v in props do
		(l :: any)[k] = v
	end
	return l
end
local function serverNow(): number
	return workspace:GetServerTimeNow()
end

local gui = new("ScreenGui", { Name = "WH_Crew", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 66, ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, playerGui)

-- ===== the local player downed =====
local downed = new("Frame", { Name = "Downed", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Visible = false }, gui)
local tint = new("Frame", { Name = "Tint", BackgroundColor3 = RED, BackgroundTransparency = 0.82, Size = UDim2.fromScale(1, 1) }, downed)
local box = new("Frame", { Name = "Box", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.36), Size = UDim2.fromOffset(520, 150) }, downed)
local boxPop = new("UIScale", { Name = "Pop", Scale = 1 }, box)
-- (B, 2026-12-19, phone UI) a phone: the box (520 x 150 design px, DOWNED / KNOCKED OUT at 64) is drawn at the HUD's scale
-- (at 1 it took two thirds of a 780 x 360 screen's width); a PC keeps 1
local function boxScale(): number -- (B, 2026-12-19, phone UI)
	return if Device.compact() then Device.hudScale() else 1
end
local downedTitle = text(box, "Title", "DOWNED", 64, RED, { Position = UDim2.fromOffset(0, 0), Size = UDim2.new(1, 0, 0, 72) })
local downedSub = text(box, "Sub", "A TEAMMATE CAN REVIVE YOU", 24, WHITE, { Position = UDim2.fromOffset(0, 74), Size = UDim2.new(1, 0, 0, 30) })
local downedSecs = text(box, "Secs", "30", 34, GOLD, { Position = UDim2.fromOffset(0, 106), Size = UDim2.new(1, 0, 0, 40) })

-- (A, 2026-11-29) KNOCKED OUT when nobody is up; the box gives way to the REVIVE card
local function layoutDowned()
	local solo = player:GetAttribute("DownedSolo") == true
	box.Visible = player:GetAttribute("ReviveCard") ~= true
	downedTitle.Text = if solo then "KNOCKED OUT" else "DOWNED"
	downedSub.Text = if solo then "NOBODY IS LEFT TO REVIVE YOU" else "A TEAMMATE CAN REVIVE YOU"
end
player:GetAttributeChangedSignal("ReviveCard"):Connect(layoutDowned)
player:GetAttributeChangedSignal("DownedSolo"):Connect(layoutDowned)

local function setOwnPrompt()
	local ch = player.Character
	local root = ch and ch:FindFirstChild("HumanoidRootPart")
	local prompt = root and root:FindFirstChild("WH_Revive")
	if prompt and prompt:IsA("ProximityPrompt") then
		prompt.Enabled = false -- not for yourself
	end
end
local wasDowned = false
local function refreshDowned()
	local on = player:GetAttribute("Downed") == true
	if on and not wasDowned then
		layoutDowned()
		downed.Visible = true
		Feedback.play("KO") -- (A, 2026-11-29 sound pass) knock-out bonk + falling horn (was RefuseKnock)
		local bs = boxScale() -- (B, 2026-12-19, phone UI) (1 on a PC)
		boxPop.Scale = bs -- (B, 2026-12-19, phone UI)
		if not Feedback.reduced() then
			boxPop.Scale = 0.5 * bs -- (B, 2026-12-19, phone UI) was 0.5
			TweenService:Create(boxPop, TweenInfo.new(0.4, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = bs }):Play() -- (B, 2026-12-19, phone UI) was 1
		end
		task.delay(0.2, setOwnPrompt)
	elseif not on and wasDowned then
		downed.Visible = false
		-- (A, 2026-11-29 sound pass) you stand up (crew revive or Robux revive): the one Revived cue (not when eliminated)
		if player:GetAttribute("Eliminated") ~= true then
			Feedback.play("Revived")
		end
	end
	wasDowned = on
end
player:GetAttributeChangedSignal("Downed"):Connect(refreshDowned)
refreshDowned()
Device.Changed:Connect(function() -- (B, 2026-12-19, phone UI) a turned / resized screen while the box is up
	if downed.Visible then
		boxPop.Scale = boxScale()
	end
end)

-- ===== teammates downed: a REVIVE marker over each =====
local markers: { [Player]: BillboardGui } = {}
local function markerFor(p: Player): BillboardGui?
	local ch = p.Character
	local head = ch and (ch:FindFirstChild("Head") or ch:FindFirstChild("HumanoidRootPart"))
	if not head or not head:IsA("BasePart") then
		return nil
	end
	local b = markers[p]
	if b and b.Adornee == head and b.Parent then
		return b
	end
	if b then
		b:Destroy()
	end
	b = new("BillboardGui", { Name = "WH_ReviveMarker", Adornee = head, AlwaysOnTop = true, LightInfluence = 0, MaxDistance = 400, Size = UDim2.fromOffset(150, 64), StudsOffset = Vector3.new(0, 3.2, 0), ResetOnSpawn = false }, gui)
	local plate = new("Frame", { Name = "Plate", BackgroundColor3 = hex("1E0A28"), AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 1) }, b)
	new("UICorner", { CornerRadius = UDim.new(0, 14) }, plate)
	new("UIStroke", { Thickness = 3, Color = BLACK, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, plate)
	text(plate, "Title", "+ REVIVE", 22, LIME, { Position = UDim2.fromOffset(0, 4), Size = UDim2.new(1, 0, 0, 28) })
	text(plate, "Secs", "", 18, GOLD, { Position = UDim2.fromOffset(0, 32), Size = UDim2.new(1, 0, 0, 24) })
	markers[p] = b
	return b
end
Players.PlayerRemoving:Connect(function(p)
	local b = markers[p]
	if b then
		b:Destroy()
		markers[p] = nil
	end
end)

local tmDown: { [Player]: boolean } = {} -- (A, 2026-11-29 sound pass) teammates already heard going down
local acc = 0
RunService.Heartbeat:Connect(function(dt: number)
	acc += dt
	if acc < 0.1 then
		return
	end
	acc = 0
	local now = serverNow()
	if wasDowned then
		local untilAt = player:GetAttribute("DownedUntil")
		local left = if typeof(untilAt) == "number" then math.max(0, math.ceil(untilAt - now)) else 0
		downedSecs.Text = tostring(left)
		tint.BackgroundTransparency = if Feedback.reduced() then 0.8 else 0.8 + 0.06 * math.sin(os.clock() * 4)
		setOwnPrompt()
	end
	for _, p in Players:GetPlayers() do
		if p ~= player then
			local isDown = p:GetAttribute("Downed") == true and player:GetAttribute("Eliminated") ~= true
			if isDown and not tmDown[p] then
				tmDown[p] = true
				Feedback.play("CrewDown") -- (A, 2026-11-29 sound pass) a crewmate goes down, once per down
			elseif not isDown then
				tmDown[p] = nil
			end
			if isDown then
				local b = markerFor(p)
				if b then
					local untilAt = p:GetAttribute("DownedUntil")
					local left = if typeof(untilAt) == "number" then math.max(0, math.ceil(untilAt - now)) else 0
					local secs = b:FindFirstChild("Plate") and (b :: any).Plate:FindFirstChild("Secs")
					if secs then
						secs.Text = p.DisplayName .. "  " .. tostring(left) .. "s"
					end
					b.Enabled = true
				end
			elseif markers[p] then
				markers[p]:Destroy()
				markers[p] = nil
			end
		end
	end
end)

-- ===== short notices (revived, banked) =====
-- (Agent A, 2026-11-24, user: no pill or box behind a notice, bigger words; approved mockup) a revive is a HUD notice
-- like any other (Feedback.notice: the big outlined words of Shared/NoticeText under the top-centre stack, a heart
-- beside them). The gems banked after a heist show in the lobby, where the HUD's notice layer is off, on this script's
-- own banner with the same look (under the lobby's top block).
local NoticeText = require(Shared:WaitForChild("NoticeText")) :: any
-- (Device: required at the top; B, 2026-12-19, phone UI)
local toast = new("CanvasGroup", { Name = "Toast", BackgroundTransparency = 1 }, gui)
local toastFit = new("UIScale", { Name = "Fit", Scale = 1 }, toast)
local banner = NoticeText.new(toast)
local function showToast(str: string, kind: string, iconKey: string?, seconds: number?)
	local icons = ReplicatedStorage:FindFirstChild("UiIcons")
	local img = if icons and iconKey then icons:GetAttribute(iconKey) else nil
	toastFit.Scale = Device.hudScale()
	banner:show(str, kind, if typeof(img) == "string" then img else nil, seconds)
	Feedback.play("Good")
end

task.spawn(function()
	-- (Agent A, 2026-11-24: the remote lives in ReplicatedStorage.Remotes; the old path never found it, so no revive
	-- message ever showed)
	local remotes = ReplicatedStorage:WaitForChild("Remotes", 60)
	local fx = remotes and remotes:WaitForChild("EventFx", 60)
	if fx and fx:IsA("RemoteEvent") then
		fx.OnClientEvent:Connect(function(kind: any, who: any, by: any)
			if kind == "Revived" and typeof(who) == "Instance" and typeof(by) == "Instance" then
				if who == player then
					Feedback.notice("REVIVED BY " .. string.upper((by :: Player).DisplayName) .. "!", "good:revive")
				elseif by == player then
					Feedback.play("Success") -- (A, 2026-11-29 sound pass) the reviver's revive completed
					Feedback.notice("YOU REVIVED " .. string.upper((who :: Player).DisplayName) .. "!", "good:revive")
				end
			end
		end)
	end
end)

-- (A, 2026-11-29 sound pass) revive hold: while you hold the WH_Revive prompt on a downed crewmate, a glassy ringing loop
-- (Heavenly Tone 9125605298) rises 0.85 -> 1.3 over the prompt's HoldDuration; 0.15 s fade out on release / trigger
do
	local PPS = game:GetService("ProximityPromptService")
	local holdSound: Sound? = nil
	local function stopHold()
		local s = holdSound
		holdSound = nil
		if s then
			local tw = TweenService:Create(s, TweenInfo.new(0.15), { Volume = 0 })
			tw:Play()
			tw.Completed:Once(function()
				s:Destroy()
			end)
		end
	end
	PPS.PromptButtonHoldBegan:Connect(function(prompt: ProximityPrompt, who: Player)
		if who ~= player or prompt.Name ~= "WH_Revive" then
			return
		end
		stopHold()
		local s = Instance.new("Sound")
		s.Name = "WH_ReviveHold"
		s.SoundId = "rbxassetid://9125605298"
		s.Looped = true
		s.Volume = 0.18
		local p = Feedback.pitch()
		s.PlaybackSpeed = 0.85 * p
		s.SoundGroup = Feedback.groupFor(nil)
		s.Parent = game:GetService("SoundService")
		s:Play()
		TweenService:Create(s, TweenInfo.new(math.max(0.1, prompt.HoldDuration), Enum.EasingStyle.Linear), { PlaybackSpeed = 1.3 * p }):Play()
		holdSound = s
	end)
	PPS.PromptButtonHoldEnded:Connect(function(prompt: ProximityPrompt, who: Player)
		if who == player and prompt.Name == "WH_Revive" then
			stopHold()
		end
	end)
	PPS.PromptTriggered:Connect(function(prompt: ProximityPrompt, who: Player)
		if who == player and prompt.Name == "WH_Revive" then
			stopHold()
		end
	end)
end

-- ===== the lobby after a heist: the gems this player banked =====
task.spawn(function()
	local ok, data = pcall(function()
		return TeleportService:GetLocalPlayerTeleportData()
	end)
	local banked = if ok and typeof(data) == "table" and typeof((data :: any).WH_Banked) == "number" then math.floor((data :: any).WH_Banked) else 0
	-- (A-match, 2026-11-25) a whole crew sent back together carries one table: user id -> gems (WH_BankedBy)
	local by = if ok and typeof(data) == "table" then (data :: any).WH_BankedBy else nil
	if banked <= 0 and typeof(by) == "table" and typeof(by[tostring(player.UserId)]) == "number" then
		banked = math.floor(by[tostring(player.UserId)])
	end
	if banked <= 0 then
		return
	end
	-- once the player walks in the lobby (MainMenu's camera is the player's own)
	local t0 = os.clock()
	while os.clock() - t0 < 60 do
		local cam = workspace.CurrentCamera
		if player:GetAttribute("InLobby") == true and cam and cam.CameraType == Enum.CameraType.Custom then
			break
		end
		task.wait(0.25)
	end
	task.wait(0.8)
	showToast("YOU BANKED " .. tostring(banked) .. " GEMS!", "gems", "gem", 3.5)
end)
