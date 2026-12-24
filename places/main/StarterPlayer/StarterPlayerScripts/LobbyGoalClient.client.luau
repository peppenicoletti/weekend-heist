--!strict
-- LobbyGoalClient (Agent A, 2026-12-15, record A-2026-12-15-two-best-buys; vault note "Weekend Heist - Social Prompts",
-- ## Lobby goal card; user: "quando torni in lobby pop up che dice quanto manca a comprare il mega guanto o mega zaino";
-- chose "Gauntlet first, then Backpack" and "Every return with gems earned"; mockups approved 2026-12-15).
-- Back in the lobby with gems banked in the heist, one Shared/NudgeCard slides in (the COME BACK TOMORROW card's look):
-- the Black Market's JACKPOT GAUNTLET, then the ROYAL VAULT once the gauntlet is owned (none once both are), with a gem
-- bar (blue: the gems before this heist, light blue: this heist's) and "N TO GO!", or READY! with UNLOCK once the gems
-- pay it. The button (or F) opens the Black Market (WH_LobbyShop, its EQUIPMENT tab).
--   * the gems banked: the teleport data's WH_Banked / WH_BankedBy (as CrewClient's YOU BANKED toast), or, back in the
--     same server, the gems gained since the heist began (InGame); Studio test: set the ReplicatedStorage attribute
--     DevLobbyGoal to a number of gems "banked" (Studio only);
--   * it never stacks: it waits for a calm lobby (the lobby HUD up SETTLE s, no window, no other card, no Esc menu, no
--     prompt, off the crew pads), leaves when the lobby stops being calm, and a card cut short comes back once.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")
local GuiService = game:GetService("GuiService")

local player = Players.LocalPlayer
local pg = player:WaitForChild("PlayerGui")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local NudgeCard = require(Shared:WaitForChild("NudgeCard")) :: any
-- (A, 2026-12-15, record A-2026-12-15-popup-pacing; vault note "Weekend Heist - Prompt Pacing") the card waits on the
-- shared gate at Guide priority (Shared/PromptGate): after the daily window, 8 s after any pop-up (the banked toast), no
-- other card, window or Roblox prompt; the lobby's COME BACK TOMORROW / INVITE cards wait for it
local Gate = require(Shared:WaitForChild("PromptGate")) :: any
local GearConfig = require(Shared:WaitForChild("GearConfig")) :: any
local Folk = require(ReplicatedStorage:WaitForChild("FolkStudUI")) :: any
local Device = require(Shared:WaitForChild("Device")) :: any -- (B, 2026-12-19, phone UI) a phone's one card per lobby visit

local ORDER = { "JackpotGauntlet", "RoyalVault" } -- the gauntlet first, then the backpack (user 2026-12-15)
local SETTLE = 8 -- s with the lobby HUD up first (the banked toast, the daily window, the retention cards' 6 s)
local CALM_FOR = 2 -- s of calm before the card
local WITHIN = 240 -- s to find a calm moment
local SECONDS = 12 -- the card's bar (RetentionConfig.Card.Seconds)
local WINDOWS = {
	WH_LobbySettings = true, WH_LobbyHeist = true, WH_LobbyTalents = true, WH_LobbyShop = true, WH_LobbyRobux = true,
	WH_Daily = true, WH_Wheel = true, WH_WheelPrize = true, WH_Intro = true, WH_Cutscene = true, WH_Ending = true,
}

local lastNotice = 0
player:GetAttributeChangedSignal("NoticeId"):Connect(function()
	lastNotice = os.clock()
end)

local function num(name: string): number
	local v = player:GetAttribute(name)
	return if typeof(v) == "number" then v else 0
end
local function comma(n: number): string
	local s = tostring(math.floor(n + 0.5))
	return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end

-- the item to aim at: the first of ORDER not owned (attribute Gear), else nil
local function goal(): any?
	local text = player:GetAttribute("Gear")
	local owned = if typeof(text) == "string" then string.split(text, ",") else {}
	for _, id in ORDER do
		-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) RACK V2: a retired item (the ROYAL VAULT, a bag: the bags are gone)
		-- is never the goal (Shared/GearConfig.IsRetired, false for everything when RackV2 is off)
		if GearConfig.IsRetired and GearConfig.IsRetired(id) then
			continue
		end
		if not table.find(owned, id) then
			for _, g in GearConfig.Items do
				if g.Id == id and typeof(g.Gems) == "number" and g.Gems > 0 then
					return g
				end
			end
		end
	end
	return nil
end

local function windowOpen(): boolean
	return Gate.windowOpen() -- (A, 2026-12-15) WINDOWS, WH_LobbyClasses and every kit window
end

-- something in the lobby that must not have the card over it
local hudOnAt: number? = nil
local function blocked(): boolean
	local cam = workspace.CurrentCamera
	if player:GetAttribute("InLobby") ~= true or player:GetAttribute("InCutscene") == true
		or (cam ~= nil and cam.CameraType == Enum.CameraType.Scriptable) then
		hudOnAt = nil
		return true
	end
	local top = pg:FindFirstChild("WH_LobbyTop")
	if not (top and top:IsA("ScreenGui") and top.Enabled) then
		hudOnAt = nil
		return true -- the loading screen, the main menu or a scene has the lobby HUD off
	end
	hudOnAt = hudOnAt or os.clock()
	return windowOpen() or player:GetAttribute("PadName") ~= nil or GuiService.MenuIsOpen
		or player:GetAttribute("InvitePromptOpen") == true
end

-- (A, 2026-12-22, record A-2026-12-22-social-popups; user: yes to alternating) on a phone the visit's one automatic card is
-- COME BACK TOMORROW's or BRING YOUR CREW's every other finished heist (SocialPromptClient sets LobbyAskFirst while its
-- ask is open): this card waits, and comes after all if that one had nothing to show
local function askFirst(): boolean
	return Device.compact() and player:GetAttribute("LobbyAskFirst") == true
end

local waiter: number? = nil -- (A, 2026-12-15) this card's place in the gate's queue while it waits
local goalMine = false -- (B, 2026-12-19, phone UI) this visit's goal card has shown (coming back once is the same card)
local function calm(): boolean
	return not blocked() and os.clock() - (hudOnAt or os.clock()) >= SETTLE and typeof(player:GetAttribute("Gems")) == "number"
		and Gate.free(Gate.P.Guide, false, waiter)
end

-- true once the lobby has been calm CALM_FOR s; false after `within` s, or when the player leaves for a heist
local function waitCalm0(within: number): boolean
	local stop = os.clock() + within
	local since: number? = nil
	local seen = false
	while os.clock() < stop do
		if player:GetAttribute("InLobby") == true then
			seen = true
		elseif seen then
			return false
		end
		-- (B, 2026-12-19, phone UI; user: the screen is too full on phones) a phone's lobby visit shows one automatic card
		-- (Shared/PromptGate.lobbyCards: the daily window, COME BACK TOMORROW / BRING YOUR CREW): another one had it
		if Device.compact() and (Gate.lobbyCards() > 0 or askFirst()) and not goalMine then
			return false
		end
		if calm() then
			since = since or os.clock()
			if os.clock() - (since :: number) >= CALM_FOR then
				return true
			end
		else
			since = nil
		end
		task.wait(0.25)
	end
	return false
end

local function waitCalm(within: number): boolean
	waiter = Gate.enter(Gate.P.Guide)
	local ok = waitCalm0(within)
	Gate.leave(waiter)
	waiter = nil
	return ok
end

local function openMarket()
	local shop = pg:FindFirstChild("WH_LobbyShop")
	if not (shop and shop:IsA("ScreenGui")) or shop.Enabled or player:GetAttribute("InLobby") ~= true then
		return
	end
	for _, name in { "WH_LobbyRobux", "WH_LobbySettings", "WH_LobbyTalents" } do
		local g = pg:FindFirstChild(name)
		if g and g:IsA("ScreenGui") and g.Enabled then
			Folk.show(g, false)
		end
	end
	Folk.show(shop, true)
end

local showing = false
local function show(banked: number)
	if showing or banked <= 0 then
		return
	end
	showing = true
	goalMine = false -- (B, 2026-12-19, phone UI)
	local tries = 0
	while tries < 2 do
		while askFirst() and not goalMine and player:GetAttribute("InLobby") == true do
			task.wait(0.5)
		end
		if not waitCalm(WITHIN) then
			if askFirst() and not goalMine and player:GetAttribute("InLobby") == true then
				continue -- the social ask came while this one waited
			end
			break
		end
		tries += 1
		local g = goal()
		if not g then
			break
		end
		local gems = num("Gems")
		local need = g.Gems :: number
		local ready = gems >= need
		local have = math.min(gems, need)
		if not goalMine then -- (B, 2026-12-19, phone UI) this lobby visit's automatic card (PromptGate.lobbyCards)
			goalMine = true
			Gate.lobbyCardShown()
		end
		local answer = NudgeCard.ask({
			Icon = "gem", Badge = "blue", Title = tostring(g.Name), Where = "lobby", Seconds = SECONDS, Width = 190,
			Progress = { Have = have, Was = math.max(0, gems - banked), Need = need, Text = string.format("%s / %s GEMS", comma(have), comma(need)) },
			Button = if ready then "UNLOCK" else "MARKET", ButtonColor = if ready then "lime" else "blue",
			Aside = if ready then "READY!" else comma(need - gems) .. " TO GO!", AsideLime = ready,
			Abort = blocked,
		})
		if answer == "Action" then
			openMarket()
		end
		if answer ~= "Abort" then
			break
		end
	end
	showing = false
end

-- back by teleport (a new lobby server)
task.spawn(function()
	local ok, data = pcall(function()
		return TeleportService:GetLocalPlayerTeleportData()
	end)
	local banked = if ok and typeof(data) == "table" and typeof((data :: any).WH_Banked) == "number" then math.floor((data :: any).WH_Banked) else 0
	local by = if ok and typeof(data) == "table" then (data :: any).WH_BankedBy else nil
	if banked <= 0 and typeof(by) == "table" and typeof(by[tostring(player.UserId)]) == "number" then
		banked = math.floor(by[tostring(player.UserId)])
	end
	show(banked)
end)

-- back in the same server: the gems gained since the heist began
local gemsAtStart: number? = nil
player:GetAttributeChangedSignal("InGame"):Connect(function()
	if player:GetAttribute("InGame") == true and typeof(player:GetAttribute("Gems")) == "number" then
		gemsAtStart = num("Gems")
	end
end)
player:GetAttributeChangedSignal("InLobby"):Connect(function()
	local start = gemsAtStart
	if player:GetAttribute("InLobby") == true and start then
		gemsAtStart = nil
		local gained = num("Gems") - start
		if gained > 0 then
			task.spawn(show, gained)
		end
	end
end)

-- Studio test: ReplicatedStorage attribute DevLobbyGoal = the gems banked
if RunService:IsStudio() then
	local function dev()
		local v = ReplicatedStorage:GetAttribute("DevLobbyGoal")
		if typeof(v) == "number" and v > 0 then
			task.spawn(show, math.floor(v))
		end
	end
	ReplicatedStorage:GetAttributeChangedSignal("DevLobbyGoal"):Connect(dev)
	dev()
end
