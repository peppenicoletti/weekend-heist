--!nonstrict
-- BlitzChip (Agent A, 2026-12-18, mockup s6): binds StarterGui/WH_XmasHud (FolkXmasUI.xmasHud): the Blitz timer and the cane
-- counter at the top centre, in the pattern of the HUD's RaidBonus chip (Fit + Pop UIScales, a 0.25 s poll).
--   * Shown only while ModeConfig.CurrentId() == "Blitz" (never the HeistMode attribute itself: B's contract 22), the
--     ReplicatedStorage attribute XmasPhase == "Collect" and the player's InGame is true.
--   * The cap comes from XmasEconomy.RunCap("Blitz") when B's module has it; until then CAP_FALLBACK (the owner's 6,000).
--   * It sits under HeistHud's objective block (read-only: the Top frame's visible Bar / Objective / ZoneTitle), so the two never overlap.
--   * Time left = ReplicatedStorage XmasEndsAt - workspace:GetServerTimeNow(). Under 30 s: red and a pulsing stroke. Under
--     10 s: a tick each second (cue QuestTick). 00:00 reads TIME UP!
--   * Canes = player attribute XmasRunCanes (nil shows a dash; Studio only: ReplicatedStorage DevXmasRunCanes feeds it).
--     At the cap it reads MAX 6,000.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local GuiService = game:GetService("GuiService")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Folk = require(ReplicatedStorage:WaitForChild("FolkStudUI"))
local X = require(ReplicatedStorage:WaitForChild("FolkXmasUI"))
local Feedback = require(Shared:WaitForChild("Feedback"))

