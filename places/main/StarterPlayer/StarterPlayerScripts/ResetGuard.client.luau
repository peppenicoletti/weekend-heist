--!strict
-- ResetGuard (B, 2026-11-27, release review #3, record B-2026-11-27-release-bugfixes; user: "Togli il Reset nell'heist").
-- Roblox's Reset Character button (Esc menu) is on only in the hideout lobby (player attribute InLobby = true, set by
-- ServerScriptService.LobbyService) and off everywhere else: the casino heist, a match server (InLobby is never true there)
-- and the trip in. A downed player could reset and stand up with full health and bag, skipping the knock-out (revive,
-- extra life, out). RETURN TO SPAWN still gets a stuck player out. The server's Died handling (LifeSystem) is unchanged.
-- StarterGui:SetCore fails until the CoreScripts have registered ResetButtonCallback, so each change is retried until it
-- succeeds (a newer change takes over).
-- (Agent A, 2026-12-11, record A-2026-12-11-pad-create-game) also off while LobbyService holds the player on a heist pad
-- (player attribute PadHold): only the pad's X lets them off.

local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")

local player = Players.LocalPlayer
local RETRY = 0.5 -- s between two tries

local applied: boolean? = nil -- what the Reset button is now (nil until the first success)
local turn = 0

local function apply()
	turn += 1
	local myTurn = turn
	local want = player:GetAttribute("InLobby") == true and player:GetAttribute("PadHold") == nil
	if want == applied then
		return
	end
	task.spawn(function()
		while myTurn == turn do
			local ok = pcall(function()
				StarterGui:SetCore("ResetButtonCallback", want)
			end)
			if ok then
				applied = want
				return
			end
			task.wait(RETRY)
		end
	end)
end

player:GetAttributeChangedSignal("InLobby"):Connect(apply)
player:GetAttributeChangedSignal("PadHold"):Connect(apply)
apply()
