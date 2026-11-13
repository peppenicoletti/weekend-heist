--!strict
-- UpgradeMachineState (Agent B): turns upgrade-machine events into attributes on Workspace.Casino.UpgradeKiosk,
-- read by StarterPlayerScripts/UpgradeMachineAnimator on every client:
--   LeverPulls +1  a player triggers the machine's prompt (Action "OpenUpgrades"); LastLeverUserId is set first so
--                  the opener's client can play the lever when its window closes instead
--   Upgrades   +1  a player's UpgradeCount goes up (every successful purchase: General, Tool or Bag; window from the
--                  machine or the U key). LastUpgradeUserId is set first, so the buyer's client can hold the clip
--                  until its Upgrade window is closed.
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
		kiosk:SetAttribute("LastLeverUserId", _player.UserId)
		bump("LeverPulls")
	end
end)

-- UpgradeCount (Agent A, LoopState) rises on every purchase
local function watch(player: Player)
	local last = player:GetAttribute("UpgradeCount")
	player:GetAttributeChangedSignal("UpgradeCount"):Connect(function()
		local now = player:GetAttribute("UpgradeCount")
		if typeof(now) == "number" and typeof(last) == "number" and now > last then
			kiosk:SetAttribute("LastUpgradeUserId", player.UserId)
			bump("Upgrades")
		end
		last = now
	end)
end
for _, p in Players:GetPlayers() do
	watch(p)
end
Players.PlayerAdded:Connect(watch)
