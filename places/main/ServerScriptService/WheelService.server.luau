--!strict
-- WheelService (Agent B, 2026-11-28, record B-2026-11-28-spin-wheel): the lobby's LUCKY WHEEL (Workspace.Lobby.Wheel;
-- numbers, prizes and odds in Shared.WheelConfig; the wheel's motion and the window in StarterPlayerScripts/WheelClient).
--   * Remote ReplicatedStorage.Remotes.Wheel. Client -> server: "Spin". The server picks the slice with its own Random and
--     the odds of WheelConfig, uses the free spin when it is due (else a bought one) and gives the prize:
--     PlayerData.WheelSpin writes the used spin and the saved part of the prize in one change (then SaveNow); gems go
--     through LoopState (bought: never doubled); a Jackpot Gauntlet already owned becomes WheelConfig.GearOwnedGems.
--     Server -> client: "Result" { Slice, Kind, Amount, Swapped, Source, At, Time, Target, Turns }, "Refused" text.
--   * Player attributes for the clients: WheelSpins (bought spins left), WheelNextFree (os.time of the next free spin),
--     WheelPaid (true only when PolicyService allows paid random items: checked at join, fail closed).
--   * (B, 2026-12-07, record B-2026-12-07-wheel-per-player; user: "la wheel è globale, no deve essere per ogni player
--     ... tutti avranno la possibilita si spinnare la ruota allo stesso tempo, senza che uno guardi l'animazione
--     dell'altro") Every player spins their own wheel: the result goes to that player only (Target = where it stops,
--     degrees clockwise as seen from the front; Turns = full turns before; At = server time of the push), and only their
--     client turns the wall wheel (WheelClient moves the parts locally). Players never wait for each other: the only
--     wait is a player's own spin still turning. The model's attribute Angle (0) is just the rest pose every client
--     starts from; the server no longer writes SpinFrom / SpinTo / SpinAt / SpinTime / SpinBy / SpinSlice.
--   * Buying a spin: the client asks RobuxShopService ("Buy", "WheelSpin"; refused unless WheelPaid); the grant is
--     ShopPerks.GrantProduct (Grant.Spins, written with the receipt).
--   * (B, 2026-12-15, record B-2026-12-15-classes) the PolicyService check moved to Systems/PaidRandomPolicy, the one
--     caller shared with the CLASSES: the same rule (3 tries, fail closed, checked at join); WheelPaid is set from every
--     finished check, so a later recheck (the CLASSES window, at most every 30 s) updates it too. Studio only: the
--     ServerStorage attribute DevPaidRandomRestricted makes every player restricted (WheelPaid false) to test that path.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Systems = script.Parent:WaitForChild("Systems")
local PlayerData = require(Systems:WaitForChild("PlayerData"))
local PaidRandomPolicy = require(Systems:WaitForChild("PaidRandomPolicy")) -- (B, 2026-12-15)
local LoopState = require(Systems:WaitForChild("LoopState"))
local GearSystem = require(Systems:WaitForChild("GearSystem"))
local ShopPerks = require(Systems:WaitForChild("ShopPerks"))
local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("WheelConfig"))

local wheel = workspace:WaitForChild("Lobby"):WaitForChild("Wheel") :: Model
local center = wheel:GetPivot().Position

local remote = Instance.new("RemoteEvent")
remote.Name = "Wheel"
remote.Parent = ReplicatedStorage:WaitForChild("Remotes", math.huge)

local rng = Random.new()
local busyUntil: { [Player]: number } = {} -- os.clock(): this player's own wheel is turning until then
local lastAsk: { [Player]: number } = {}
local notified: { [Player]: number } = {}

local function refuse(player: Player, text: string)
	remote:FireClient(player, "Refused", text)
end

-- the spins on the player's attributes (only when the save is this server's)
-- (B, 2026-11-28, record B-2026-11-28-wheel-compliance) WheelSpins = the spins this player may use now: free ones (won
-- on the wheel, from Daily rewards) plus bought ones only when PolicyService allows paid random items (WheelPaid)
local function publish(player: Player)
	local paid, nextFree, free = PlayerData.WheelState(player)
	if paid == nil or not player.Parent then
		return
	end
	local spins = (free or 0) + (if player:GetAttribute("WheelPaid") == true then paid else 0)
	if player:GetAttribute("WheelSpins") ~= spins then
		player:SetAttribute("WheelSpins", spins)
	end
	if player:GetAttribute("WheelNextFree") ~= nextFree then
		player:SetAttribute("WheelNextFree", nextFree)
	end
end

-- paid random items: allowed only when PolicyService says so; an error is tried again, and never read as allowed
-- (B, 2026-12-15) the check itself is Systems/PaidRandomPolicy; WheelPaid follows every finished check
local function setPaid(player: Player, paid: boolean)
	if player.Parent then
		player:SetAttribute("WheelPaid", paid)
	end
end
PaidRandomPolicy.OnResult(setPaid)

