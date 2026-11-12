--!strict
-- UpgradeMachineState (Agent B): turns upgrade-machine events into attributes on Workspace.Casino.UpgradeKiosk,
-- read by StarterPlayerScripts/UpgradeMachineAnimator on every client:
--   LeverPulls +1  a player triggers the machine's prompt (Action "OpenUpgrades")
--   Upgrades   +1  a player's BagLevel goes up (any successful upgrade: machine, U key or rail tile)
-- Read-only on gameplay: it never changes upgrades, tokens or LoopState.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")

local kiosk = workspace:WaitForChild("Casino"):WaitForChild("UpgradeKiosk")
kiosk:SetAttribute("LeverPulls", 0)
kiosk:SetAttribute("Upgrades", 0)

local function bump(name: string)
	local n = kiosk:GetAttribute(name)
	kiosk:SetAttribute(name, (if typeof(n) == "number" then n else 0) + 1)
end

ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, _player: Player)
	if prompt:GetAttribute("Action") == "OpenUpgrades" and prompt:IsDescendantOf(kiosk) then
		bump("LeverPulls")
	end
end)

local function watch(player: Player)
	local last = player:GetAttribute("BagLevel")
	player:GetAttributeChangedSignal("BagLevel"):Connect(function()
		local now = player:GetAttribute("BagLevel")
		if typeof(now) == "number" and typeof(last) == "number" and now > last then
			bump("Upgrades")
		end
		last = now
	end)
end
for _, p in Players:GetPlayers() do
	watch(p)
end
Players.PlayerAdded:Connect(watch)
