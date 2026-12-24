--!strict
-- PiggyPopShop (Agent A, 2026-12-13, record A-2026-12-13-throwable-slot; user: "aggiungi un altro slot a robux, slot 3, il
-- guanto va al 4 dove hai un chip o qualcosa del genere che lanci sulla pila di cash che ti fa prendere nell area in cui
-- esplode tutte le banconote ... indipendentemente da quanto spazio nell inventario hai e quale tool hai, non dovrebbe
-- costare tanti robux"; approved 2026-12-13, "Sì, procedi": PIGGY POP, 5 R$ for one throw). The server side of the PIGGY
-- POP, a piggy bank in a robber's mask thrown at the cash pile: where it lands it swallows every item within RADIUS studs
-- and pops, and the haul flies to the thrower.
--   * Buy: Remotes.RobuxShop ("Buy", "PiggyPop") -> RobuxShopService asks BuyRefusal (a running heist for this player, the
--     tutorial done, none saved, the save this server's), then opens Roblox's window.
--   * Receipt: ShopPerks.GrantProduct writes one PiggyCredit with the PurchaseId (PlayerData), then AfterGrant tells the
--     player. Unused ones stay saved (next heists too).
--   * Throw: Remotes.PiggyPop ("Throw", eye, aim) from StarterPlayerScripts/PiggyPopClient. Checked here: the heist rules,
--     a saved PIGGY POP, one in the air at a time, GAP s between throws, the eye near the server's head (EYE_TOLERANCE), the
--     aim hits the pile within REACH (else refused, nothing spent). Everyone sees the flight ("Throw").
--   * Burst: SWALLOW s after the landing, VaultSystem.TakeBurst takes every item within RADIUS of the landing point, nearest
--     first, up to MAX_ITEMS, whatever the tool lifts and however full the bag is (the bag may go above its capacity, as
--     with the MAX TOOL; grabs then wait for a deposit). One PiggyCredit is spent only then, and only if something was
--     taken (no yield between the check, the take and the spend). Everyone sees the pop ("Pop"); the haul flies to the
--     thrower through GrabFx (PickupFx, as a tool's pickups).
--   * Player attributes: PiggyCredit (saved ones; nil when none), PiggySlot (the slot shows: the heist rules pass and one is
--     saved or the product is on sale).
-- Studio only: ServerStorage BindableFunction "PiggyPopTest" (player, "show", on) keeps the slot shown without a product;
-- (player, "throw", target) throws from the player's head at target (no eye check); (player, "count", point) how many items
-- a burst there could reach. Credits come from RobuxShopService's ShopTestGrant (the real receipt path).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ShopConfig = require(Shared:WaitForChild("RobuxShopConfig")) :: any
local LifeSystem = require(script.Parent:WaitForChild("LifeSystem")) :: any
local PlayerData = require(script.Parent:WaitForChild("PlayerData")) :: any
local LoopState = require(script.Parent:WaitForChild("LoopState")) :: any
local VaultSystem = require(script.Parent:WaitForChild("VaultSystem")) :: any
local PickupFx = require(script.Parent:WaitForChild("PickupFx")) :: any

local PiggyPopShop = {}
PiggyPopShop.KEY = "PiggyPop" -- RobuxShopConfig item
PiggyPopShop.RADIUS = 10 -- studs around the landing point
PiggyPopShop.MAX_ITEMS = 1000 -- items one burst takes at most (nearest first)
PiggyPopShop.REACH = 40 -- studs, as the DOMINO CHIP
PiggyPopShop.SPEED = 55 -- studs a second in the air
PiggyPopShop.GAP = 2 -- seconds between two throws
PiggyPopShop.SWALLOW = 0.95 -- seconds from the landing to the pop (PiggyPopClient: squash, vortex, inflate, POP)

local IS_STUDIO = RunService:IsStudio()
local EYE_TOLERANCE = 12 -- studs (ToolSystem's: latency while moving; a character is client-owned anyway)
local BATCH = 64 -- GrabFx items per message (ToolSystem's)
local BATCH_GAP = 0.07

local lastThrow: { [Player]: number } = {}
local lastAsk: { [Player]: number } = {}
local flying: { [Player]: boolean } = {}
local studioShow: { [Player]: boolean } = {}
local remote: RemoteEvent? = nil

local function onSale(): boolean
	local it = ShopConfig.ByKey[PiggyPopShop.KEY]
	return it ~= nil and ShopConfig.OnSale(it)
end

local function setAttr(player: Player, name: string, value: any)
	if player:GetAttribute(name) ~= value then
		player:SetAttribute(name, value)
	end
end

-- the heist is on for this player and the tutorial done (MaxToolShop's rule)
local function heistRefusal(player: Player): string?
	if player:GetAttribute("InLobby") == true or player:GetAttribute("InGame") ~= true or not LifeSystem.IsStarted(player) then
		return "The PIGGY POP is for the heist"
	elseif LifeSystem.IsOut(player) or player:GetAttribute("Downed") == true then
		return "You are out: the PIGGY POP is for the heist"
	elseif LifeSystem.IsGameOver() or LoopState.IsCompleted() then
		return "The heist is over"
	end
	local tut = player:GetAttribute("TutStep")
	if typeof(tut) == "number" and tut > 0 then
		return "Finish the tutorial first"
	end
	return nil
end

-- the prompt-time rule (RobuxShopService "Buy"); nil = Roblox's window may open
function PiggyPopShop.BuyRefusal(player: Player): string?
	if not onSale() then
		return "Not for sale yet"
	end
	local why = heistRefusal(player)
	if why then
		return why
	elseif PlayerData.GetPiggyCredit(player) > 0 then
		return "You have a PIGGY POP: press its slot to throw it"
	elseif not PlayerData.CanSpend(player) then
		return "Purchases wait until your progress is saved"
	end
	return nil
end

local function publish(player: Player)
	if not player.Parent then
		return
	end
	local credit = PlayerData.GetPiggyCredit(player)
	setAttr(player, "PiggyCredit", if credit > 0 then credit else nil)
	local show = heistRefusal(player) == nil and (credit > 0 or onSale() or studioShow[player] == true)
	setAttr(player, "PiggySlot", if show then true else nil)
end

-- after ShopPerks.GrantProduct saved a PIGGY POP with its PurchaseId (never before that write)
function PiggyPopShop.AfterGrant(player: Player)
	if not player.Parent then
		return
	end
	publish(player)
	if heistRefusal(player) == nil then
		LoopState.Notify(player, "PIGGY POP READY! THROW IT AT THE CASH", "good")
	else
		LoopState.Notify(player, "PIGGY POP SAVED: THROW IT IN A HEIST", "good")
	end
end

-- the haul flies to the thrower (ToolSystem's sendPickups: GrabFx in batches; the others get PickupFx's light message)
local function sendPickups(player: Player, taken: { CFrame }, kinds: { string })
	PickupFx.ToOthers(player, taken, kinds)
	local index, batch = 1, 0
	while index <= #taken do
		local cfs, kds = {}, {}
		for i = index, math.min(#taken, index + BATCH - 1) do
			table.insert(cfs, taken[i])
			table.insert(kds, kinds[i])
		end
		index += BATCH
		if batch == 0 then
			PickupFx.ToGrabber(player, cfs, kds, nil)
		else
			task.delay(batch * BATCH_GAP, function()
				if player.Parent then
					PickupFx.ToGrabber(player, cfs, kds, nil)
				end
			end)
		end
		batch += 1
	end
end

local function refuse(player: Player, why: string)
	local r = remote
	if r and player.Parent then
		r:FireClient(player, "Refused", why)
	end
end

local function pileHit(eye: Vector3, aim: Vector3): RaycastResult?
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { VaultSystem.GetMountainFolder() }
	return workspace:Raycast(eye, aim * PiggyPopShop.REACH, params)
end

local function burst(player: Player, at: Vector3)
	flying[player] = nil
	if not player.Parent then
		return
	end
	local r = remote
	-- no yield from here to the spend
	if heistRefusal(player) ~= nil or PlayerData.GetPiggyCredit(player) <= 0 then
		if r then
			r:FireAllClients("Pop", player, { At = at, Count = 0 })
		end
		publish(player)
		return
	end
	local taken, kinds = VaultSystem.TakeBurst(player, at, PiggyPopShop.RADIUS, PiggyPopShop.MAX_ITEMS)
	if #taken > 0 and not PlayerData.TakePiggyCredit(player) then
		warn("[PiggyPop] a burst could not spend its PiggyCredit") -- (cannot happen: checked above with no yield)
	end
	if r then
		r:FireAllClients("Pop", player, { At = at, Count = #taken })
	end
	publish(player)
	if #taken == 0 then
		LoopState.Notify(player, "NOTHING THERE: YOUR PIGGY POP IS KEPT", "info")
		return
	end
	sendPickups(player, taken, kinds)
	LoopState.Notify(player, string.format("PIGGY POP! +%d ITEMS", #taken), "good")
	task.spawn(function()
		local ok, Analytics = pcall(require, script.Parent:WaitForChild("Analytics", 5) :: ModuleScript)
		if ok and Analytics and Analytics.Value then
			pcall(Analytics.Value, player, "PiggyPop", #taken)
		end
	end)
end

-- a validated throw from `eye` along `aim` (unit); false + why when refused (nothing spent)
local function throw(player: Player, eye: Vector3, aim: Vector3): (boolean, string?)
	local why = heistRefusal(player)
	if why then
		return false, why
	end
	if PlayerData.GetPiggyCredit(player) <= 0 then
		return false, "No PIGGY POP: press its slot to buy one"
	end
	if flying[player] then
		return false, nil
	end
	local now = os.clock()
	if now - (lastThrow[player] or -math.huge) < PiggyPopShop.GAP - 0.25 then
		return false, nil
	end
	local hit = pileHit(eye, aim)
	if not hit then
		return false, "Aim at the cash pile"
	end
	lastThrow[player] = now
	flying[player] = true
	local from = eye + aim * 1.5 + Vector3.new(0, -0.6, 0)
	local landAt = hit.Position
	local flight = math.clamp((landAt - from).Magnitude / PiggyPopShop.SPEED, 0.25, 1.2)
	local r = remote
	if r then
		r:FireAllClients("Throw", player, { From = from, To = landAt, Time = flight })
	end
	task.delay(flight + PiggyPopShop.SWALLOW, burst, player, landAt)
	return true, nil
end

local function finite(v: Vector3): boolean
	return v.X == v.X and v.Y == v.Y and v.Z == v.Z and math.abs(v.X) < 1e6 and math.abs(v.Y) < 1e6 and math.abs(v.Z) < 1e6
end

local function headOf(player: Player): Vector3?
	local character = player.Character
	local head = character and character:FindFirstChild("Head")
	return if head and head:IsA("BasePart") then head.Position else nil
end

local function watch(player: Player)
	publish(player)
end
Players.PlayerAdded:Connect(watch)
for _, p in Players:GetPlayers() do
	task.spawn(watch, p)
end
Players.PlayerRemoving:Connect(function(p)
	lastThrow[p] = nil
	lastAsk[p] = nil
	flying[p] = nil
	studioShow[p] = nil
end)

-- keeps the slot's attributes current (the heist's state has no single signal; MaxToolShop's clock)
task.spawn(function()
	while true do
		task.wait(0.25)
		for _, player in Players:GetPlayers() do
			publish(player)
		end
	end
end)

task.spawn(function()
	local remotes = ReplicatedStorage:WaitForChild("Remotes", math.huge)
	local r = remotes:FindFirstChild("PiggyPop")
	if not r then
		r = Instance.new("RemoteEvent")
		r.Name = "PiggyPop"
		r.Parent = remotes
	end
	remote = r :: RemoteEvent;
	-- lihfolk-ignore: remote-unvalidated-args (kind is compared to "Throw" on the first line; eye / aim are typeof-checked)
	(r :: RemoteEvent).OnServerEvent:Connect(function(player: Player, kind: unknown, eye: unknown, aim: unknown)
		if kind ~= "Throw" or typeof(eye) ~= "Vector3" or typeof(aim) ~= "Vector3" then
			return
		end
		local t = os.clock()
		if t - (lastAsk[player] or -math.huge) < 0.2 then
			return
		end
		lastAsk[player] = t
		if not finite(eye) or not finite(aim) or aim.Magnitude < 0.5 then
			return
		end
		local head = headOf(player)
		if not head or (eye - head).Magnitude > EYE_TOLERANCE then
			return
		end
		local ok, why = throw(player, eye, aim.Unit)
		if not ok and why then
			refuse(player, why)
		end
	end)
end)

if IS_STUDIO then
	local f = Instance.new("BindableFunction")
	f.Name = "PiggyPopTest"
	f.OnInvoke = function(player: Player, action: string, arg: any)
		if action == "show" then
			studioShow[player] = if arg then true else nil
			publish(player)
			return true
		elseif action == "throw" and typeof(arg) == "Vector3" then
			local head = headOf(player)
			if not head then
				return false, "no head"
			end
			return throw(player, head, (arg - head).Unit)
		elseif action == "count" and typeof(arg) == "Vector3" then
			return VaultSystem.CountBurst(arg, PiggyPopShop.RADIUS)
		end
		return false, "unknown action"
	end
	f.Parent = game:GetService("ServerStorage")
end

return PiggyPopShop