local M = {}
local CAP_FALLBACK = 6000 -- the run cap shown until XmasEconomy.RunCap exists (owner's decision, economy_final v3)
local GAP_BELOW_HUD = 8

local function loadModule(parent, name)
	local m = parent and parent:FindFirstChild(name)
	if not m then
		return nil
	end
	local ok, res = pcall(require, m)
	return if ok and type(res) == "table" then res else nil
end
local YELLOW, RED, GREEN = Color3.fromHex("FFE600"), Color3.fromHex("FF4B3A"), Color3.fromHex("7CFF4F")
local INK = Color3.new(0, 0, 0)

function M.start(gui)
	local root = gui.Root
	local stage = root.Stage
	local tp, cp = stage.TimePill, stage.CanesPill
	local timeLabel = tp.Value
	local canesLabel = cp.Value
	local strokeT = tp.Outline
	local shownBefore = false
	local lastTick = -1
	local pulse = nil

	local function reduced()
		return player:GetAttribute("ReduceEffects") == true or GuiService.ReducedMotionEnabled
	end
	local function setUrgent(on)
		if on and not pulse and not reduced() then
			strokeT.Color = RED
			pulse = TweenService:Create(strokeT, TweenInfo.new(0.5, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Thickness = 8 })
			pulse:Play()
		elseif not on and pulse then
			pulse:Cancel()
			pulse = nil
			strokeT.Thickness = 4
		end
		strokeT.Color = if on then RED else INK
		timeLabel.TextColor3 = if on then RED else YELLOW
	end

	local christmas = Shared:FindFirstChild("Christmas")
	local ModeConfig = loadModule(christmas, "ModeConfig")
	local XmasEconomy = nil -- required on first use (B's module; it may not have RunCap yet)
	local economyTried = false
	local function currentMode()
		if ModeConfig and type(ModeConfig.CurrentId) == "function" then
			local ok, id = pcall(ModeConfig.CurrentId)
			if ok then
				return id
			end
		end
		return nil -- no ModeConfig (or it failed): never guess a mode
	end
	local function runCap()
		if not economyTried then
			economyTried = true
			XmasEconomy = loadModule(christmas, "XmasEconomy")
		end
		if XmasEconomy and type(XmasEconomy.RunCap) == "function" then
			local ok, cap = pcall(XmasEconomy.RunCap, "Blitz")
			if ok and type(cap) == "number" and cap > 0 then
				return cap
			end
		end
		return CAP_FALLBACK
	end

	local function active()
		return currentMode() == "Blitz"
			and ReplicatedStorage:GetAttribute("XmasPhase") == "Collect"
			and player:GetAttribute("InGame") == true
	end

	-- the chip goes under HeistHud's objective block when that is showing (HeistHud is read-only here)
	local lastY = nil
	local function placeBelowHud()
		local y = 12
		local hh = player:FindFirstChild("PlayerGui") and player.PlayerGui:FindFirstChild("HeistHud")
		local top = hh and hh:FindFirstChild("Top")
		if hh and hh.Enabled and top and top:IsA("GuiObject") and top.Visible then
			local bottom = nil
			for _, n in ipairs({ "Bar", "Objective", "ZoneTitle" }) do
				local o = top:FindFirstChild(n)
				if o and o:IsA("GuiObject") and o.Visible and (not o:IsA("TextLabel") or o.Text ~= "") and o.AbsoluteSize.Y > 0 then
					local b = o.AbsolutePosition.Y - hh.AbsolutePosition.Y + o.AbsoluteSize.Y
					bottom = if bottom then math.max(bottom, b) else b
				end
			end
			if bottom then
				y = math.max(12, math.floor(bottom + GAP_BELOW_HUD))
			end
		end
		-- (round 4) only the Y offset is ours: the X belongs to FolkStudUI's fit (it moves a top-centre HUD right of Roblox's top bar on a
		-- narrow screen and keeps the design position in the HomePosition attribute, which it reads back on every fit)
		if y ~= lastY or root.Position.Y.Offset ~= y then
			lastY = y
			local p = root.Position
			root.Position = UDim2.new(p.X.Scale, p.X.Offset, p.Y.Scale, y)
			local home = root:GetAttribute("HomePosition")
			if typeof(home) == "UDim2" and home.Y.Offset ~= y then
				root:SetAttribute("HomePosition", UDim2.new(home.X.Scale, home.X.Offset, home.Y.Scale, y))
			end
		end
	end

	local function update()
		if not active() then
			gui.Enabled = false
			shownBefore = false
			setUrgent(false)
			lastTick = -1
			return
		end
		local ends = ReplicatedStorage:GetAttribute("XmasEndsAt")
		local left = if type(ends) == "number" then math.max(0, ends - workspace:GetServerTimeNow()) else nil
		if left == nil then
			timeLabel.Text = "--:--"
			setUrgent(false)
		elseif left <= 0 then
			timeLabel.Text = "TIME UP!"
			setUrgent(true)
		else
			local secs = math.ceil(left)
			timeLabel.Text = string.format("%02d:%02d", secs // 60, secs % 60)
			setUrgent(left < 30)
			if left < 10 and secs ~= lastTick then
				lastTick = secs
				Feedback.play("QuestTick")
			end
		end
		local canes = player:GetAttribute("XmasRunCanes")
		if canes == nil and RunService:IsStudio() then
			canes = ReplicatedStorage:GetAttribute("DevXmasRunCanes")
		end
		if type(canes) ~= "number" then
			canesLabel.Text = "\u{2014}"
		elseif canes >= runCap() then
			canesLabel.Text = "MAX " .. X.commas(runCap())
		else
			canesLabel.Text = X.commas(canes)
		end
		placeBelowHud()
		if not shownBefore then
			shownBefore = true
			gui.Enabled = true
			if not reduced() then
				local pop = stage:FindFirstChild("Pop")
				if pop then
					pop.Scale = 0.7
					TweenService:Create(pop, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
				end
			end
		end
		gui.Enabled = true
	end

	Folk.live(gui, {})
	gui.Enabled = false
	-- (round 5) one error (a provider hiccup, a missing attribute) never kills the loop: the next tick recovers (each new error text is warned once)
	local warned = nil
	task.spawn(function()
		while gui.Parent do
			local ok, err = pcall(update)
			if not ok and warned ~= tostring(err) then
				warned = tostring(err)
				warn("BlitzChip: " .. warned)
			end
			task.wait(0.25)
		end
	end)
end

return M
