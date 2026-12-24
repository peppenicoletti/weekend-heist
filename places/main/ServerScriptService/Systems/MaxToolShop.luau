--!strict
-- MaxToolShop (Agent A, 2026-12-04, record A-2026-12-03-eight-item-list, item 7; user: "add slot for max tool for tot
-- seconds", then 15 Robux and 60 s; mockup OKed 2026-12-04, "the slot should be on the right, when you have no gun its
-- the second slot, if you have the gun its the third"). MAX TOOL = the game's best tool, the JACKPOT GAUNTLET, lent for
-- MaxToolShop.SECONDS from the moment it starts:
--   * Buy: Remotes.RobuxShop ("Buy", "MaxTool") -> RobuxShopService asks BuyRefusal (prompt-time rules: the heist is on for
--     this player, not in the tutorial, the Gauntlet not owned, no MAX TOOL running, none saved, the save this server's),
--     then opens Roblox's window. Nothing is refused at receipt time.
--   * Receipt: ShopPerks.GrantProduct writes one MaxToolCredit with the PurchaseId (PlayerData), then AfterGrant starts
--     it when the player can use it now; else it stays saved and the slot offers USE (Remotes.MaxTool "Use").
--   * The lend (ToolSystem.Lend): never owned (not in ToolsOwned, not saved, not in a heist save: LoopState keeps the own
--     tool there). Player attributes: LentTool, LentUntil (server time), OwnTool (the tool the player carries: Advisor,
--     HUD and UpgradeSystem read it while LentTool is set), MaxToolCredit (saved ones), MaxToolSlot (the slot shows).
--     Remotes.MaxTool ("Use") puts the lent tool in hand (the weapon away), ("Own") the player's own tool.
--   * It ends at LentUntil (the own tool comes back in hand), when the heist ends for the player (lobby, out, game over,
--     won), when the player buys the Gauntlet (it then stays in hand, owned), or when they leave.
--   * (2026-12-11, record A-2026-12-11-maxtool-unlimited-bag-funnels; user: "quando uno compra il guanto ha spazio infinito
--     nello zaino") while it runs the bag has no limit: LoopState.SetBagUnlimited (lends[player], so it cannot change in
--     the middle of a take) and the player attribute BagUnlimited for the clients (MountainGrab, ToolController, HUD,
--     BurnMachineAnimator, PassAdvisor). The bag keeps what it took; past its capacity, grabs wait for a deposit.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ShopConfig = require(Shared:WaitForChild("RobuxShopConfig")) :: any
local LifeSystem = require(script.Parent:WaitForChild("LifeSystem")) :: any
local PlayerData = require(script.Parent:WaitForChild("PlayerData")) :: any
local LoopState = require(script.Parent:WaitForChild("LoopState")) :: any
local ToolSystem = require(script.Parent:WaitForChild("ToolSystem")) :: any
local WeaponSystem = require(script.Parent:WaitForChild("WeaponSystem")) :: any

local MaxToolShop = {}
-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) ReleaseFlags.RackV2: no bags, so the notices below name no bag (the
-- lend lifts LoopState's carried capacity, the tool's now: BagUnlimited as before)
local RACK_V2 = (require(Shared:WaitForChild("ReleaseFlags")) :: any).RackV2 == true
MaxToolShop.KEY = "MaxTool" -- RobuxShopConfig item
MaxToolShop.TOOL = "JackpotGauntlet" -- the tool lent
MaxToolShop.SECONDS = 60

type Lend = { Until: number, Tool: string, Own: string, Seen: number? }
local lends: { [Player]: Lend } = {}
local lastAsk: { [Player]: number } = {}
-- (2026-12-11) the bag has no limit while a lend runs (see the header)
LoopState.SetBagUnlimited(function(player: Player): boolean
	return lends[player] ~= nil
end)

local function onSale(): boolean
	local it = ShopConfig.ByKey[MaxToolShop.KEY]
	return it ~= nil and ShopConfig.OnSale(it)
end

local function setAttr(player: Player, name: string, value: any)
	if player:GetAttribute(name) ~= value then
		player:SetAttribute(name, value)
	end
end

-- the heist is on for this player (ShopPerks.TokenPackRefusal's rule, without requiring ShopPerks) and the tutorial done
-- running = true: the clock's check for a lend already on (A, 2026-12-16, record A-2026-12-16-fix-mechanics, HEIST-1: a
-- knock-down no longer ends a paid lend; it only stops buying and starting one)
local function heistRefusal(player: Player, running: boolean?): string?
	if player:GetAttribute("InLobby") == true or player:GetAttribute("InGame") ~= true or not LifeSystem.IsStarted(player) then
		return "The MAX TOOL is for the heist"
	elseif LifeSystem.IsOut(player) or (not running and player:GetAttribute("Downed") == true) then -- (A, 2026-12-15, popup pacing: knocked out, the
		-- REVIVE card is the only offer, as PiggyPopShop does)
		return "You are out: the MAX TOOL is for the heist"
	elseif LifeSystem.IsGameOver() or LoopState.IsCompleted() then
		return "The heist is over"
	end
	local tut = player:GetAttribute("TutStep")
	if typeof(tut) == "number" and tut > 0 then
		return "Finish the tutorial first"
	end
	return nil
end

local function ownsGauntlet(player: Player): boolean
	local ok, v = pcall(ToolSystem.Owns, player, MaxToolShop.TOOL)
	return ok and v == true
end

-- why a MAX TOOL cannot start now (a saved one or a new purchase); nil = it can
local function startRefusal(player: Player): string?
	if ownsGauntlet(player) then
		return "You own the JACKPOT GAUNTLET already"
	elseif lends[player] then
		return "Your MAX TOOL is on"
	end
	return heistRefusal(player)
end

-- the prompt-time rule (RobuxShopService "Buy"); nil = Roblox's window may open
function MaxToolShop.BuyRefusal(player: Player): string?
	if not onSale() then
		return "Not for sale yet"
	end
	local why = startRefusal(player)
	if why then
		return why
	elseif PlayerData.GetMaxToolCredit(player) > 0 then
		return "You have a MAX TOOL saved: press its slot to use it"
	elseif not PlayerData.CanSpend(player) then
		return "Purchases wait until your progress is saved"
	end
	return nil
end

local function publish(player: Player)
	if not player.Parent then
		return
	end
	local credit = PlayerData.GetMaxToolCredit(player)
	setAttr(player, "MaxToolCredit", if credit > 0 then credit else nil)
	local l = lends[player]
	setAttr(player, "LentUntil", if l then l.Until else nil)
	setAttr(player, "OwnTool", if l then l.Own else nil)
	setAttr(player, "LentTool", if l then l.Tool else nil)
	setAttr(player, "BagUnlimited", if l then true else nil) -- (2026-12-11) the clients' mirror of LoopState.IsBagUnlimited
	local show = l ~= nil or (startRefusal(player) == nil and (credit > 0 or onSale()))
	setAttr(player, "MaxToolSlot", if show then true else nil)
end

-- the lent tool in hand (the weapon away)
local function holdLent(player: Player)
	local l = lends[player]
	if not l then
		return
	end
	pcall(WeaponSystem.SetOut, player, false)
	ToolSystem.Equip(player, l.Tool)
end

-- one saved MAX TOOL started now. No yield between the checks, the lend and the take, so a saved one is never spent
-- without the lend.
local function start(player: Player): boolean
	if startRefusal(player) ~= nil or PlayerData.GetMaxToolCredit(player) <= 0 then
		return false
	end
	if not ToolSystem.Lend(player, MaxToolShop.TOOL) then
		return false
	end
	if not PlayerData.TakeMaxToolCredit(player) then
		ToolSystem.Lend(player, nil)
		return false
	end
	local own = LoopState.GetTool(player)
	lends[player] = {
		Until = workspace:GetServerTimeNow() + MaxToolShop.SECONDS,
		Tool = MaxToolShop.TOOL,
		Own = if own == MaxToolShop.TOOL then "Hand" else own,
	}
	publish(player) -- (OwnTool and LentTool reach the client with or before the Tool change)
	holdLent(player)
	LoopState.Notify(player, string.format(if RACK_V2 then "MAX TOOL! JACKPOT GAUNTLET + NO CAPACITY LIMIT FOR %d SECONDS"
		else "MAX TOOL! JACKPOT GAUNTLET + NO BAG LIMIT FOR %d SECONDS", MaxToolShop.SECONDS), "good")
	return true
end

-- why: "time" | "owned" | "heist" | "left"
local function stop(player: Player, why: string)
	local l = lends[player]
	if not l then
		return
	end
	lends[player] = nil
	if player.Parent and not ownsGauntlet(player) and LoopState.GetTool(player) == l.Tool then
		if not ToolSystem.Equip(player, l.Own) then
			ToolSystem.Equip(player, 1) -- (the Hand, always owned)
		end
	end
	ToolSystem.Lend(player, nil)
	publish(player)
	if why == "time" then
		if LoopState.GetBagFree(player) < 1 then -- (2026-12-11) the bag above its capacity: grabs wait for a deposit
			LoopState.Notify(player, if RACK_V2 then "MAX TOOL OVER: BURN YOUR LOOT TO GRAB AGAIN" else "MAX TOOL OVER: BURN YOUR BAG TO GRAB AGAIN", "info")
		else
			LoopState.Notify(player, "MAX TOOL OVER: YOUR OWN TOOL IS BACK", "info")
		end
	end
end

-- after ShopPerks.GrantProduct saved a MAX TOOL with its PurchaseId (never before that write)
function MaxToolShop.AfterGrant(player: Player)
	if not player.Parent then
		return
	end
	if not start(player) then
		LoopState.Notify(player, "MAX TOOL SAVED: PRESS ITS SLOT IN A HEIST TO USE IT", "good")
		publish(player)
	end
end

-- Studio tests and other systems: the lend running for this player (nil: none)
function MaxToolShop.Lend(player: Player): Lend?
	return lends[player]
end

local function watch(player: Player)
	publish(player)
	-- another owned tool equipped at the rack during the lend becomes the one that comes back
	player:GetAttributeChangedSignal("Tool"):Connect(function()
		local l = lends[player]
		local tool = player:GetAttribute("Tool")
		if l and typeof(tool) == "string" and tool ~= l.Tool and tool ~= l.Own then
			l.Own = tool
			publish(player)
		end
	end)
end
Players.PlayerAdded:Connect(watch)
for _, p in Players:GetPlayers() do
	task.spawn(watch, p)
end
Players.PlayerRemoving:Connect(function(p)
	lends[p] = nil
	lastAsk[p] = nil
end)

-- the clock: ends what is over, keeps the slot's attributes current (the heist's state has no single signal)
task.spawn(function()
	while true do
		task.wait(0.25)
		local now = workspace:GetServerTimeNow()
		for _, player in Players:GetPlayers() do
			local l = lends[player]
			if l then
				if ownsGauntlet(player) then
					stop(player, "owned")
				elseif heistRefusal(player, true) ~= nil then
					stop(player, "heist")
				elseif player:GetAttribute("Downed") == true then
					-- (A, 2026-12-16, HEIST-1) knocked out: the paid lend waits, its time paused until the revive
					l.Until += now - (l.Seen or now)
				elseif now >= l.Until then
					stop(player, "time")
				end
				if lends[player] == l then
					l.Seen = now
				end
			end
			publish(player)
		end
	end
end)

