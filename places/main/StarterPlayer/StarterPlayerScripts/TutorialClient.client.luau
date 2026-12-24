--!strict
-- TutorialClient (Agent A, 2026-11-18, records A-2026-11-18-tutorial-missions and A-2026-11-18-tutorial-highlights-trail;
-- vault note "Weekend Heist - Tutorial"): the first heist's tutorial on this client. The server (Systems/TutorialSystem)
-- decides everything and publishes TutStep, TutCount and TutNeed on the player; this script only shows them:
--   * the mission panel top right (PlayerGui.WH_Tutorial, built in Edit by FolkStudUI.tutorial): the step, its sentence,
--     a bar, a hint and SKIP (press twice: "SURE?");
--   * the guide (the TutorialGuide module under this script): a chest-height ribbon of arrows leads from the player to
--     the step's target, which glows, with a ring and a light pillar at the spot to reach; in the upgrade step the button
--     to press is spotlit and the rest of the screen dimmed (it waits until the tokens are there);
--   * the TUTORIAL COMPLETE banner when the server says "Done" on Remotes/Tutorial.
-- It shows only in the game: InGame, not InMenu, not InCutscene, not Eliminated.
-- In the lobby (2026-11-21) the same guide leads every player to a heist pad at each lobby entry, until they have stood
-- on one (TutorialConfig.Lobby; vault note "Weekend Heist - Video Tips", idea 1).
-- Before the raids (2026-11-25, record A-2026-11-25-raids-royalvault) the same guide leads a player the server marked with
-- the attribute ArmGuide (EventSystem's arm-up, EventConfig.ArmUp) to that weapon's ARMORY pad, until they own a weapon.
-- (2026-11-26, record A-2026-11-26-guide-camera-route) the camera turn to a goal round a corner goes along the way first,
-- then to the goal once it is straight ahead; the arm-up turns the view the same way.
-- (2026-11-29, record A-2026-11-29-tutorial-pad-highlight) in the lobby the arrows take TutorialConfig.Lobby.Color and the chosen
-- pad gets the LobbyPadMarker module's glowing zone, "GO HERE!" and double chevron, and an edge pointer off screen.
-- (2026-12-12, record A-2026-12-12-firstjoin-daily-outlines-buy-quest) the money mountain's white outline, seen through
-- walls (TutorialGuide, TutorialConfig.Outline): on the way to the mountain in a mission that leads there, until that
-- mission's first grab or the vault; and after the last mission until the first cash is taken. After TUTORIAL COMPLETE
-- the banner says KEEP LOOTING! (TutorialConfig.KeepLooting), animated.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Feedback = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Feedback")) -- (Agent A, 2026-11-22, feedback cues)
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local ProximityPromptService = game:GetService("ProximityPromptService") -- (A, 2026-12-20) the focus: the bucket's prompt shown

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("TutorialConfig"))
local LoopConfig = require(Shared:WaitForChild("LoopConfig"))
local M = require(ReplicatedStorage:WaitForChild("FolkStudUI"))
local Guide = require(script:WaitForChild("TutorialGuide"))
local PadMarker = require(script:WaitForChild("LobbyPadMarker")) -- (2026-11-29) the lobby pad's marker
local Device = require(Shared:WaitForChild("Device"))
-- (A, 2026-12-22, record A-2026-12-22-tutorial-smooth-focus) the smooth focus (TutorialConfig.Focus.Smooth) is on
local SM: any = if (Config :: any).Focus then (Config :: any).Focus.Smooth else nil
local function smoothNow(): boolean
	local f = (Guide :: any).smooth
	return SM ~= nil and f ~= nil and f() == true