local function checkPolicy(player: Player)
	local paid = PaidRandomPolicy.Check(player)
	if paid ~= nil then
		setPaid(player, paid) -- also when the result was already known (another caller checked first)
	end
end

local function spin(player: Player)
	local now = os.clock()
	if now - (lastAsk[player] or -math.huge) < 0.5 then
		return
	end
	lastAsk[player] = now
	if player:GetAttribute("InLobby") ~= true then
		refuse(player, "The wheel spins in the lobby")
		return
	end
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root or (root.Position - center).Magnitude > Config.Range then
		refuse(player, "Get closer to the wheel")
		return
	end
	if now < (busyUntil[player] or 0) then
		refuse(player, "Your wheel is still spinning!")
		return
	end
	if not PlayerData.CanSpend(player) then
		refuse(player, if PlayerData.Mode(player) == "Loading" then "Your progress is still loading" else "Spins wait until your progress is saved")
		return
	end
	local paid, nextFree, free = PlayerData.WheelState(player)
	local allowPaid = player:GetAttribute("WheelPaid") == true
	local usable = if paid and free then free + (if allowPaid then paid else 0) else 0
	if paid == nil or nextFree == nil or (os.time() < nextFree and usable <= 0) then
		refuse(player, if paid and paid > 0 and not allowPaid then "Bought spins can't be used on this account" else "No spins left")
		return
	end

	-- the prize
	local index = Config.Pick(rng:NextNumber())
	local s = Config.Slices[index]
	local reward: { [string]: any } = { Kind = s.Kind, Amount = s.Amount, Gear = s.Gear }
	local swapped = false
	if s.Kind == "Gear" and s.Gear and GearSystem.Owns(player, s.Gear) then
		reward = { Kind = "Gems", Amount = Config.GearOwnedGems }
		swapped = true
	elseif s.Kind == "Boost" then
		reward.Amount = s.Amount * 60 -- minutes -> seconds of 2x tokens
	end
	if reward.Kind == "Gems" and not LoopState.GetPlayer(player) then
		refuse(player, "Try again in a moment")
		return
	end
	local source = PlayerData.WheelSpin(player, Config.FreeEvery, reward, allowPaid)
	if not source then
		refuse(player, "No spins left")
		return
	end
	if reward.Kind == "Gems" then
		LoopState.AddCurrency(player, 0, reward.Amount, true) -- the profile follows (LoopState.OnGemsChanged)
	elseif reward.Kind == "Gear" then
		GearSystem.Publish(player)
	elseif reward.Kind == "Boost" then
		ShopPerks.Publish(player)
	end
	task.spawn(PlayerData.SaveNow, player)
	publish(player)

	-- this player's wheel: lands inside the slice, never on a peg (the client turns it from wherever its own wheel rests)
	local deg = Config.Degrees
	local target = (-((index - 1) * deg + rng:NextNumber(-0.34, 0.34) * deg)) % 360
	local turns = rng:NextInteger(Config.Turns[1], Config.Turns[2])
	local at = workspace:GetServerTimeNow() + 0.25
	busyUntil[player] = os.clock() + 0.25 + Config.SpinTime + 0.3
	remote:FireClient(player, "Result", {
		Slice = index, Kind = reward.Kind, Amount = reward.Amount, Swapped = swapped, Source = source, At = at, Time = Config.SpinTime,
		Target = target, Turns = turns,
	})

	-- a big prize is told to the rest of the lobby once the wheel stops
	if s.Big and not swapped then
		local who = player.DisplayName
		task.delay(0.25 + Config.SpinTime + 0.5, function()
			for _, p in Players:GetPlayers() do
				if p ~= player and p:GetAttribute("InLobby") == true then
					LoopState.Notify(p, who .. " got " .. s.Name .. " from the PRIZE WHEEL!", "good")
				end
			end
		end)
	end
end

remote.OnServerEvent:Connect(function(player: Player, kind: unknown)
	if kind == "Spin" then
		spin(player)
	end
end)

PlayerData.OnLoaded(function(player: Player)
	publish(player)
end)

local function added(player: Player)
	task.spawn(checkPolicy, player)
end
Players.PlayerAdded:Connect(added)
for _, p in Players:GetPlayers() do
	added(p)
end
Players.PlayerRemoving:Connect(function(player: Player)
	lastAsk[player] = nil
	notified[player] = nil
	busyUntil[player] = nil
end)

-- the attributes follow purchases and the clock; the free spin is announced once per spin while in the lobby
task.spawn(function()
	while true do
		task.wait(1)
		for _, p in Players:GetPlayers() do
			publish(p)
			local _, nextFree = PlayerData.WheelState(p)
			if nextFree and os.time() >= nextFree and p:GetAttribute("InLobby") == true and notified[p] ~= nextFree then
				notified[p] = nextFree
				LoopState.Notify(p, "YOUR FREE WHEEL SPIN IS READY!", "good")
			end
		end
	end
end)