task.spawn(function()
	local remotes = ReplicatedStorage:WaitForChild("Remotes", math.huge)
	local r = remotes:FindFirstChild("MaxTool")
	if not r then
		r = Instance.new("RemoteEvent")
		r.Name = "MaxTool"
		r.Parent = remotes
	end
	(r :: RemoteEvent).OnServerEvent:Connect(function(player: Player, kind: unknown)
		local t = os.clock()
		if t - (lastAsk[player] or -math.huge) < 0.2 then
			return
		end
		lastAsk[player] = t
		local l = lends[player]
		if kind == "Use" then
			if l then
				holdLent(player)
			elseif PlayerData.GetMaxToolCredit(player) > 0 then
				local why = startRefusal(player)
				if why then
					LoopState.Notify(player, why, "bad")
				else
					start(player)
				end
			end
		elseif kind == "Own" then
			if l and LoopState.GetTool(player) == l.Tool then
				if not ToolSystem.Equip(player, l.Own) then
					ToolSystem.Equip(player, 1)
				end
			end
		end
	end)
end)

-- Studio only: start a MAX TOOL as a receipt would (ServerStorage BindableFunction "MaxToolTest": (player) -> started)
if game:GetService("RunService"):IsStudio() then
	local f = Instance.new("BindableFunction")
	f.Name = "MaxToolTest"
	f.OnInvoke = function(player: Player, seconds: number?)
		if not ToolSystem.Lend(player, MaxToolShop.TOOL) then
			return false
		end
		local own = LoopState.GetTool(player)
		lends[player] = {
			Until = workspace:GetServerTimeNow() + (seconds or MaxToolShop.SECONDS),
			Tool = MaxToolShop.TOOL,
			Own = if own == MaxToolShop.TOOL then "Hand" else own,
		}
		publish(player)
		holdLent(player)
		return true
	end
	f.Parent = game:GetService("ServerStorage")
end

return MaxToolShop