end
-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) ReleaseFlags.RackV2: no bags (the Fill mission's full hint, below)
local RACK_V2 = (require(Shared:WaitForChild("ReleaseFlags")) :: any).RackV2 == true

local gui = playerGui:WaitForChild("WH_Tutorial") :: ScreenGui
local stage = (gui:WaitForChild("Root") :: Frame):WaitForChild("Stage") :: Frame
local done = gui:WaitForChild("Done") :: Frame
local skipButton = stage:WaitForChild("Skip") :: TextButton
local skipLabel = skipButton:WaitForChild("Label") :: TextLabel
local PANEL_ORDER = gui.DisplayOrder
local icons = ReplicatedStorage:WaitForChild("UiIcons")

local STEPS = Config.Steps
-- each step's icon on the panel (UiIcons keys) and whether that art carries its own thin outline
local STEP_ICON: { [string]: { string | boolean } } = {
	Grab = { "hand", false }, Burn = { "fire", false }, Bag = { "bagUpgrade", true },
	Fill = { "cash2", true }, Burn2 = { "fire", false }, Upgrade = { "upgrade", false },
	Bucket = { "handTool", false }, BigGrab = { "cash2", true }, -- (A, 2026-12-10) the Bucket tutorial
}

-- ===== state =====
local function num(name: string): number
	local v = player:GetAttribute(name)
	return if typeof(v) == "number" then v else 0
end
local function inGame(): boolean
	return player:GetAttribute("InGame") == true and player:GetAttribute("InMenu") ~= true
		and player:GetAttribute("InCutscene") ~= true and player:GetAttribute("Eliminated") ~= true
end
-- ===== sounds (licensed, TutorialConfig.Sounds) =====
local sounds: { [string]: Sound } = {}
for name, def in Config.Sounds do
	local s = Instance.new("Sound")
	s.Name = "WH_Tutorial_" .. name
	s.SoundId = def.Id
	s.Volume = def.Volume
	local group = SoundService:FindFirstChild("SFX")
	if group and group:IsA("SoundGroup") then
		s.SoundGroup = group
	end
	s.Parent = SoundService
	sounds[name] = s
end
local function play(name: string)
	local s, def = sounds[name], Config.Sounds[name]
	if s and def then
		s.TimePosition = def.Start or 0
		s.PlaybackSpeed = Feedback.pitch() -- (Agent A, 2026-11-22: a fresh pitch 0.92-1.08 on every play)
		s:Play()
	end
end
-- (A, 2026-12-10) the PLAY button's arrow pulse: a soft pop for each arrow the light passes (TutorialConfig.Lobby.Play.Pop)
local popCfg: any = (Config :: any).Lobby and (Config :: any).Lobby.Play and (Config :: any).Lobby.Play.Pop
local popPool: { Sound } = {}
if popCfg then
	local group = SoundService:FindFirstChild("SFX")
	for i = 1, popCfg.Pool or 6 do
		local s = Instance.new("Sound")
		s.Name = "WH_Tutorial_Pop" .. i
		s.SoundId = popCfg.Ids[(i - 1) % #popCfg.Ids + 1]
		s.Volume = popCfg.Volume
		if group and group:IsA("SoundGroup") then
			s.SoundGroup = group
		end
		s.Parent = SoundService
		popPool[i] = s
	end
end
local popNext = 0
Guide.onPop = function(_n: number)
	if #popPool == 0 then
		return
	end
	popNext = popNext % #popPool + 1 -- (a pool: pops overlap, and the Ids take turns)
	local s = popPool[popNext]
	s.TimePosition = popCfg.Start or 0
	s.PlaybackSpeed = Feedback.pitch() -- a fresh pitch 0.92-1.08 on every pop
	s:Play()
end

-- ===== the panel =====
local skipUntil = 0
local shownStep = 0
local function hintFor(step: any): string
	local id = step.Id
	if id == "Grab" or id == "Fill" then
		if num("TutNeed") > 0 and num("TutCount") >= num("TutNeed") then
			if RACK_V2 and id == "Fill" then
				-- (B, 2026-12-18) RackV2: the Fill load sits in the bucket (TutorialSystem counts it to the old Pouch's size)
				return "Loaded up: take it to the BURN machine"
			end
			return Config.Hints.Full
		end
		if Guide.there("Mountain") then
			return Device.sentence({ key = Config.Hints.Aim, touch = Config.Hints.AimTouch, pad = Config.Hints.AimPad }, "Use")
		end
	elseif id == "Bag" or id == "Bucket" then
		if num("TutCount") < num("TutNeed") then
			return Config.Hints.Wait
		end
		if id == "Bucket" then -- (A, 2026-12-10)
			return Device.sentence({ key = Config.Hints.PromptTool, touch = Config.Hints.PromptToolTouch }, "Interact")
		end
		return Device.sentence({ key = Config.Hints.Prompt, touch = Config.Hints.PromptTouch }, "Interact")
	elseif id == "BigGrab" then -- (A, 2026-12-10) the jump: 22 a scoop
		if Guide.there("Mountain") then
			return Config.Hints.Bigger
		end
	elseif id == "Upgrade" then
		local wait = player:GetAttribute("TutWait")
		if wait == "Burning" then
			return Config.Hints.Wait
		elseif wait == "Short" then
			return string.format(Config.Hints.Short, math.max(1, num("TutNeed") - num("TutCount")))
		end
	end
	return ""
end
local function textFor(step: any): string
	return Device.sentence({ key = step.Text, touch = step.TextTouch, pad = step.TextGamepad }, "Upgrades")
end

local function refreshPanel()
	local n = num("TutStep")
	local step = STEPS[n]
	if not step then
		return
	end
	local ic = STEP_ICON[step.Id]
	local icon = if ic then icons:GetAttribute(ic[1] :: string) else nil
	local need = num("TutNeed")
	local countText: string? = nil
	if step.Count == "Tokens" then
		countText = string.format("%d/%d TOKENS", math.min(num("TutCount"), need), need)
	elseif step.Count == "Carry" then
		countText = string.format("%d/%d TO BURN", num("TutCount"), need)
	elseif step.Count == "Upgrades" then
		countText = string.format("%d/%d TOKENS", math.min(num("TutCount"), need), need)
	end
	M.setTutorial(gui, {
		step = n, steps = #STEPS, text = textFor(step), hint = hintFor(step),
		count = num("TutCount"), need = need, countText = countText,
		icon = if typeof(icon) == "string" then icon else nil, thin = ic and ic[2] == true,
		compact = Device.compact(), -- a phone: the thinner arrangement (user 2026-11-19)
	})
	if os.clock() >= skipUntil then
		skipLabel.Text = "SKIP"
	end
end

local function popPanel()
	local pop = stage:FindFirstChild("Pop")
	if pop and pop:IsA("UIScale") then
		pop.Scale = 0.85
		TweenService:Create(pop, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end
end

-- SKIP: the first press asks, a second press within SkipConfirm seconds skips
local remotes = ReplicatedStorage:WaitForChild("Remotes", math.huge)
local remote = remotes:WaitForChild("Tutorial", 30) :: RemoteEvent?
local function onSkip()
	if os.clock() < skipUntil then
		skipUntil = 0
		if remote then
			remote:FireServer("Skip")
		end
		Feedback.play("Good") -- (Agent A, 2026-11-22) the confirming press sounds
		return
	end
	skipUntil = os.clock() + Config.SkipConfirm
	skipLabel.Text = "SURE?"
	task.delay(Config.SkipConfirm + 0.05, function()
		if os.clock() >= skipUntil then
			skipLabel.Text = "SKIP"
		end
	end)
end
M.live(gui, { skip = onSkip })

local function fitScale(): number
	return Device.hudScale()
end

-- ===== showing it =====
local panelRoot = gui:WaitForChild("Root") :: Frame
;(Guide :: any).keepClear = panelRoot -- (A, 2026-12-20) a focus's caption never covers the mission panel
local function refresh()
	-- a small screen (a phone): the panel goes up into the top bar's free right end, so that the UPGRADES button and the
	-- touch pad under it stay clear
	-- (Agent A, 2026-11-24, HUD layout; user: the BURN THE VAULT bar goes and the quests take its place) the panel sits at
	-- the top centre, 16 px from the top on PC, 8 on a phone (the kit's fit reads HomePosition)
	local want = if Device.compact() then UDim2.new(0.5, 0, 0, 8) else UDim2.new(0.5, 0, 0, 16)
	if panelRoot.AnchorPoint ~= Vector2.new(0.5, 0) then
		panelRoot.AnchorPoint = Vector2.new(0.5, 0)
	end
	if panelRoot:GetAttribute("HomePosition") ~= want then
		panelRoot:SetAttribute("HomePosition", want)
	end
	panelRoot.Position = want
	local n = num("TutStep")
	local show = n > 0 and inGame()
	if n ~= shownStep then
		if n > shownStep and shownStep > 0 then
			play("Step")
			popPanel()
		end
		shownStep = n
		skipUntil = 0
	end
	if show then
		refreshPanel()
	end
	if done.Visible then
		gui.Enabled = true
		stage.Visible = false
	else
		stage.Visible = true
		gui.Enabled = show
	end
end
for _, name in { "TutStep", "TutCount", "TutNeed", "TutWait", "InGame", "InMenu", "InCutscene", "Eliminated", "Tool", "Tokens" } do
	player:GetAttributeChangedSignal(name):Connect(refresh)
end
Device.Changed:Connect(refresh)

-- (Agent A, 2026-11-22, user: "the player should spawn in front of the furnace facing the pile of cash, then when he has
-- to go somewhere (furnace or to buy tools or bags) the player camera has to pan or tween towards the objective facing it")
-- When a mission leads to another place, the camera turns to face it (TutorialConfig.Turn). It runs right after the
-- default camera's update and only sets the look, so the camera keeps following the player and the controls come back
-- at once. The first mission (the arrival: TutorialSystem stands the character in front of the furnace) faces the pile
-- at once. While the camera is not the player's own (a cutscene, the trip in), the turn waits.
local TURN_BIND = "WH_TutorialTurn"
local turnedFor = 0
local function lookPoint(step: any): Vector3?
	local t = step and Config.Targets[step.Target]
	if not t then
		return nil
	end
	return t.Look or (t.Goal + Vector3.new(0, 3, 0))
end
-- (A, 2026-12-22, same record; user: "la direzione della visuale del player ... più reattive a quando il player fa
-- un'azione") the smooth turn (Focus.Smooth.Turn): it eases in and out over a time that grows with the angle, in yaw and
-- pitch (never over the top), and each frame only adds its share to where the camera script put the view, so the player's
-- own input stays in it. Once they have turned it Yield degrees themselves it stops for good; a view already moving when
-- it is due is waited for. Reduced motion: at once, as before.
local function turnSmooth(point: Vector3 | (() -> Vector3), instant: boolean)
	local T = SM.Turn
	local skip = math.rad((Config.Turn and Config.Turn.Skip) or 12)
	local giveUp = os.clock() + 8
	local waitUntil: number? = nil
	local settle = 0
	local step, began = player:GetAttribute("TutStep"), os.clock()
	local u, seconds, own, rest = 0, 0, 0, 0
	local moving = false
	local last: Vector3? = nil -- the look this left behind on the last frame
	local function stop()
		RunService:UnbindFromRenderStep(TURN_BIND)
	end
	pcall(stop)
	RunService:BindToRenderStep(TURN_BIND, Enum.RenderPriority.Camera.Value + 1, function(delta: number)
		local dt = math.min(delta, 0.05)
		local now = os.clock()
		local c = workspace.CurrentCamera
		if not c or now > giveUp or now - began > 90 or player:GetAttribute("TutStep") ~= step or player:GetAttribute("InGame") ~= true then
			stop() -- (a turn left waiting never comes back in another mission or heist)
			return
		end
		if c.CameraType ~= Enum.CameraType.Custom or not inGame() then
			last, u, own = nil, 0, 0 -- not the player's camera now: wait
			giveUp, waitUntil, settle = now + 8, nil, if instant then now else now + T.Settle -- (however long: a rack viewer left open)
			return
		end
		if now < settle then
			return -- (whoever had the camera still holds the view: not the player turning it)
		end
		local pos, look = c.CFrame.Position, c.CFrame.LookVector
		local dir = (if typeof(point) == "function" then point() else point :: Vector3) - pos
		if dir.Magnitude < 0.5 then
			stop()
			return
		end
		local want = dir.Unit
		local yaw, pitch = math.atan2(-look.X, -look.Z), math.asin(math.clamp(look.Y, -1, 1))
		local dYaw = (math.atan2(-want.X, -want.Z) - yaw + math.pi) % (2 * math.pi) - math.pi
		local dPitch = math.asin(math.clamp(want.Y, -1, 1)) - pitch
		local moved = if last then math.deg(look:Angle(last)) else 0
		if u <= 0 then
			if look:Angle(want) <= skip then
				stop() -- already in view
				return
			end
			if instant or Feedback.reduced() then
				c.CFrame = CFrame.new(pos) * CFrame.fromEulerAnglesYXZ(pitch + dPitch, yaw + dYaw, 0)
				stop()
				return
			end
			if not last then
				last, waitUntil = look, waitUntil or now + T.WaitFor
				return -- (one frame, to see whether the player is turning the view now)
			end
			last = look
			if moved > T.Moving * delta then
				moving, rest = true, 0
			else
				rest += delta
			end
			if moving and rest < T.Rest then
				if now > (waitUntil :: number) then
					stop()
				end
				return
			end
			seconds = math.min(T.Max, T.Min + math.deg(look:Angle(want)) / T.Rate)
		else
			own = math.max(0, own + moved - T.Forgive * delta)
			if own > T.Yield then
				stop() -- the player turns it: theirs
				return
			end
		end
		local u1 = math.min(1, u + dt / seconds)
		local e0, e1 = u * u * (3 - 2 * u), u1 * u1 * (3 - 2 * u1)
		local share = if e0 >= 1 then 1 else (e1 - e0) / (1 - e0)
		local cf = CFrame.new(pos) * CFrame.fromEulerAnglesYXZ(pitch + dPitch * share, yaw + dYaw * share, 0)
		c.CFrame = cf
		last, u = cf.LookVector, u1
		if u1 >= 1 then
			stop()
		end
	end)
end
local function turnTo(point: Vector3, instant: boolean)
	if smoothNow() then -- (2026-12-22)
		turnSmooth(point, instant)
		return
	end
	local cfg = Config.Turn or {}
	local seconds = if instant or Feedback.reduced() then 0 else (cfg.Seconds or 0.7)
	local startRot: CFrame? = nil
	local t0 = 0
	local giveUp = os.clock() + 8
	pcall(function()
		RunService:UnbindFromRenderStep(TURN_BIND)
	end)
	RunService:BindToRenderStep(TURN_BIND, Enum.RenderPriority.Camera.Value + 1, function()
		local c = workspace.CurrentCamera
		if not c or os.clock() > giveUp then
			RunService:UnbindFromRenderStep(TURN_BIND)
			return
		end
		if c.CameraType ~= Enum.CameraType.Custom or not inGame() then
			startRot = nil -- not the player's camera yet: wait
			return
		end
		local pos = c.CFrame.Position
		local dir = point - pos
		if dir.Magnitude < 0.5 then
			RunService:UnbindFromRenderStep(TURN_BIND)
			return
		end
		if not startRot then
			local from = c.CFrame.LookVector
			if math.deg(math.acos(math.clamp(from:Dot(dir.Unit), -1, 1))) <= (cfg.Skip or 12) then
				RunService:UnbindFromRenderStep(TURN_BIND) -- already in view
				return
			end
			startRot = CFrame.lookAt(Vector3.zero, from)
			t0 = os.clock()
		end
		local a = if seconds <= 0 then 1 else math.clamp((os.clock() - t0) / seconds, 0, 1)
		local e = 1 - (1 - a) ^ 3 -- ease out
		c.CFrame = CFrame.new(pos) * (startRot :: CFrame):Lerp(CFrame.lookAt(Vector3.zero, dir.Unit), e)
		if a >= 1 then
			RunService:UnbindFromRenderStep(TURN_BIND)
		end
	end)
end
-- (Agent A, 2026-11-26, record A-2026-11-26-guide-camera-route; user: "quando non sei in una linea dritta dall'arrivare
-- all'obbiettivo ... la visuale non deve andare direttamente verso la montagna, che è dietro ad un muro ... ma deve essere
-- girata verso la strada che il player deve prendere, poi quando arriva ad un punto dove è visibile la visuale viene
-- direzionata verso la montagna"; the same for the weapon before a raid) The turn follows the guide's route
-- (TutorialGuide, PathfindingService): with the goal round a corner, the view first turns along the way to walk; once
-- the way to the goal is straight and clear, it turns to the goal, once. A goal straight ahead: to the goal at once.
local guideTurnId = 0
-- along the way, at about eye height and a little down, so the view does not dive at a corner on the floor nearby
local function wayLook(corner: Vector3): Vector3
	local c = workspace.CurrentCamera
	local from = if c then c.CFrame.Position else corner
	local flatDir = Vector3.new(corner.X - from.X, 0, corner.Z - from.Z)
	if flatDir.Magnitude < 0.1 then
		return corner
	end
	return from + flatDir.Unit * 12 + Vector3.new(0, -1.5, 0)
end
local function guideTurn(key: string, goalLook: Vector3, still: () -> boolean)
	guideTurnId += 1
	local id = guideTurnId
	task.spawn(function()
		-- the route may still be computing: wait for it a moment (none: the straight turn, as before)
		local corner: Vector3?, final = nil, false
		local readyBy = os.clock() + 2
		while os.clock() < readyBy do
			if id ~= guideTurnId or not still() then
				return
			end
			corner, final = Guide.way(key)
			if corner then
				break
			end
			task.wait(if smoothNow() then 0.03 else 0.1)
		end
		if final or not corner then
			turnTo(goalLook, false)
			return
		end
		if smoothNow() then
			local at = corner
			turnSmooth(function(): Vector3 -- (2026-12-22) from where the player is now, not from where the turn was asked
				at = Guide.way(key) or at
				return wayLook(at)
			end, false)
		else
			turnTo(wayLook(corner), false)
		end
		-- then to the goal, once the straight way to it is clear (not if the player got there another way)
		local stopAt = os.clock() + 90
		while os.clock() < stopAt do
			task.wait(if smoothNow() then 0.05 else 0.15)
			if id ~= guideTurnId or not still() or Guide.there(key) then
				return
			end
			local _, clearNow = Guide.way(key)
			if clearNow then
				turnTo(goalLook, false)
				return
			end
		end
	end)
end
-- (Agent A, 2026-12-10, record A-2026-12-10-tutorial-camera-play-button; user: "regoli la visuale in punti migliori chiave
-- durante il viaggio verso il tool e dal tool verso il pile di cash") a step with authored views (TutorialConfig.Views)
-- turns the camera at those key points instead of following the route: the first at the step's start, each later one
-- once the player reaches it (or, with Clear, once the goal is straight ahead); one turn at a time, ViewGap apart.
local function rootNow(): Vector3?
	local ch = player.Character
	local r = ch and ch:FindFirstChild("HumanoidRootPart")
	return if r and r:IsA("BasePart") then r.Position else nil
end
local function viewTurn(key: string, views: { any }, goalLook: Vector3, still: () -> boolean)
	guideTurnId += 1 -- (one turner at a time: a route turn still waiting stops)
	local id = guideTurnId
	task.spawn(function()
		local fired, nextAt = 0, 0
		local stopAt = os.clock() + 120
		local gap = (if smoothNow() then SM.Turn.Max else ((Config.Turn and Config.Turn.Seconds) or 0.5)) + ((Config :: any).ViewGap or 0.5)
		while os.clock() < stopAt and fired < #views do
			if id ~= guideTurnId or not still() or Guide.there(key) then
				return
			end
			local pos = rootNow()
			if pos and os.clock() >= nextAt then
				-- the farthest view along the walk that is due wins (one the player skipped is not turned to)
				local due = 0
				for i = #views, fired + 1, -1 do
					local v = views[i]
					local ok = v.Near == nil and v.Clear == nil
					if not ok and v.Near then
						ok = Vector2.new(pos.X - v.Near.X, pos.Z - v.Near.Z).Magnitude <= (v.Radius or 5)
					end
					if not ok and v.Clear then
						local _, clearNow = Guide.way(key)
						ok = clearNow
					end
					if ok then
						due = i
						break
					end
				end
				if due > 0 then
					fired = due
					turnTo(views[due].Look or goalLook, false)
					nextAt = os.clock() + gap
				end
			end
			task.wait(if smoothNow() then 0.05 else 0.1)
		end
	end)
end
local function checkTurn()
	local n = num("TutStep")
	if n <= 0 then
		turnedFor = 0
		return
	end
	if n == turnedFor or not inGame() then
		return
	end
	turnedFor = n
	local p = lookPoint(STEPS[n])
	if not p then
		return
	end
	if n == 1 then
		turnTo(p, true)
		return
	end
	-- (user 2026-11-22) about a second after the moment (the hands filled, a bag bought), so the player sees it first; then
	-- the turn itself takes about half a second (TutorialConfig.Turn)
	-- (2026-12-22, the smooth focus; user: "più reattive a quando il player fa un'azione") at once, not a second later
	local delay = if smoothNow() then SM.Turn.Delay else ((Config.Turn and Config.Turn.Delay) or 0)
	local key = STEPS[n].Target
	task.delay(delay, function()
		-- (2026-12-10) not while the upgrade window is open: after BIGGER BUCKET it closes itself (TutorialConfig.UpgradeClose),
		-- and the kit's close holds the view a moment (FolkStudUI holdView)
		local upg = playerGui:FindFirstChild("FolkUpgrade")
		if upg and upg:IsA("ScreenGui") and upg.Enabled then
			local giveUp = os.clock() + 3
			while upg.Enabled and os.clock() < giveUp do
				task.wait(if smoothNow() then 0.03 else 0.1)
			end
			task.wait(if smoothNow() then 0.2 else 0.3) -- (FolkStudUI holds the view 0.15 s after a close)
		end
		if num("TutStep") == n and inGame() then
			local function still(): boolean
				return num("TutStep") == n and player:GetAttribute("InGame") == true
			end
			local views = (Config :: any).Views and (Config :: any).Views[STEPS[n].Id]
			if views then
				viewTurn(key, views, p, still)
			else
				guideTurn(key, p, still)
			end
		end
	end)
end
for _, name in { "TutStep", "InGame", "InMenu", "InCutscene", "Eliminated" } do
	player:GetAttributeChangedSignal(name):Connect(function()
		task.defer(checkTurn)
	end)
end
-- (Agent A, 2026-12-10, record A-2026-12-10-tutorial-camera-play-button; user: "visto che ce un altra quest dopo aver maxato
-- il bucket, chiudi l upgrade ui da solo") BIGGER BUCKET bought (the Upgrade mission done, BigGrab next): the upgrade window
-- closes by itself a moment later, through the kit's own close (TutorialConfig.UpgradeClose seconds)
-- (A, 2026-12-12) the mountain's outline: a take (BagSpace up) since this mission started ends it, and after the
-- last mission the first take does (afterTut; takes in the first AFTER_GRACE seconds still belong to the last scoop)
local olTaken = false
local afterTut = false
local afterFrom = 0
local AFTER_GRACE = 1.5
local lastSpace = num("BagSpace")
player:GetAttributeChangedSignal("BagSpace"):Connect(function()
	local space = num("BagSpace")
	if space > lastSpace then
		olTaken = true
		if os.clock() >= afterFrom then
			afterTut = false
		end
	end
	lastSpace = space
end)
player:GetAttributeChangedSignal("InGame"):Connect(function()
	if player:GetAttribute("InGame") ~= true then
		afterTut = false
	end
end)

local stepIdNow: string? = if STEPS[num("TutStep")] then STEPS[num("TutStep")].Id else nil
player:GetAttributeChangedSignal("TutStep"):Connect(function()
	local n = num("TutStep")
	local id = if STEPS[n] then STEPS[n].Id else nil
	local was = stepIdNow
	stepIdNow = id
	olTaken = false -- (A, 2026-12-12) a new mission: its way to the mountain shows again
	if was == "Upgrade" and id == "BigGrab" then
		task.delay(if smoothNow() then SM.UpgradeClose else ((Config :: any).UpgradeClose or 0.7), function()
			local upg = playerGui:FindFirstChild("FolkUpgrade")
			if num("TutStep") == n and upg and upg:IsA("ScreenGui") and upg.Enabled then
				M.show(upg, false)
			end
		end)
	end
end)

-- (A, 2026-12-12, record A-2026-12-12-firstjoin-daily-outlines-buy-quest; user: a message that tells the player to keep
-- playing, "prova a fargli qualcosa come credi meglio") KEEP LOOTING!: right after TUTORIAL COMPLETE the same banner gets
-- TutorialConfig.KeepLooting's texts and icon and pops in again: the title beats like a heart, rocks, and a light sweeps
-- across it, the line under it types itself in, the icon bobs and rocks (Reduce effects: still). Then it pops out and
-- the banner gets its own texts back.
local KL = (Config :: any).KeepLooting
local doneHolder = done:WaitForChild("Holder") :: Frame
local klTitle = doneHolder:WaitForChild("Title") :: TextLabel
local klDrop = doneHolder:WaitForChild("TitleDrop") :: TextLabel
local klSub = doneHolder:WaitForChild("Sub") :: TextLabel
local klIcon = doneHolder:WaitForChild("Icon") :: Frame
local klBase = { Title = klTitle.Text, Sub = klSub.Text, Color = klTitle.TextColor3, IconAt = klIcon.Position }
local klImages: { [ImageLabel]: string } = {}
for _, im in klIcon:GetChildren() do
	if im:IsA("ImageLabel") then
		klImages[im] = im.Image
	end
end
local function klScale(label: TextLabel): UIScale
	local sc = Instance.new("UIScale")
	sc.Name = "WH_KeepBeat"
	sc.Parent = label
	return sc
end
local klBeatTitle, klBeatDrop = klScale(klTitle), klScale(klDrop)
local klShine = Instance.new("UIGradient")
klShine.Name = "WH_KeepShine"
klShine.Rotation = 18
klShine.Enabled = false
klShine.Color = ColorSequence.new({
	ColorSequenceKeypoint.new(0, klBase.Color), ColorSequenceKeypoint.new(0.4, klBase.Color),
	ColorSequenceKeypoint.new(0.5, Color3.new(1, 1, 1)), ColorSequenceKeypoint.new(0.6, klBase.Color),
	ColorSequenceKeypoint.new(1, klBase.Color),
})
klShine.Parent = klTitle
local function klSet(on: boolean)
	local title = if on then KL.Title else klBase.Title
	klTitle.Text = title
	klDrop.Text = title
	klSub.Text = if on then KL.Sub else klBase.Sub
	klSub.MaxVisibleGraphemes = -1
	klTitle.TextColor3 = if on then Color3.new(1, 1, 1) else klBase.Color -- the gradient gives the colour and the sweep
	klShine.Enabled = on
	klTitle.Rotation, klDrop.Rotation = 0, 0
	klBeatTitle.Scale, klBeatDrop.Scale = 1, 1
	klIcon.Position = klBase.IconAt
	local art = if on then icons:GetAttribute(KL.Icon) else nil
	for im, base in klImages do
		im.Image = if typeof(art) == "string" then art else base
		im.Rotation = 0
	end
end
local function keepLooting(pop: UIScale?)
	klSet(true)
	if pop then
		pop.Scale = 0.4
		TweenService:Create(pop, TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end
	play("Step")
	local start = os.clock()
	local subLen = utf8.len(KL.Sub) or #KL.Sub
	local conn = RunService.RenderStepped:Connect(function()
		local e = os.clock() - start
		if player:GetAttribute("ReduceEffects") == true then
			-- (independent review 2026-12-12) still and clean: the sweep's light band off the text, no beat, rock or bob
			klSub.MaxVisibleGraphemes = -1
			klShine.Offset = Vector2.new(1.1, 0)
			klBeatTitle.Scale, klBeatDrop.Scale = 1, 1
			klTitle.Rotation, klDrop.Rotation = 0, 0
			klIcon.Position = klBase.IconAt
			for im in klImages do
				im.Rotation = 0
			end
			return
		end
		local ph = (e % 0.9) / 0.9 -- a heartbeat: two quick beats a cycle
		local beat = math.max(0, math.sin(ph * math.pi * 4)) ^ 2 * (if ph < 0.5 then 0.07 else 0.035)
		klBeatTitle.Scale, klBeatDrop.Scale = 1 + beat, 1 + beat
		local rock = math.sin(e * 3.2) * 3
		klTitle.Rotation, klDrop.Rotation = rock, rock
		klShine.Offset = Vector2.new(-1.1 + 2.2 * math.min(1, (e % 1.8) / 1.1), 0) -- the light sweep, then a rest
		local shown = math.floor((e - 0.3) / 0.7 * subLen)
		klSub.MaxVisibleGraphemes = if shown >= subLen then -1 else math.max(0, shown)
		klIcon.Position = klBase.IconAt + UDim2.fromOffset(0, math.sin(e * 4) * 6)
		local tilt = math.sin(e * 2.6) * 8
		for im in klImages do
			im.Rotation = tilt
		end
	end)
	task.wait(KL.Seconds)
	if pop then
		local tw = TweenService:Create(pop, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.In), { Scale = 0 })
		tw:Play()
		tw.Completed:Wait()
	end
	conn:Disconnect()
	klSet(false)
end

-- the banner (only after the last mission, not after SKIP)
local subGrown = false -- (B, 2026-12-19, phone UI) the line under the title was grown for a phone
local function showDone()
	-- (A, 2026-12-15, record A-2026-12-15-popup-pacing) TUTORIAL COMPLETE and KEEP LOOTING! stay alone on screen: every
	-- automatic pop-up and earned-thing notice waits for them (Shared/PromptGate)
	(require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PromptGate")) :: any).quietFor(
		(tonumber(Config.Done.Seconds) or 4) + 0.3 + (if KL then (tonumber(KL.Seconds) or 5) + 0.6 else 0))
	local holder = done:FindFirstChild("Holder")
	local pop = holder and holder:FindFirstChild("Pop")
	local fit = done:FindFirstChild("Fit")
	if fit and fit:IsA("UIScale") then
		fit.Scale = fitScale()
		-- (B, 2026-12-19, phone UI) a phone: TUTORIAL COMPLETE at 3/4 of the HUD's scale (441 x 151 px of a 780 x 360 screen);
		-- the line under the title keeps 11 px on screen
		if Device.compact() then
			fit.Scale *= 0.75
			local ss = math.max(24, math.ceil(11 / fit.Scale))
			klSub.TextSize = ss
			klSub.Size = UDim2.fromOffset(0, math.ceil(ss * 1.3))
			subGrown = true
		elseif subGrown then -- (B, 2026-12-19, phone UI) back to the design's 24 (a PC window that was short)
			klSub.TextSize = 24
			klSub.Size = UDim2.fromOffset(0, 31)
			subGrown = false
		end
	end
	done.Visible = true
	gui.DisplayOrder = 62 -- over an open window (the last mission ends in the upgrade window) and the spotlight
	play("Done")
	if pop and pop:IsA("UIScale") then
		pop.Scale = 0.4
		TweenService:Create(pop, TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end
	refresh()
	task.delay(Config.Done.Seconds, function()
		if pop and pop:IsA("UIScale") then
			local tw = TweenService:Create(pop, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.In), { Scale = 0 })
			tw:Play()
			tw.Completed:Wait()
		end
		if KL and inGame() then -- (A, 2026-12-12) then KEEP LOOTING!
			keepLooting(if pop and pop:IsA("UIScale") then pop else nil)
		end
		done.Visible = false
		gui.DisplayOrder = PANEL_ORDER
		refresh()
	end)
end
if remote then
	remote.OnClientEvent:Connect(function(what: unknown)
		if what == "Done" then
			afterTut = true -- (A, 2026-12-12) the mountain's outline until the first take
			afterFrom = os.clock() + AFTER_GRACE
			showDone()
		end
	end)
end

-- (A, 2026-12-16, record A-2026-12-16-fix-intro-ftue; readiness audit S0) the cash under the crosshair is within the grab's
-- reach (MountainGrab's TOO FAR rule: the GrabRange attribute + 1 from the head); looking away, the mission's spot counts
local reachParams = RaycastParams.new()
reachParams.FilterType = Enum.RaycastFilterType.Include
local reachMountain: Instance? = nil
local reachOverlap = OverlapParams.new() -- (B, 2026-12-19, phone UI) the pile's parts around the root
reachOverlap.FilterType = Enum.RaycastFilterType.Include
-- (B, 2026-12-19, phone UI) two answers: in reach, and the crosshair on cash in reach
-- (A, 2026-12-22, the smooth focus) the bills the tool in hand can take from here, as the grab itself has it (MountainGrab's
-- findTarget: the piece's middle within GrabRange of the head, no heavier than the tool lifts)
local reachEco = require(Shared:WaitForChild("Economy")) :: any
local function takeable(): ((p: BasePart) -> boolean)?
	local char = player.Character
	local head = char and char:FindFirstChild("Head")
	if not (head and head:IsA("BasePart")) then
		return nil
	end
	local eye = head.Position
	local v, tool = player:GetAttribute("GrabRange"), player:GetAttribute("Tool")
	local reach = if typeof(v) == "number" then v else ((LoopConfig :: any).GrabRange or 8)
	local lift = reachEco.ToolLift(if typeof(tool) == "string" then tool else "Hand")
	return function(p: BasePart): boolean
		return p:GetAttribute("Grabbable") == true and (p.Position - eye).Magnitude <= reach and reachEco.LiftOfPart(p) <= lift
	end
end
;(Guide :: any).takeable = takeable
local reachHit: Vector3? = nil -- (A, 2026-12-20) where the reach was found (the focus: the bills round it glow)
local function cashInReachNow(): (boolean, boolean)
	reachHit = nil
	local char = player.Character
	local head = char and char:FindFirstChild("Head")
	local cam = workspace.CurrentCamera
	local casino = workspace:FindFirstChild("Casino")
	local vault = casino and casino:FindFirstChild("Vault")
	local mountain = vault and vault:FindFirstChild("Mountain")
	if not (char and head and head:IsA("BasePart") and cam and mountain) then
		return false, false -- (B, 2026-12-19, phone UI) two answers
	end
	if reachMountain ~= mountain then -- the filter is set once per mountain, not every frame
		reachMountain = mountain
		reachParams.FilterDescendantsInstances = { mountain }
		reachOverlap.FilterDescendantsInstances = { mountain } -- (B, 2026-12-19, phone UI)
	end
	local v = player:GetAttribute("GrabRange")
	local reach = if typeof(v) == "number" then v else ((LoopConfig :: any).GrabRange or 8)
	local vp = cam.ViewportSize
	local ray = cam:ViewportPointToRay(vp.X / 2, vp.Y / 2)
	local hit = workspace:Raycast(ray.Origin, ray.Direction.Unit * 90, reachParams)
	if smoothNow() then
		-- (2026-12-22) only what a click would take: a bill within 2.5 studs of the crosshair's point; else the nearest one before
		-- the feet, on every device (standing in the cash with the crosshair far up the pile read WALK TO THE CASH)
		local take = takeable()
		local r = char:FindFirstChild("HumanoidRootPart")
		if not take then
			return false, false
		end
		if hit and (hit.Position - head.Position).Magnitude <= reach + 2 then
			for _, p in workspace:GetPartBoundsInRadius(hit.Position, 2.5, reachOverlap) do
				if take(p) then
					reachHit = hit.Position
					return true, true
				end
			end
		end
		local atGoal = false
		if r and r:IsA("BasePart") then
			local ahead = Vector3.new(cam.CFrame.LookVector.X, 0, cam.CFrame.LookVector.Z)
			local from = r.Position + (if ahead.Magnitude > 0.05 then ahead.Unit * 3.5 else Vector3.zero)
			local best = math.huge
			for _, p in workspace:GetPartBoundsInRadius(from, 4, reachOverlap) do
				local d = (p.Position - from).Magnitude
				if d < best and take(p) then
					best, reachHit = d, p.Position
				end
			end
			if not reachHit then -- (looking away from the cash) anywhere round the player
				for _, p in workspace:GetPartBoundsInRadius(r.Position, reach, reachOverlap) do
					if take(p) then
						reachHit = p.Position
						break
					end
				end
			end
			local goal = (Config.Targets :: any).Mountain.Goal :: Vector3
			atGoal = Vector2.new(r.Position.X - goal.X, r.Position.Z - goal.Z).Magnitude <= 3
		end
		return reachHit ~= nil or atGoal, false
	end
	if hit and (hit.Position - head.Position).Magnitude <= reach + 1 then -- (B, 2026-12-19, phone UI) was: any hit decided
		reachHit = hit.Position
		return true, true
	end
	-- (B, 2026-12-19, phone UI) the HumanoidRootPart within the grab's reach (+1) of a grabbable part of the pile counts too:
	-- standing on the cash with the crosshair over it read WALK TO THE CASH (a phone takes from a cone below the crosshair)
	local root = char:FindFirstChild("HumanoidRootPart")
	-- (B, 2026-12-19, phone UI, review) touch only: a PC / gamepad grab takes at the crosshair (12-degree cone), so there
	-- "CLICK THE CASH!" with the crosshair past the reach led to TOO FAR (readiness S0): it keeps the 12-16 rule
	if root and root:IsA("BasePart") and Device.input() == "touch" then -- (B, 2026-12-19, phone UI, review)
		for _, p in workspace:GetPartBoundsInRadius(root.Position, reach + 1, reachOverlap) do
			if p:GetAttribute("Grabbable") == true and (p.Position - root.Position).Magnitude <= reach + 1 then
				reachHit = p.Position
				return true, false
			end
		end
	end
	if hit then -- (B, 2026-12-19, phone UI) on cash past reach, nothing in reach around the root
		return false, false
	end
	local goal = (Config.Targets :: any).Mountain.Goal :: Vector3
	return root ~= nil and root:IsA("BasePart") and (Vector3.new(root.Position.X, 0, root.Position.Z) - Vector3.new(goal.X, 0, goal.Z)).Magnitude <= 3, false
end
-- (B, 2026-12-19, phone UI) the answers at most 10 times a second (the guide asks every frame)
local reachAt, reachIn, reachAim = -math.huge, false, false
local function cashInReach(): (boolean, boolean)
	local now = os.clock()
	if now - reachAt >= 0.1 then
		reachAt = now
		reachIn, reachAim = cashInReachNow()
	end
	return reachIn, reachAim
end

-- ===== the focus (A, 2026-12-20, record A-2026-12-20-tutorial-dim-clues) =====
-- User 2026-12-20: the rest of the screen dimmed, with a short clue, on every crucial move and action of the tutorial,
-- above all buying the tool; then "dove puoi evidenzia anche gli obbiettivi come burn machine, il tool, tasti e banconote
-- nel pile" (TutorialGuide's focus; TutorialConfig.Focus). What stays lit is read from the objects, never from fixed
-- coordinates (the map may move): on a walk the target (the burn machine, the TOOLS pad's item, the cash pile's front),
-- or the way's next corner while the target is round it; buying the Cash Bucket, the pad's prompt card (VIEW), then the
-- rack viewer's BUY, both with the upgrade step's ring; the first grabs and the first scoop of the Fill and BigGrab
-- missions, the crosshair with the cue under it, and the bills in reach glow. Nothing while the tokens are still coming,
-- and never once the player is there. The targets' own highlights (the machine and dais, the pad) glow in the lit part.
local FC: any = (Config :: any).Focus
local fz: any = { rows = {}, litAt = -math.huge, pileAt = -math.huge, shown = {}, burnList = {} }
ProximityPromptService.PromptShown:Connect(function(p: ProximityPrompt)
	fz.shown[p] = true
end)
ProximityPromptService.PromptHidden:Connect(function(p: ProximityPrompt)
	fz.shown[p] = nil
end)
local function inCasino(path: string): Instance?
	local at: Instance? = workspace:FindFirstChild("Casino")
	for _, name in string.split(path, ".") do
		at = if at then at:FindFirstChild(name) else nil
	end
	return at
end
local function focusRow(key: string): any -- one table per key, reused
	local f = fz.rows[key]
	if not f then
		f = { key = key }
		fz.rows[key] = f
	end
	f.parts, f.point, f.box, f.gui, f.center, f.caption, f.hand, f.block, f.cash, f.side = nil, nil, nil, nil, nil, nil, nil, nil, nil, nil
	f.corner = nil
	return f
end
-- the objects, looked up again every second; the pile's front every PileEvery s (its box walks 15-21k pieces)
local function refreshLit(pileToo: boolean)
	local now = os.clock()
	if now - fz.litAt < 1 and not (pileToo and fz.pileFront == nil) then -- (the pile's front at once the first time)
		return
	end
	fz.litAt = now
	local L = FC.Lit
	fz.burn = inCasino(L.Burn)
	local spot = inCasino(L.BucketSpot)
	fz.spot = if spot and spot:IsA("Attachment") then spot else nil
	fz.prompt = if spot then (spot:FindFirstChildOfClass("ProximityPrompt") or (spot.Parent and spot.Parent:FindFirstChildWhichIsA("ProximityPrompt", true))) else nil
	local pile = if pileToo then inCasino(L.Pile) else nil
	if pile and pile:IsA("Model") and (pile ~= fz.pileOf or now - fz.pileAt > FC.PileEvery) then
		fz.pileOf, fz.pileAt = pile, now
		local cf, size = pile:GetBoundingBox()
		local door = inCasino(L.Door)
		local fl = inCasino(L.Floor)
		local x = cf.Position.X
		local z = cf.Position.Z + size.Z / 2 - L.PileIn -- the front face, a little in
		if door and door:IsA("Model") then
			local dp = door:GetPivot().Position
			x = dp.X -- the pile's front as seen through the door
			z = math.min(z, dp.Z - L.PileIn)
		end
		-- (the pile's box has no true bottom: the vault's floor is its floor)
		local floor = if fl and fl:IsA("BasePart") then fl.Position.Y + fl.Size.Y / 2 else cf.Position.Y - size.Y / 2
		fz.pileFront = Vector3.new(x, floor + L.PileBox.Y / 2, z - L.PileBox.Z / 2)
	end
end
-- the pad's card (RackV2's RackPromptCard), while a rack prompt shows, and its VIEW button
local function promptCard(): (GuiObject?, GuiObject?)
	local g = playerGui:FindFirstChild("RackPromptCard")
	local card = g and g:FindFirstChild("Card")
	if g and g:IsA("ScreenGui") and g.Enabled and card and card:IsA("GuiObject") and card.Visible and card.AbsoluteSize.X > 0 then
		local act = card:FindFirstChild("Action")
		return card, if act and act:IsA("GuiObject") and act.Visible then act else nil
	end
	return nil, nil
end
-- the rack viewer's BUY, while the item in view is the tutorial's tool
local function rackBuy(): GuiObject?
	local rv = playerGui:FindFirstChild("WH_RackViewer")
	if not (rv and rv:IsA("ScreenGui") and rv.Enabled and player:GetAttribute("InRackView") == true) then
		return nil
	end
	if fz.rv ~= rv or not (fz.stage and fz.stage.Parent) then
		fz.rv, fz.stage = rv, rv:FindFirstChild("Stage", true)
	end
	local stage = fz.stage
	local main = stage and stage:FindFirstChild("Main")
	local head = stage and stage:FindFirstChild("Header")
	local nameLabel = head and head:FindFirstChild("Name")
	if not (main and main:IsA("GuiObject") and main.Visible) then
		return nil
	end
	if nameLabel and nameLabel:IsA("TextLabel") and (string.upper(nameLabel.Text):gsub("[^%w]", "")) ~= string.upper(Config.Tool) then
		return nil -- browsed to another item
	end
	return main
end
-- (A, 2026-12-22) and its X (the smooth focus)
local function rackClose(): GuiObject?
	local rv = playerGui:FindFirstChild("WH_RackViewer")
	local x: any = rv
	for _, name in { "Root", "Visuals", "Close", "Close" } do
		x = x and x:FindFirstChild(name)
	end
	return if x and x:IsA("GuiObject") and x.Visible and rv and rv:IsA("ScreenGui") and rv.Enabled then x else nil
end
local function focusCaption(key: string): string
	local T = FC.Text
	return Device.sentence({ key = T[key], touch = T[key .. "Touch"], pad = T[key .. "Pad"] }, "Interact")
end
-- a walk to a target: the target lit, or the way's next corner while the target is round a corner
local function walkFocus(key: string, text: string): any?
	if Guide.there(key) then
		return nil
	end
	local f = focusRow("Walk" .. key)
	f.caption = text
	local corner, straight = Guide.way(key)
	local tg = (Config.Targets :: any)[key]
	local goal: Vector3? = if tg then tg.Goal else nil
	local round = corner ~= nil and not straight and goal ~= nil and Vector2.new(corner.X - goal.X, corner.Z - goal.Z).Magnitude > FC.CornerFar
	if smoothNow() then
		-- (2026-12-22) the route takes a moment: the hole waits for it where it is, then goes to the right place at once; and
		-- "round a corner" must hold for a moment, so it does not swing back and forth on the edge of a sight line
		local now = os.clock()
		if fz.walkKey ~= key or now - fz.walkSeen > 0.5 then
			fz.walkKey, fz.walkAt, fz.round = key, now, nil
		end
		fz.walkSeen = now
		if corner == nil and fz.round == nil and now - fz.walkAt < SM.RouteWait then
			return nil
		end
		if fz.round == nil or round == fz.round then
			fz.round, fz.roundAt = round, now
		elseif now - fz.roundAt >= SM.Steady then
			fz.round, fz.roundAt = round, now
		end
		if round then
			fz.corner = corner
		elseif fz.round then
			corner = fz.corner
		end
		round = fz.round and corner ~= nil
		-- a corner at the player's feet fills the screen (no dark at all until they walked on): the way ahead of it, or the goal
		local at = rootNow()
		if round and corner and at and Vector2.new(corner.X - at.X, corner.Z - at.Z).Magnitude < SM.CornerNear then
			local ahead, leg = Guide.ahead(key, SM.CornerNear)
			if ahead then
				f.point, f.box, f.corner = ahead, FC.CornerBox, leg -- (leg: the hole glides only when the leg changes)
				return f
			end
			round = false
		end
	end
	if round and corner then
		f.point, f.box, f.corner = corner, FC.CornerBox, corner
		return f
	end
	if key == "Burn" then
		if not fz.burn then
			return nil
		end
		fz.burnList[1] = fz.burn
		f.parts = fz.burnList
	elseif key == "BucketPad" then
		if not fz.spot then
			return nil
		end
		f.point, f.box = fz.spot.WorldPosition, FC.ItemBox
	elseif key == "Mountain" then
		if not fz.pileFront then
			return nil
		end
		f.point, f.box = fz.pileFront, FC.Lit.PileBox
	else
		return nil
	end
	return f
end
local function focusFor(step: any, v: Guide.View): any?
	if not FC or FC.Enabled ~= true or v.spot or not inGame() then
		return nil
	end
	local id = step.Id
	-- (A, 2026-12-22) the mission in which the open rack viewer was opened
	fz.rackStep = if player:GetAttribute("InRackView") == true then (fz.rackStep or id) else nil
	refreshLit(v.target == "Mountain")
	-- buying the tool (the user's first ask): the pad's card, then BUY in the rack viewer
	if id == "Bucket" then
		if num("TutCount") < num("TutNeed") then
			-- the tokens are still coming (the burn): (2026-12-22) the way to the bucket at once, they arrive on the walk
			return if smoothNow() and player:GetAttribute("InRackView") ~= true then walkFocus("BucketPad", FC.Text.Bucket) else nil
		end
		local buy = rackBuy()
		if buy then
			local f = focusRow("Buy")
			f.gui, f.hand, f.block, f.caption, f.side = buy, true, true, FC.Text.Buy, "left"
			return f
		end
		if player:GetAttribute("InRackView") == true then
			return nil
		end
		local card, act = promptCard()
		if card and fz.prompt and fz.shown[fz.prompt] then
			local f = focusRow("Card")
			f.gui, f.caption = card, focusCaption("Prompt")
			if Device.input() == "touch" and act then
				f.gui, f.hand = act, true -- (the hand taps VIEW on a phone)
			end
			return f
		end
		return walkFocus("BucketPad", FC.Text.Bucket)
	end
	-- (A, 2026-12-22) the tool is bought and the viewer still open: its X (nothing said to close it)
	if fz.rackStep == "Bucket" and smoothNow() then
		local x = rackClose()
		if not x then
			return nil
		end
		local f = focusRow("Close")
		f.gui, f.hand, f.caption, f.side = x, true, SM.Close, "left"
		return f
	end
	-- the first grabs and the first scoop: the crosshair, with the cue under it, and the bills in reach glowing
	local C = Config.Cues :: any
	if v.cue and v.cue ~= C.Walk then
		local f = focusRow("Center")
		f.center = v.cue ~= (C.LookDown or "LOOK DOWN AT THE CASH")
		f.cash = reachHit
		return f
	end
	if v.target == "Burn" then
		return walkFocus("Burn", FC.Text.Burn)
	elseif v.target == "Mountain" and not olTaken then
		return walkFocus("Mountain", if id == "Grab" then FC.Text.Mountain else FC.Text.Back)
	end
	return nil
end

-- ===== the guide =====
local view: Guide.View = {}
local function guideView(step: any): Guide.View
	view.target, view.spot, view.cue, view.openCaption = nil, nil, nil, nil
	view.focus = nil -- (A, 2026-12-20) the focus
	view.cash = nil
	if step.Target == "Upgrades" then
		local wait = player:GetAttribute("TutWait")
		-- (2026-12-22, the smooth focus) the burn that led here reads Short for a moment, before its tokens: not the way back yet
		local hold = false
		if wait == "Short" and smoothNow() then
			fz.shortAt = fz.shortAt or os.clock()
			hold = os.clock() - fz.shortAt < 1
		else
			fz.shortAt = nil
		end
		if hold then
			return view
		end
		if wait == "Short" then
			-- the tokens went elsewhere: back to the cash (or to the machine with what is carried)
			view.target = if num("BagSpace") > 0 then "Burn" else "Mountain"
			view.focus = focusFor(step, view) -- (A, 2026-12-20) the walk back, dimmed round its target
		elseif wait ~= "Burning" then
			view.spot = true
			view.openCaption = Device.sentence({ key = Config.Spot.Open, touch = Config.Spot.OpenTouch }, "Upgrades")
		end
		return view
	end
	view.target = step.Target
	-- the first grabs: what to do, right under the crosshair. (A, 2026-12-16, record A-2026-12-16-fix-intro-ftue; readiness
	-- audit S0) "CLICK THE CASH!" only with the cash in reach: it showed from the vault's edge, 15 studs out, and a click there
	-- said TOO FAR under it. Out of reach: "WALK TO THE CASH" (the arrow leads)
	if step.Id == "Grab" and num("TutCount") < math.min(Config.Cues.GrabCount, num("TutNeed")) then
		local inReach, aimed = cashInReach() -- (B, 2026-12-19, phone UI)
		if inReach and not aimed and (Device.input() == "touch" or smoothNow()) then
			-- (B, 2026-12-19, phone UI) touch: in reach with the crosshair past the cash (on the far pile or away from it); the
			-- grab takes from a cone below the crosshair, so: look down. A PC keeps its texts. (B, 2026-12-19, phone UI) "LOOK DOWN
			-- AT THE CASH": right for a tap and a held grab alike (GrabTouch says TAP THE CASH!; "AND HOLD" said otherwise)
			view.cue = (Config.Cues :: any).LookDown or "LOOK DOWN AT THE CASH"
		elseif inReach then
			view.cue = Device.sentence({ key = Config.Cues.Grab, touch = Config.Cues.GrabTouch, pad = Config.Cues.GrabPad }, "Use")
		else
			view.cue = (Config.Cues :: any).Walk
		end
	end
	-- (A, 2026-12-20, record A-2026-12-20-tutorial-dim-clues) the first scoop of the Fill and BigGrab missions: what to do,
	-- under the crosshair, once the cash is in reach (as the first grabs; until that mission's first take)
	if (step.Id == "Fill" or step.Id == "BigGrab") and not olTaken and FC and FC.Enabled == true then
		local inReach, aimed = cashInReach()
		local C = Config.Cues :: any
		if inReach and not aimed and (Device.input() == "touch" or smoothNow()) then
			view.cue = C.LookDown or "LOOK DOWN AT THE CASH"
		elseif inReach then
			view.cue = Device.sentence({ key = C.Scoop, touch = C.ScoopTouch, pad = C.ScoopPad }, "Use")
		end
	end
	view.focus = focusFor(step, view)
	-- (A, 2026-12-22; user: "una sorta di outline sui soldi quando dice di raccoglierli") the bills in reach, all mission long
	if (step.Id == "Grab" or step.Id == "Fill" or step.Id == "BigGrab") and smoothNow() then
		local inReach, aimed = cashInReach()
		view.cash = if inReach then reachHit else nil
		-- (the texts end after the first takes, and a crosshair past the cash then only gave TOO FAR)
		local now, bag = os.clock(), num("BagSpace")
		if aimed or not inReach or bag ~= fz.bag then
			fz.bag, fz.missAt = bag, now
		elseif not view.cue and now - (fz.missAt or now) > SM.Again then
			view.cue = (Config.Cues :: any).LookDown or "LOOK DOWN AT THE CASH"
		end
	end
	-- (same record) the walk's caption says it: no second line under the crosshair while the focus shows
	if view.focus and view.cue == (Config.Cues :: any).Walk and (Guide :: any).focusOn then
		view.cue = nil
	end
	return view
end

-- ===== the lobby guide (Agent A, 2026-11-21, record A-2026-11-21-first-time-path) =====
-- User: "Guida in lobby", "Tutti, fino al primo pad". At every lobby entry the guide leads every player to a heist pad
-- (the nearest one with room), with TutorialConfig.Lobby.Cue under the crosshair if set, until the player has stood on a pad.
-- Local only: the pads are registered as guide targets here; LobbyService's pads and their logic are untouched.
local LobbyCfg = (Config :: any).Lobby
local Targets = Config.Targets :: any
local lobbyView: Guide.View = {}
local lobbyVisited = false
local lobbyKey: string? = nil
local lobbyPickAt = 0
local lobbyModels: { [string]: Instance } = {} -- (2026-11-29) each pad target's model, for LobbyPadMarker
-- walking in the lobby: InLobby, and the camera is the player's own (MainMenu keeps InMenu on in the lobby and uses a
-- Scriptable camera for the menu view, the loading dips and the trip to the heist)
local function inLobby(): boolean
	return player:GetAttribute("InLobby") == true and player:GetAttribute("InCutscene") ~= true
		and workspace.CurrentCamera ~= nil and workspace.CurrentCamera.CameraType == Enum.CameraType.Custom
end
player:GetAttributeChangedSignal("InLobby"):Connect(function()
	if player:GetAttribute("InLobby") == true then
		lobbyVisited = false -- a new lobby entry: the guide comes back
		lobbyKey = nil
		lobbyPickAt = 0
	end
end)
local function rootPart(): BasePart?
	local ch = player.Character
	local root = ch and ch:FindFirstChild("HumanoidRootPart")
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if root and root:IsA("BasePart") and hum and hum.Health > 0 then
		return root
	end
	return nil
end
-- each pad as a guide target (a pad may stream in late: looked up again at every pick)
local function padTarget(model: Instance): (string?, BasePart?)
	local part = model:FindFirstChild("Pad")
	if not part or not part:IsA("BasePart") then
		return nil, nil
	end
	local key = "LobbyPad_" .. model.Name
	local t = Targets[key]
	if not t or t.Goal ~= part.Position then
		local m = LobbyCfg.Margin
		-- (2026-11-29) the lobby's arrow colour; with the marker on, no ring, pillar or highlight (LobbyPadMarker draws the pad's)
		local marker = LobbyCfg.Marker ~= nil and LobbyCfg.Marker.Enabled ~= false
		Targets[key] = {
			Goal = part.Position, Arrive = LobbyCfg.Arrive,
			Zone = { part.Position + Vector3.new(0, 4, 0), Vector3.new(part.Size.X + 2 * m, 8, part.Size.Z + 2 * m) },
			Highlight = if marker then nil else { "Workspace." .. LobbyCfg.Pads .. "." .. model.Name },
			NoGoal = marker, Color = LobbyCfg.Color,
			ArrowStop = if marker and LobbyCfg.Marker.ArrowStop then math.min(part.Size.X, part.Size.Z) / 2 + LobbyCfg.Marker.Border else nil,
		}
		-- (2026-11-29) denser arrows in the lobby (TutorialConfig.Lobby.Marker.Arrows)
		local dense = if marker then LobbyCfg.Marker.Arrows else nil
		if dense then
			local t2 = Targets[key]
			t2.ArrowSpacing, t2.ArrowCount, t2.ArrowSize, t2.ArrowAhead = dense.Spacing, dense.Count, dense.Size, dense.Ahead
		end
	end
	lobbyModels[key] = model
	return key, part
end
local function pickPad(root: BasePart): string?
	local folder: Instance? = workspace
	for _, name in string.split(LobbyCfg.Pads, ".") do
		folder = if folder then folder:FindFirstChild(name) else nil
	end
	if not folder then
		return nil
	end
	local best: string?, bestD = nil, math.huge
	for _, model in folder:GetChildren() do
		local key, part = padTarget(model)
		if key and part then
			if Guide.there(key) then
				lobbyVisited = true
			end
			local cap, count = part:GetAttribute("Capacity"), part:GetAttribute("Count")
			local full = typeof(cap) == "number" and typeof(count) == "number" and count >= cap
			if not full then
				local d = Vector2.new(part.Position.X - root.Position.X, part.Position.Z - root.Position.Z).Magnitude
				if key == lobbyKey then
					d -= LobbyCfg.Stick
				end
				if d < bestD then
					best, bestD = key, d
				end
			end
		end
	end
	return best
end
-- (Agent A, 2026-12-10, record A-2026-12-10-tutorial-camera-play-button) the lobby's PLAY button (LobbyPlayClient) names the
-- pad it sends the player to in local attributes: LobbyPlayPad, LobbyPlayMode ("pad": onto it; "front": every pad busy,
-- the player waits in front of this one) and LobbyPlayPulse (+1 a press). For TutorialConfig.Lobby.Play.Force seconds the
-- guide shows the way to that pad, even after the player has stood on a pad, and its arrows pulse (Guide.pulse). "front":
-- no GO HERE! marker on a busy pad.
local playKey: string? = nil
local playUntil = 0
local playFront = false
local function padModel(name: string): Instance?
	local folder: Instance? = workspace
	for _, part in string.split(LobbyCfg.Pads, ".") do
		folder = if folder then folder:FindFirstChild(part) else nil
	end
	return if folder then folder:FindFirstChild(name) else nil
end
local function playForced(): boolean
	return playKey ~= nil and os.clock() < playUntil
end
player:GetAttributeChangedSignal("LobbyPlayPulse"):Connect(function()
	local name = player:GetAttribute("LobbyPlayPad")
	local model = if typeof(name) == "string" and LobbyCfg then padModel(name) else nil
	local key = if model then padTarget(model) else nil
	if not key then
		return
	end
	playKey = key
	playFront = player:GetAttribute("LobbyPlayMode") == "front"
	playUntil = os.clock() + ((LobbyCfg.Play and LobbyCfg.Play.Force) or 3)
	lobbyKey = key
	lobbyPickAt = os.clock()
	Guide.pulse()
	if not playFront then
		PadMarker.pulse()
	end
end)
local function lobbyGuide(): Guide.View?
	if not LobbyCfg or LobbyCfg.Enabled == false or (lobbyVisited and not playForced()) or not inLobby() then
		return nil
	end
	local root = rootPart()
	if not root then
		return nil
	end
	if playForced() then
		local key = playKey :: string
		lobbyKey = key
		lobbyPickAt = os.clock()
		if Guide.there(key) then
			playUntil = 0
			lobbyVisited = true
			return nil
		end
		lobbyView.target, lobbyView.spot, lobbyView.openCaption = key, nil, nil
		lobbyView.cue = LobbyCfg.Cue
		return lobbyView
	end
	if os.clock() - lobbyPickAt > 0.5 then
		lobbyPickAt = os.clock()
		lobbyKey = pickPad(root)
	end
	local key = lobbyKey
	if not key or lobbyVisited then
		return nil
	end
	if Guide.there(key) then
		lobbyVisited = true
		return nil
	end
	lobbyView.target, lobbyView.spot, lobbyView.openCaption = key, nil, nil
	lobbyView.cue = LobbyCfg.Cue
	return lobbyView
end

-- ===== the arm-up guide (Agent A, 2026-11-25, record A-2026-11-25-raids-royalvault) =====
-- User: "se il player non ha soldi gli viene data una mazza gratuita, se no viene puntato a mo' di tutorial verso la mazza,
-- questo solo se ha abbastanza soldi per prenderla". The server sets ArmGuide = weapon id on a player with no weapon and
-- the tokens for it, and clears it once they own one; the guide leads to that weapon's ARMORY pad, registered here as a
-- local target like the lobby pads (in front of the pad, on the carpet, towards the casino's middle).
local armView: Guide.View = {}
local armKey: string? = nil
local armFor: string? = nil
local armPickAt = 0
local function armTarget(id: string): string?
	if armFor == id and os.clock() - armPickAt < 1 then
		return armKey
	end
	armFor, armPickAt, armKey = id, os.clock(), nil
	local casino = workspace:FindFirstChild("Casino")
	local rack = casino and casino:FindFirstChild("ArmoryRack")
	if not rack then
		return nil
	end
	for _, pad in rack:GetChildren() do
		if pad:GetAttribute("WeaponId") == id then
			local spot = pad:FindFirstChild("PromptSpot", true)
			local at = if spot and spot:IsA("Attachment") then spot.WorldPosition elseif pad:IsA("Model") then pad:GetPivot().Position else nil
			if at then
				local toMiddle = Vector3.new(-at.X, 0, 16.5 - at.Z)
				local dir = if toMiddle.Magnitude > 0.01 then toMiddle.Unit else Vector3.new(-1, 0, 0)
				local goal = Vector3.new(at.X, 0.4, at.Z) + dir * 4
				local key = "Armory_" .. id
				local t = Targets[key]
				if not t or t.Goal ~= goal then
					-- (2026-11-26) Look: the camera turn ends on the pad's weapon (the prompt's spot), not the floor
					Targets[key] = { Goal = goal, Arrive = 3.5, Highlight = { "ArmoryRack." .. pad.Name }, Look = at }
				end
				armKey = key
			end
			break
		end
	end
	return armKey
end
local function armGuide(): Guide.View?
	local id = player:GetAttribute("ArmGuide")
	if typeof(id) ~= "string" or id == "" or not inGame() then
		return nil
	end
	local key = armTarget(id)
	if not key then
		return nil
	end
	armView.target, armView.spot, armView.cue, armView.openCaption = key, nil, nil, nil
	return armView
end

-- (Agent A, 2026-11-26, record A-2026-11-26-guide-camera-route) the call to arms turns the view too, like a tutorial
-- mission: along the way to the ARMORY, then to the weapon's pad once it is straight ahead. Once per call (ArmGuide set);
-- while a cutscene or a menu holds the camera it waits and tries again when the player is back.
local armTurnedFor: string? = nil
local function checkArmTurn()
	local id = player:GetAttribute("ArmGuide")
	if typeof(id) ~= "string" or id == "" then
		armTurnedFor = nil
		return
	end
	if id == armTurnedFor or not inGame() then
		return
	end
	armTurnedFor = id
	task.delay((Config.Turn and Config.Turn.Delay) or 0, function()
		if player:GetAttribute("ArmGuide") ~= id or not inGame() then
			if player:GetAttribute("ArmGuide") == id then
				armTurnedFor = nil -- (not in the game just now: again when back)
			end
			return
		end
		local key = armTarget(id)
		local t = if key then Targets[key] else nil
		if not key or not t then
			return
		end
		guideTurn(key, t.Look or (t.Goal + Vector3.new(0, 3, 0)), function()
			return player:GetAttribute("ArmGuide") == id and player:GetAttribute("InGame") == true
		end)
	end)
end
for _, name in { "ArmGuide", "InGame", "InMenu", "InCutscene", "Eliminated" } do
	player:GetAttributeChangedSignal(name):Connect(function()
		task.defer(checkArmTurn)
	end)
end

-- the guide follows the player and the camera; the hint follows the player (at the mountain or not)
local lastHint = 0
RunService.RenderStepped:Connect(function(dt: number)
	local step = STEPS[num("TutStep")]
	local tutView = if step and gui.Enabled and stage.Visible and not done.Visible then guideView(step) else nil
	local lobbyV = if tutView then nil else lobbyGuide()
	-- (A, 2026-12-12) the mountain's outline: on the way there in a mission (until its first take or the vault), and
	-- after the last mission until the first take, while the bag has room
	local outline = false
	if inGame() then
		if tutView then
			outline = tutView.target == "Mountain" and not olTaken and not Guide.there("Mountain")
		elseif afterTut then
			local cap = num("BagCapacity")
			outline = cap <= 0 or num("BagSpace") < cap
		end
	end
	Guide.update(tutView or lobbyV or armGuide(), dt, outline)
	-- (2026-11-29) the chosen lobby pad's zone, "GO HERE!" and edge pointer, while the lobby guide shows
	PadMarker.update(if lobbyV and lobbyKey and not (playFront and playForced()) then lobbyModels[lobbyKey] else nil, dt)
	local tick = os.clock() - lastHint > 0.3
	if tick then
		lastHint = os.clock()
		-- the UPGRADES rail starts below the panel (the kit reads FitTop, an absolute Y; on a small phone the two met).
		-- Only where the two would meet across: the rail is at the left edge since 2026-11-21 (Agent B), the panel top
		-- right. The rail's width is taken at its full HUD scale, so its own shrinking cannot switch this back and forth.
		local rail = playerGui:FindFirstChild("UpgradeRail")
		local railRoot = rail and rail:FindFirstChild("Root")
		if railRoot and railRoot:IsA("GuiObject") then
			local shown = gui.Enabled and stage.Visible and panelRoot.AbsoluteSize.Y > 0
			if shown then
				local rw = railRoot.Size.X.Offset * Device.hudScale() + 8
				local rx = if railRoot.AnchorPoint.X == 0 then railRoot.AbsolutePosition.X else railRoot.AbsolutePosition.X + railRoot.AbsoluteSize.X - rw
				local px = panelRoot.AbsolutePosition.X
				shown = px < rx + rw and rx < px + panelRoot.AbsoluteSize.X
			end
			local want = if shown then math.floor(panelRoot.AbsolutePosition.Y + panelRoot.AbsoluteSize.Y + 6) else nil
			if railRoot:GetAttribute("FitTop") ~= want then
				railRoot:SetAttribute("FitTop", want)
			end
		end
	end
	if tick and gui.Enabled then
		if num("TutStep") > 0 and not done.Visible then
			refreshPanel()
		end
	end
end)

refresh()
