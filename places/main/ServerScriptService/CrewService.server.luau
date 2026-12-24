--!strict
-- CrewService (Agent A, 2026-11-22, record A-2026-11-22-ideas-1-3-4-5; vault note "Weekend Heist - Video Tips", ideas 4
-- and 5): starts Systems/CrewStats (per-player stats, awards, daily bonus, gems banked) and wires Systems/Badges to the
-- game's feats. The revive itself lives in Systems/LifeSystem; the awards and the daily bonus are given by EndingService.

local Players = game:GetService("Players")

local Systems = script.Parent:WaitForChild("Systems")
local CrewStats = require(Systems:WaitForChild("CrewStats"))
local Badges = require(Systems:WaitForChild("Badges"))
local LoopState = require(Systems:WaitForChild("LoopState"))
local LifeSystem = require(Systems:WaitForChild("LifeSystem"))
local PlayerData = require(Systems:WaitForChild("PlayerData"))

CrewStats.Start()
-- the heist's quests (Agent A, 2026-11-22, record A-2026-11-22-quests): Systems/QuestSystem, Shared/QuestConfig
task.spawn(require(Systems:WaitForChild("QuestSystem")).Start)

LoopState.OnPlayerEvent(function(player: Player, kind: string)
	if kind == "Deposit" then
		Badges.Award(player, "FirstBurn")
	end
end)
LifeSystem.OnRevived(function(_downed: Player, by: Player)
	Badges.Award(by, "Revive")
end)

local function watch(p: Player)
	local function tools()
		local owned = p:GetAttribute("ToolsOwned")
		if typeof(owned) == "string" then
			for _, id in owned:split(",") do
				local name = (id:split(":")[1] or ""):match("^%s*(.-)%s*$") -- "Paddle" or "Paddle:2"
				if name ~= "" and name ~= "Hand" then
					Badges.Award(p, "FirstTool")
					return
				end
			end
		end
	end
	local function gear()
		local g = p:GetAttribute("Gear")
		if typeof(g) == "string" and g:match("%S") then
			Badges.Award(p, "BlackMarket")
		end
	end
	p:GetAttributeChangedSignal("ToolsOwned"):Connect(tools)
	p:GetAttributeChangedSignal("Gear"):Connect(gear)
	tools()
	gear()
end
Players.PlayerAdded:Connect(watch)
for _, p in Players:GetPlayers() do
	task.spawn(watch, p)
end

-- the tutorial is saved in the profile: looked at every few seconds (cheap; it changes once per account)
task.spawn(function()
	while true do
		task.wait(5)
		for _, p in Players:GetPlayers() do
			local profile = PlayerData.Get(p)
			if profile and (profile.Tutorial or 0) >= 1 and PlayerData.Mode(p) ~= "Loading" then
				Badges.Award(p, "Tutorial")
			end
		end
	end
end)

-- Studio test only: ReplicatedStorage attribute DevDownedHit = a player's name -> an enemy-like lethal hit on them (with
-- DevDownedSolo = true a lone player goes down too); reset to "" after use. The live module is reached only from here.
if game:GetService("RunService"):IsStudio() then
	local RS = game:GetService("ReplicatedStorage")
	RS:GetAttributeChangedSignal("DevDownedHit"):Connect(function()
		local name = RS:GetAttribute("DevDownedHit")
		if typeof(name) == "string" and name ~= "" then
			local p = Players:FindFirstChild(name)
			if p and p:IsA("Player") then
				LifeSystem.MarkStarted(p)
				LifeSystem.Damage(p, 999, nil)
			end
			RS:SetAttribute("DevDownedHit", "")
		end
	end)
end

-- Studio test only (A, 2026-11-22, quests): ReplicatedStorage attribute DevGrantTool = "<player name>:<tool id>" gives that
-- tool as if bought (ToolSystem.Grant, no tokens); reset to "" after use.
if game:GetService("RunService"):IsStudio() then
	local RS = game:GetService("ReplicatedStorage")
	local ToolSystem = require(Systems:WaitForChild("ToolSystem")) :: any
	RS:GetAttributeChangedSignal("DevGrantTool"):Connect(function()
		local v = RS:GetAttribute("DevGrantTool")
		if typeof(v) == "string" and v ~= "" then
			local name, id = v:match("^(.-):(.+)$")
			local p = name and Players:FindFirstChild(name)
			if p and p:IsA("Player") and id then
				ToolSystem.Grant(p, { id }, nil)
			end
			RS:SetAttribute("DevGrantTool", "")
		end
	end)
end
