--!strict
-- Analytics (Agent A, 2026-11-28, record A-2026-11-28-analytics-funnels; vault notes "Analytics and Funnels",
-- "Measuring Onboarding - Funnels, Drop-off and A-B Tests", project note "Weekend Heist - Analytics"): the server's one
-- door to AnalyticsService for the funnels (ServerScriptService/FunnelService). Server only; every call is in pcall, so
-- analytics can never break the game.
--   * Onboarding(player, step, name): LogOnboardingFunnelStepEvent, at most once per step, player and server. Roblox keeps
--     only the first of each step per user, so a returning player's steps change nothing.
--   * Funnel(player, funnel, sessionId, step, name, fields?): LogFunnelStepEvent, at most once per step and session here.
--   * Custom(player, name, fields?): LogCustomEvent with the value 1.
--   * fields: up to three strings from small fixed sets (CustomField01..03). Never a user id, a time or free text.
--   * Roblox sends nothing from Studio (expected). Studio test only: the ReplicatedStorage attribute DevAnalyticsLog = true
--     prints every call as "[Analytics] ...".
--   * Value(player, name, value, fields?): LogCustomEvent with a value (A, 2026-12-13, record
--     A-2026-12-13-play-stats-ideal-match: ServerScriptService/PlayStatsService's counts and minutes). Every call here counts
--     toward a per-server budget over the last 60 s (Roblox: 120 + 20 x CCU AnalyticsService requests a minute); a Value
--     call past BUDGET_BASE + BUDGET_PER_PLAYER x players is dropped, so the funnels and the other events always get through.
--     Room(priority?) says how many fit now. opts.priority (an end snapshot) may use PRIORITY_EXTRA more; opts.leaving sends
--     from a PlayerRemoving handler, where the Player may already be unparented (deferred signals).
-- (PassAdvisorService logs its PassCard* custom events itself, since 2026-11-24.)

local AnalyticsService = game:GetService("AnalyticsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

assert(RunService:IsServer(), "Analytics is server only")

local IS_STUDIO = RunService:IsStudio()
local TestAccounts = require(script.Parent:WaitForChild("TestAccounts")) -- (A, 2026-11-28) nothing for the owner's test accounts on live
local KEYS = {
	Enum.AnalyticsCustomFieldKeys.CustomField01.Name,
	Enum.AnalyticsCustomFieldKeys.CustomField02.Name,
	Enum.AnalyticsCustomFieldKeys.CustomField03.Name,
}

local Analytics = {}

local onboarded: { [Player]: { [number]: boolean } } = {}
local funnelled: { [string]: boolean } = {} -- "<funnel>|<session>|<step>|<userId>": logged in this server
-- (A, 2026-12-13, record A-2026-12-13-play-stats-ideal-match) the calls sent in the last WINDOW s (os.clock), for Value's budget
local WINDOW = 60
local BUDGET_BASE, BUDGET_PER_PLAYER = 100, 15
local PRIORITY_EXTRA = 20 -- an end snapshot's extra room (still under Roblox's 120 + 20 x CCU)
local sent: { number } = {}
local dropped = 0
local droppedWarnAt = -math.huge
local function used(): number
	local cut = os.clock() - WINDOW
	local i = 1
	while sent[i] and sent[i] < cut do
		i += 1
	end
	if i > 1 then
		sent = table.move(sent, i, #sent, 1, {})
	end
	return #sent
end

local function toFields(list: { string }?): { [string]: string }?
	if not list then
		return nil
	end
	local out: { [string]: string } = {}
	for i = 1, math.min(#list, 3) do
		out[KEYS[i]] = tostring(list[i])
	end
	return out
end

local function call(what: string, player: Player, fn: () -> (), leaving: boolean?)
	-- (A, 2026-12-13) leaving: from a PlayerRemoving handler, where the Player may already be unparented
	if (not player.Parent and not leaving) or TestAccounts.NoAnalytics(player.UserId) then
		return
	end
	-- (A, 2026-11-28, record A-2026-11-28-test-heist) nothing from a test heist (Systems/TestHeist sets it): its numbers are not real
	if game:GetService("ServerStorage"):GetAttribute("WH_TestHeist") == true then
		return
	end
	used() -- (A, 2026-12-13) trims the window, so it stays small on servers that never call Value
	table.insert(sent, os.clock()) -- the budget's window
	local ok, err = pcall(fn)
	if not ok then
		warn("[Analytics] " .. what .. ": " .. tostring(err))
	end
	if IS_STUDIO and ReplicatedStorage:GetAttribute("DevAnalyticsLog") == true then
		print("[Analytics] " .. what .. " (" .. player.Name .. ")")
	end
end

function Analytics.Onboarding(player: Player, step: number, name: string)
	local done = onboarded[player]
	if not done then
		done = {}
		onboarded[player] = done
	end
	if done[step] then
		return
	end
	done[step] = true
	call(string.format("Onboarding %d %s", step, name), player, function()
		AnalyticsService:LogOnboardingFunnelStepEvent(player, step, name)
	end)
end

function Analytics.Funnel(player: Player, funnel: string, sessionId: string, step: number, name: string, fields: { string }?)
	local key = funnel .. "|" .. sessionId .. "|" .. step .. "|" .. player.UserId
	if funnelled[key] then
		return
	end
	funnelled[key] = true
	local f = toFields(fields)
	local shown = if fields then " " .. table.concat(fields, "/") else ""
	call(string.format("Funnel %s %d %s%s", funnel, step, name, shown), player, function()
		AnalyticsService:LogFunnelStepEvent(player, funnel, sessionId, step, name, f)
	end)
end

function Analytics.Custom(player: Player, name: string, fields: { string }?)
	local f = toFields(fields)
	local shown = if fields then " " .. table.concat(fields, "/") else ""
	call("Custom " .. name .. shown, player, function()
		AnalyticsService:LogCustomEvent(player, name, 1, f)
	end)
end

-- (A, 2026-12-13, record A-2026-12-13-play-stats-ideal-match) the budget (see the header)
local function limit(priority: boolean?): number
	return BUDGET_BASE + BUDGET_PER_PLAYER * #Players:GetPlayers() + (if priority then PRIORITY_EXTRA else 0)
end
function Analytics.Room(priority: boolean?): number
	return limit(priority) - used()
end

-- (A, 2026-12-13) a custom event with a value (a count, minutes); dropped past the budget
function Analytics.Value(player: Player, name: string, value: number, fields: { string }?, opts: { leaving: boolean?, priority: boolean? }?)
	if typeof(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
		return
	end
	if used() >= limit(opts ~= nil and opts.priority == true) then
		dropped += 1
		if os.clock() - droppedWarnAt > WINDOW then
			droppedWarnAt = os.clock()
			warn(string.format("[Analytics] budget full: %d valued events dropped so far (last: %s)", dropped, name))
		end
		return
	end
	local f = toFields(fields)
	local shown = if fields then " " .. table.concat(fields, "/") else ""
	call(string.format("Custom %s = %s%s", name, tostring(value), shown), player, function()
		AnalyticsService:LogCustomEvent(player, name, value, f)
	end, opts ~= nil and opts.leaving == true)
end

Players.PlayerRemoving:Connect(function(p)
	onboarded[p] = nil
end)

return Analytics
