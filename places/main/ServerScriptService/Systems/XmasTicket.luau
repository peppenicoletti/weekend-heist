--!strict
-- XmasTicket (Agent B, 2026-12-20, Christmas update XU-06, record B-2026-12-20-xmas-build; contracts
-- B-2026-12-18-xmas-contracts Q1 / Q2; the user's U1 / U2 of 2026-12-20; vault 00 Projects/Weekend Heist/Christmas Update
-- 2026 - Master Plan): SANTA'S CHALLENGE's daily ticket. Server only; there is no remote (the clients read attributes).
--   * One ticket per UTC day (it comes back at 00:00 UTC). Saved in Xmas.TicketDay (the UTC day it was taken) and
--     Xmas.TicketMatch ("o:<match>" in play, "u:<match>" used, "r:<match>" given back; <match> = XmasRewards.MatchKey()),
--     changed only through PlayerData.ApplyXmas, saved soon.
--   * Claim (match server, Challenge only): this match again (a rejoin: "o:" / "u:" with this match's key) -> holder,
--     nothing changes; another UTC day than TicketDay -> holder (the ticket is in play); otherwise helper (the user,
--     2026-12-18: no drops, no Challenge pity change, helper pay). IsHolder = the FIRST Claim result of this match for
--     that user id, never changing (even across midnight). "notloaded" is claimed again when the save loads.
--   * Used ("u:") when the Santa fight starts (Use, from Systems/XmasMatch), or at the payout if that ever came first; a
--     holder claimed after that is used at once. (Review fix, 2026-12-20: a game over no longer uses them. U1 says the
--     fight; a crew wiped before it pays nothing, so the tickets come back at the next load.)
--   * (Review fix, 2026-12-20) A HOLDER OF THIS MATCH WHO COMES BACK (rejoin) is checked again at their load: a lobby may
--     have given the ticket back while they were away ("r:", TicketDay 0). Then the ticket is taken again for this match
--     ("o:", or "u:" once the fight started); if today's ticket was spent elsewhere meanwhile, they stay in as a HELPER
--     (IsHolder false from then on). Use does the same check for every holder. Was: still a holder with the ticket free,
--     so one could play two Challenges as holder in a UTC day by closing the client before each fight.
--     (Second review pass) The ticket is taken again for the UTC day of that player's first claim in this match (a
--     drop-out across midnight does not cost the next day's ticket); a save that shows a use elsewhere on that day or a
--     later one makes them a helper. The 30 s tick repeats the check for every holder once the fight started (a use refused
--     while a failed hop's release write ran is retried), and a rejoiner's XmasHelper attribute is set again at the load.
--   * Given back at a load ("r:", TicketDay 0): still "o:<key>" (that player never reached the fight), no payout key
--     "<key>:..." in Xmas.Paid (else it is marked used: a use whose write was lost), and <key> is not this server's own
--     match (a rejoin). Covers a crash, a shutdown, a disconnect and a leave before the fight (the server cannot tell them
--     apart, and nothing is paid before the fight). An Audit entry says why.
--   * U2: the lobby pad refuses a Challenge nobody on it can host (HasHolder: LobbyService's pad side, A's) and so does
--     PLAY AGAIN (Systems/CrewReturn). The match server checks once more (SettleMatch, from LobbyService.stepMatch): a
--     crew whose holder left during the hop plays Blitz, with a notice.
--   * Attributes, only with ReleaseFlags.Update1: XmasChallengeLeft (0 / 1; nil while the save is not this server's to
--     write), XmasChallengeResetsAt (epoch s of the next 00:00 UTC, the clock of workspace:GetServerTimeNow()), XmasHelper
--     (match server, Challenge: true for a helper). Refreshed at the load, after a claim / use / give-back, and on a 30 s
--     tick across midnight.
--   * Nothing at all without ReleaseFlags.Update1 (ModeConfig then has no Challenge either).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ReleaseFlags = require(Shared:WaitForChild("ReleaseFlags")) :: any
local ModeConfig = require(Shared:WaitForChild("Christmas"):WaitForChild("ModeConfig"))
local PlayerData = require(script.Parent:WaitForChild("PlayerData"))
local XmasRewards = require(script.Parent:WaitForChild("XmasRewards"))
local LoopState = require(script.Parent:WaitForChild("LoopState"))

local XmasTicket = {}

local DAY = 86400
local TICK = 30 -- s between the midnight checks
XmasTicket.NoticePad = "NO CHALLENGE LEFT IN THE CREW: PICK BLITZ" -- the pad and PLAY AGAIN (A may reword it)
XmasTicket.NoticeMatch = "NO CHALLENGE LEFT IN THE CREW: BLITZ" -- the match server's fallback

local ON = ReleaseFlags.Update1 == true
local started = false
local firstClaim: { [number]: string } = {} -- user id -> "holder" | "helper": this match's first Claim result
local claimDay: { [number]: number } = {} -- (second review pass) user id -> the UTC day of a holder's ticket in this match
local usedAt: number? = nil -- os.time() of the fight start (or the payout): the tickets in play are used

local function today(): number
	return math.floor(os.time() / DAY)
end

-- "o" | "u" | "r" | "" and the match key of a TicketMatch
local function split(tm: any): (string, string)
	if type(tm) ~= "string" then
		return "", ""
	end
	local pre, key = string.match(tm, "^([our]):(.+)$")
	return pre or "", key or ""
end

local function challengeNow(): boolean
	return ModeConfig.Enabled and ModeConfig.CurrentId() == "Challenge"
end

local function leftOf(x: any): number
	return if x.TicketDay ~= today() then 1 else 0
end

-- the attributes (see the header)
local function publish(player: Player)
	if not ON or not player.Parent then
		return
	end
	local x = PlayerData.GetXmas(player)
	local left: number? = if x then leftOf(x) else nil
	local resets: number? = if x then (today() + 1) * DAY else nil
	if player:GetAttribute("XmasChallengeLeft") ~= left then
		player:SetAttribute("XmasChallengeLeft", left)
	end
	if player:GetAttribute("XmasChallengeResetsAt") ~= resets then
		player:SetAttribute("XmasChallengeResetsAt", resets)
	end
end

local function notify(player: Player, text: string)
	if player.Parent then
		LoopState.Notify(player, text, "bad")
	end
end

-- { left = 0 | 1, resetsAt = epoch s } or nil while the save is not this server's to write. Never yields.
function XmasTicket.ChallengeAvailable(player: Player): { left: number, resetsAt: number }?
	if not ON then
		return nil
	end
	local x = PlayerData.GetXmas(player)
	if not x then
		return nil
	end
	return { left = leftOf(x), resetsAt = (today() + 1) * DAY }
end

-- true when at least one of `players` has a ticket left today (a save that is not this server's to write counts as
-- none). Never yields. The pad (SetSize and the countdown) and PLAY AGAIN ask this.
function XmasTicket.HasHolder(players: { Player }): boolean
	if not ON or type(players) ~= "table" then
		return false
	end
	for _, p in players do
		if typeof(p) == "Instance" and p:IsA("Player") and p.Parent then
			local a = XmasTicket.ChallengeAvailable(p)
			if a and a.left > 0 then
				return true
			end
		end
	end
	return false
end

-- true once no save of `players` is still loading (the match server waits for them before SettleMatch)
function XmasTicket.SavesReady(players: { Player }): boolean
	for _, p in players do
		if p.Parent and PlayerData.Mode(p) == "Loading" then
			return false
		end
	end
	return true
end

-- (match server, Challenge) "holder" | "helper" | "notloaded" (see the header). Never yields; saves soon.
function XmasTicket.Claim(player: Player): string
	if not ON then
		return "notloaded"
	end
	local key = XmasRewards.MatchKey()
	local day = today()
	local result = "notloaded"
	local wrote = false
	local tday = day -- the UTC day of the ticket this holder plays on
	local changed = PlayerData.ApplyXmas(player, function(d: any): boolean
		local x = d.Xmas
		local pre, k = split(x.TicketMatch)
		if k == key and (pre == "o" or pre == "u") then
			result = "holder" -- this match again (a rejoin): nothing new is taken
			tday = x.TicketDay
			if usedAt and pre == "o" then
				x.TicketMatch = "u:" .. key
				wrote = true
				return true
			end
			return false
		end
		if x.TicketDay ~= day then
			result = "holder"
			x.TicketDay = day
			x.TicketMatch = (if usedAt then "u:" else "o:") .. key
			wrote = true
			return true
		end
		result = "helper"
		return false
	end)
	if wrote and not changed then
		result = "notloaded" -- the draft was refused: nothing was taken
	end
	if result == "notloaded" then
		return result
	end
	if changed then
		PlayerData.SaveSoon(player)
	end
	local uid = player.UserId
	if firstClaim[uid] == nil then
		firstClaim[uid] = result
		if result == "holder" then
			claimDay[uid] = tday
		end
	end
	if challengeNow() then
		player:SetAttribute("XmasHelper", firstClaim[uid] ~= "holder")
	end
	publish(player)
	return result
end

-- (match server) the first Claim result of this match was "holder" (payout and drops). Never yields.
function XmasTicket.IsHolder(player: Player): boolean
	return firstClaim[player.UserId] == "holder"
end

-- (match server, stepMatch, once the crew's saves loaded: SavesReady) claims each arrived member: "Challenge" when at
-- least one is a holder, else "Blitz" and the notice (a holder left during the hop). Never yields.
function XmasTicket.SettleMatch(here: { Player }): string
	if not ON then
		return "Blitz"
	end
	local results: { [Player]: string } = {}
	local any = false
	for _, p in here do
		if p.Parent then
			local r = XmasTicket.Claim(p)
			results[p] = r
			if r == "holder" then
				any = true
			end
		end
	end
	if any then
		for p, r in results do
			if r ~= "notloaded" then
				p:SetAttribute("XmasHelper", r ~= "holder")
			end
		end
		print("[XmasTicket] SANTA'S CHALLENGE: a ticket holder is in the crew")
		return "Challenge"
	end
	for p in results do
		notify(p, XmasTicket.NoticeMatch)
	end
	warn("[XmasTicket] no ticket holder arrived: the crew plays Blitz")
	return "Blitz"
end

-- (match server, Challenge; review fix 2026-12-20) a holder of this match: their save must say so ("o:" / "u:" with this
-- match's key). If a lobby gave the ticket back meanwhile (a rejoin), it is taken again (TicketDay = the UTC day of their
-- first claim in this match, "o:" or "u:" once the fight started); if the save shows a use in another match on that day or
-- later, the player becomes a helper. A save that is not writable changes nothing (checked again at the next load and by
-- the 30 s tick once the fight started). Never yields; saves soon.
local function recheckHolder(player: Player)
	local uid = player.UserId
	if firstClaim[uid] ~= "holder" then
		return
	end
	local key = XmasRewards.MatchKey()
	local day = claimDay[uid] or today() -- (second review pass) the day of this holder's first claim here
	local what = ""
	local changed = PlayerData.ApplyXmas(player, function(d: any): boolean
		local x = d.Xmas
		local pre, k = split(x.TicketMatch)
		if k == key and (pre == "o" or pre == "u") then
			if usedAt and pre == "o" then
				x.TicketMatch = "u:" .. key
				what = "used"
				return true
			end
			return false
		end
		if (tonumber(x.TicketDay) or 0) < day then -- given back (0): taken again for that day
			x.TicketDay = day
			x.TicketMatch = (if usedAt then "u:" else "o:") .. key
			what = "retaken"
			return true
		end
		what = "helper" -- a use elsewhere on that day or a later one: never overwritten
		return false
	end)
	if what == "helper" then
		firstClaim[uid] = "helper"
		claimDay[uid] = nil
		if challengeNow() and player.Parent then
			player:SetAttribute("XmasHelper", true)
		end
		PlayerData.AddAudit(player, "ticket", "Santa's Challenge: back in the match as a helper (the ticket of the claim day or a later one was spent in another match)")
	elseif changed and what == "retaken" then
		PlayerData.AddAudit(player, "ticket", "Santa's Challenge ticket taken again: back in the match after a give-back (" .. string.sub(key, 1, 40) .. ")")
	end
	if changed then
		PlayerData.SaveSoon(player)
	end
	publish(player)
end

-- (match server, Challenge) the tickets in play are used: the Santa fight starts ("fight"), or the payout ("payout") if
-- it ever came first. Later holders are used at their Claim. Never yields.
function XmasTicket.Use(why: string)
	if not ON or usedAt or not challengeNow() then
		return
	end
	usedAt = os.time()
	for _, p in Players:GetPlayers() do
		if firstClaim[p.UserId] == "holder" then
			recheckHolder(p) -- usedAt is set: "o:" becomes "u:", and a given-back ticket is taken again as used
		end
	end
	print("[XmasTicket] the tickets in play are used (" .. tostring(why) .. ")")
end

-- at a load: a ticket left in play by another match comes back (see the header)
local function giveBack(player: Player)
	local key = XmasRewards.MatchKey()
	local what: string? = nil
	local match = ""
	local changed = PlayerData.ApplyXmas(player, function(d: any): boolean
		local x = d.Xmas
		local pre, k = split(x.TicketMatch)
		if pre ~= "o" or k == "" or k == key then
			return false
		end
		match = k
		local prefix = k .. ":"
		for _, pk in x.Paid do
			if string.sub(pk, 1, #prefix) == prefix then
				x.TicketMatch = "u:" .. k
				what = "used"
				return true
			end
		end
		x.TicketMatch = "r:" .. k
		x.TicketDay = 0
		what = "back"
		return true
	end)
	if not changed then
		return
	end
	if what == "back" then
		PlayerData.AddAudit(player, "ticket", "Santa's Challenge ticket given back: left before the fight (" .. string.sub(match, 1, 40) .. ")")
	else
		PlayerData.AddAudit(player, "ticket", "Santa's Challenge ticket marked used: that match paid (" .. string.sub(match, 1, 40) .. ")")
	end
	PlayerData.SaveSoon(player)
end

local function onLoaded(player: Player)
	if not player.Parent then
		return
	end
	if PlayerData.CanSpend(player) then
		giveBack(player)
		if challengeNow() and player:GetAttribute("InGame") == true and firstClaim[player.UserId] == nil then
			XmasTicket.Claim(player) -- "notloaded" before, or a late joiner
		elseif challengeNow() then
			recheckHolder(player) -- (review fix) a holder who comes back: see the header
			local fc = firstClaim[player.UserId]
			if fc ~= nil and player.Parent then
				player:SetAttribute("XmasHelper", fc ~= "holder") -- (second review pass) a rejoiner's new Player instance
			end
		end
	end
	publish(player)
end

-- once, from ServerScriptService/XmasService (every server, Update1 on)
function XmasTicket.Start()
	if started or not ON then
		return
	end
	started = true
	PlayerData.OnLoaded(function(player: Player)
		onLoaded(player)
	end)
	local function watch(p: Player)
		p:GetAttributeChangedSignal("InGame"):Connect(function()
			if p:GetAttribute("InGame") == true and challengeNow() and firstClaim[p.UserId] == nil then
				XmasTicket.Claim(p) -- a late joiner (never turns a Blitz back into a Challenge)
			end
		end)
	end
	Players.PlayerAdded:Connect(watch)
	for _, p in Players:GetPlayers() do
		watch(p)
	end
	-- (review fix, 2026-12-20) no LifeSystem.OnGameOver -> Use("gameover") any more: see the header
	task.spawn(function()
		local lastDay = today()
		while true do
			task.wait(TICK)
			local d = today()
			if d ~= lastDay then
				lastDay = d
				for _, p in Players:GetPlayers() do
					publish(p)
				end
			end
			-- (second review pass) once the fight started, every holder's save must say "u:<this match>": a use refused while
			-- a failed hop's release write ran (PlayerData refuses ApplyXmas then) is done now. A no-op when it already says so.
			if usedAt and challengeNow() then
				for _, p in Players:GetPlayers() do
					if firstClaim[p.UserId] == "holder" and PlayerData.CanSpend(p) then
						recheckHolder(p)
					end
				end
			end
		end
	end)
end

-- unit tests only
XmasTicket._Test = {
	split = split,
	today = today,
	reset = function()
		table.clear(firstClaim)
		table.clear(claimDay)
		usedAt = nil
	end,
	giveBack = giveBack,
	recheckHolder = recheckHolder,
	setHolder = function(uid: number, r: string?, day: number?)
		firstClaim[uid] = r
		claimDay[uid] = day
	end,
	setUsed = function(t: number?)
		usedAt = t
	end,
}

return XmasTicket
