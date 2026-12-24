--!strict
-- XmasMatch (Agent B, 2026-12-17, Christmas update XU-04 / XU-05, record B-2026-12-17-xmas-m1-foundations; vault 00 Projects/
-- Weekend Heist/Christmas Update 2026 - Master Plan, sections 4-5): the phases of a Christmas match on this server. Started
-- once by ServerScriptService/XmasService after the map is mounted; nothing at all in the casino mode.
--   * Phases (ReplicatedStorage attributes, server time, the clients only react): XmasPhase "Collect" when the first player
--     is in the heist (InGame) and the match is locked; Blitz: XmasEndsAt = then + XmasEconomy.Blitz.Seconds (Studio:
--     ReplicatedStorage attribute DevBlitzSeconds, 5 or more, overrides it). XmasPhaseAt = when the phase began (the
--     escape: when its first frame plays).
--   * The win: LoopState.SetHoldWin(true), so the burned vault is LootDone, not the win. Blitz ends at XmasEndsAt or at
--     LootDone, whichever comes first: the crate coins are paid FIRST (XmasRewards, each player of the heist by the money
--     they put into the machines: CrewStats Carried, XmasEconomy.BlitzCoins), then XmasPhase = "Escape" (XmasPhaseAt =
--     now + ModeConfig.EscapeLead), then LoopState.DeclareWin() (takes and deposits stop; EndingService plays the escape and
--     the results), then "Results" after the escape. A game over (LifeSystem) pays nothing, as in the casino.
--   * Santa's Challenge (M2): LootDone -> "Boss" and Systems/SantaBoss when it exists (XU-11). Until then the win comes at
--     LootDone with no payout (a warning says so).
--   * (B, 2026-12-20, record B-2026-12-20-xmas-build; the user's U1) the Challenge's daily tickets in play are used when
--     the Santa fight starts (Boss), or at the payout (finish) if that ever came first (Systems/XmasTicket.Use; Challenge
--     only). A game over uses nothing: a crew wiped before the fight gets its tickets back at the next load.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ModeConfig = require(Shared:WaitForChild("Christmas"):WaitForChild("ModeConfig"))
local XmasEconomy = require(Shared:WaitForChild("Christmas"):WaitForChild("XmasEconomy"))
local LoopState = require(script.Parent:WaitForChild("LoopState"))
local LifeSystem = require(script.Parent:WaitForChild("LifeSystem"))
local CrewStats = require(script.Parent:WaitForChild("CrewStats"))
local DifficultySystem = require(script.Parent:WaitForChild("DifficultySystem"))
local XmasRewards = require(script.Parent:WaitForChild("XmasRewards"))
local XmasTicket = require(script.Parent:WaitForChild("XmasTicket")) -- (B, 2026-12-20)

local IS_STUDIO = RunService:IsStudio()

local XmasMatch = {}

local started = false
local collectAt: number? = nil
local endsAt: number? = nil
local ending = false

local function serverNow(): number
	return workspace:GetServerTimeNow()
end

local function setPhase(phase: string, at: number)
	ReplicatedStorage:SetAttribute("XmasPhase", phase)
	ReplicatedStorage:SetAttribute("XmasPhaseAt", at)
end

local function blitzSeconds(): number
	local s = XmasEconomy.Seconds(ModeConfig.CurrentId()) or 600
	if IS_STUDIO then
		local dev = ReplicatedStorage:GetAttribute("DevBlitzSeconds")
		if typeof(dev) == "number" and dev >= 5 then
			s = dev
		end
	end
	return s
end

-- the players of the heist (also one knocked out): the ones EndingService's results list
local function participants(): { Player }
	local list = {}
	for _, p in Players:GetPlayers() do
		if LifeSystem.IsStarted(p) then
			table.insert(list, p)
		end
	end
	return list
end

local function payBlitz()
	local _, snap = LoopState.CheckInvariant()
	local total = snap.Total
	local crew = math.max(1, LoopState.GetCrew())
	for _, p in participants() do
		local s = CrewStats.Export(p.UserId)
		local carried = if s then s.C else 0
		local coins = XmasEconomy.Reward("Blitz", { Carried = carried, Total = total, Crew = crew })
		if coins >= 1 then
			XmasRewards.Pay(p, coins, "blitz")
		elseif p:GetAttribute("XmasEarned") == nil then
			p:SetAttribute("XmasEarned", 0)
		end
	end
end

-- the end of the collection: pay, then the escape, then the win (see the header)
local function finish(why: string)
	if ending or LoopState.IsCompleted() or LifeSystem.IsGameOver() then
		return
	end
	ending = true
	XmasTicket.Use("payout") -- (B, 2026-12-20) Challenge only; nothing when the fight already used them
	local mode = ModeConfig.Current()
	if mode.Id == "Blitz" then
		local ok, err = pcall(payBlitz)
		if not ok then
			warn("[XmasMatch] the Blitz payout failed: " .. tostring(err))
		end
	else
		warn("[XmasMatch] " .. mode.Id .. ": no payout yet (M2)")
	end
	local at = serverNow() + ModeConfig.EscapeLead
	setPhase("Escape", at)
	local text = if why == "time" then "TIME'S UP! Escape!" else "Everything is looted! Escape!"
	for _, p in Players:GetPlayers() do
		LoopState.Notify(p, text, "info")
	end
	LifeSystem.FreezeGameOver() -- paid and escaping: a downed timer running out now is no GAME OVER
	LoopState.DeclareWin()
	task.delay(ModeConfig.EscapeLead + ModeConfig.EscapeSeconds, function()
		if ReplicatedStorage:GetAttribute("XmasPhase") == "Escape" then
			setPhase("Results", serverNow())
		end
	end)
end

local function tryCollect()
	if collectAt or ending or not DifficultySystem.IsLocked() then
		return
	end
	local any = false
	for _, p in Players:GetPlayers() do
		if p:GetAttribute("InGame") == true then
			any = true
			break
		end
	end
	if not any then
		return
	end
	local now = serverNow()
	collectAt = now
	if ModeConfig.Current().Timer then
		endsAt = now + blitzSeconds()
		ReplicatedStorage:SetAttribute("XmasEndsAt", endsAt)
	end
	setPhase("Collect", now)
	print(string.format("[XmasMatch] %s: the collection starts%s", ModeConfig.CurrentId(), if endsAt then string.format(" (%d s)", math.floor((endsAt :: number) - now + 0.5)) else ""))
end

function XmasMatch.Start()
	if started or not ModeConfig.IsXmas() then
		return
	end
	started = true
	LoopState.SetHoldWin(true)
	LoopState.OnLootDone(function()
		if ModeConfig.Current().Boss then
			setPhase("Boss", serverNow())
			XmasTicket.Use("fight") -- (B, 2026-12-20, U1) the Santa fight starts: the tickets in play are used
			local boss = script.Parent:FindFirstChild("SantaBoss")
			if boss and boss:IsA("ModuleScript") then
				(require(boss) :: any).Begin(function()
					finish("boss")
				end)
				return
			end
			warn("[XmasMatch] no Systems/SantaBoss yet (XU-11): the win comes now")
		end
		finish("loot")
	end)
	DifficultySystem.OnLock(function()
		tryCollect()
	end)
	local function watch(p: Player)
		p:GetAttributeChangedSignal("InGame"):Connect(tryCollect)
	end
	Players.PlayerAdded:Connect(watch)
	for _, p in Players:GetPlayers() do
		watch(p)
	end
	tryCollect()
	task.spawn(function()
		while not ending and not LoopState.IsCompleted() do
			if endsAt and serverNow() >= endsAt then
				finish("time")
				break
			end
			task.wait(0.25)
		end
	end)
end

-- (read-only) seconds left of the Blitz timer, nil when there is none
function XmasMatch.SecondsLeft(): number?
	return if endsAt then math.max(0, (endsAt :: number) - serverNow()) else nil
end

return XmasMatch
