--!strict
-- TalentService (Agent B, 2026-11-18, record B-2026-11-18-gem-skill-tree): "Talenti della banda" (gem skill tree) and the
-- saved gems. Makes Remotes/Talents (client -> server: ("Buy" | "Equip", node id); server -> client: ("Result", ok, text,
-- id)), starts PlayerData (DataStore) and wires TalentSystem into the game's systems through their hooks (each hook does
-- nothing until set here).
-- (B, 2026-12-15, record B-2026-12-15-classes) the CLASSES' perks use the same hooks (TalentSystem reads the active class
-- from Systems/ClassSystem when each hook runs): the bag in the capacity composite, plus one collect hook and one stat
-- bonus registered here once per server (a second PlayerData.OnLoaded adds nothing); a class change re-applies the bag
-- capacity and the walk speed.
-- (B, 2026-12-17, record B-2026-12-17-classes-stronger) the class SIGNATURES: a class change starts them over
-- (TalentSystem.ClassReset), BagSpace feeds the RUNNER's GETAWAY, ClassTick runs SAFE CRACKED and THE PLAN every 0.25 s,
-- and every deposit goes through TalentSystem.ClassDeposit inside 2x MONEY's extra-pay hook (HOT DROP adds to 2x MONEY;
-- neither replaces the other; GETAWAY sees an emptied bag there).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Systems = script.Parent:WaitForChild("Systems")
local LoopState = require(Systems.LoopState)
local VaultSystem = require(Systems.VaultSystem)
local LifeSystem = require(Systems.LifeSystem)
local EnemySystem = require(Systems.EnemySystem)
local EventSystem = require(Systems.EventSystem)
local PlayerData = require(Systems.PlayerData)
local TalentSystem = require(Systems.TalentSystem)

local remotes = ReplicatedStorage:WaitForChild("Remotes", math.huge)
local remote = Instance.new("RemoteEvent")
remote.Name = "Talents"
remote.Parent = remotes
TalentSystem.Init(remote)

-- effects
-- Doppio fondo, times the BIG BAG pass (B, 2026-11-21, record B-2026-11-21-robux-shop-prices-perks: every bag x2)
local ShopPerks = require(Systems.ShopPerks)
-- (B, 2026-12-15) the class's bag perk (BAGMAN, SAFECRACKER) on top (on every bag since B 2026-12-17)
LoopState.SetCapacityBonus(function(p: Player): number
	return TalentSystem.ClassCapacity(p, ShopPerks.BagMultiplier(p) * (1 + TalentSystem.CapacityBonus(p)) - 1)
end)
VaultSystem.SetCollectHook(TalentSystem.OnCollected) -- Raccolta fortunata, Effetto domino, Mani d'oro, Adrenalina
LifeSystem.SetTalentHooks(TalentSystem.Regen, TalentSystem.Lethal) -- Secondo fiato, Ultima possibilita
-- Adrenalina: who fought in a raid (an enemy hit taken, or a hit given to an enemy that went down)
LifeSystem.OnHurt(TalentSystem.NoteFight)
EnemySystem.OnKO(function(e: any)
	for p in e.Damagers or {} do
		TalentSystem.NoteFight(p)
	end
end)
EventSystem.OnEventStart(TalentSystem.EventStarted)
EventSystem.OnEventEnd(TalentSystem.EventEnded)
-- classes (B, 2026-12-15): items per take and THE PLAN; tokens and burn (walk speed and guard steal are inside
-- TalentSystem.WalkSpeed / StealShare)
VaultSystem.AddCollectHook(TalentSystem.ClassCollected)
LoopState.AddStatBonus(TalentSystem.ClassStatBonus)
local function watchClass(player: Player)
	player:GetAttributeChangedSignal("Class"):Connect(function()
		LoopState.Republish(player) -- the bag capacity
		TalentSystem.ApplyWalkSpeed(player)
		TalentSystem.ClassReset(player) -- (B, 2026-12-17) the signatures start over
	end)
	player:GetAttributeChangedSignal("BagSpace"):Connect(function()
		TalentSystem.ClassBagChanged(player) -- (B, 2026-12-17) GETAWAY
	end)
	task.defer(TalentSystem.ClassReset, player) -- (B, 2026-12-17) a class set before this ran: its counter shows too
end
Players.PlayerAdded:Connect(watchClass)
for _, p in Players:GetPlayers() do
	watchClass(p)
end

-- saved gems: every change of the match's gems goes to the profile; a loaded profile sets them
LoopState.OnGemsChanged(PlayerData.SetGems)
PlayerData.OnLoaded(TalentSystem.Loaded)
PlayerData.Start()
-- the Robux passes' and products' effects (B, 2026-11-21): 2x TOKENS / MONEY, boosts, INSTANT BURN, AUTO SELL / GRAB, VIP
ShopPerks.Init()
-- (B, 2026-12-17) HOT DROP on top of 2x MONEY: MachineSystem has one extra-pay hook, so both go through it, summed
local MachineSystem = require(Systems.MachineSystem)
MachineSystem.SetPerkHooks(function(p: Player, count: number, spots: number): number
	return ShopPerks.ExtraPay(p) + TalentSystem.ClassDeposit(p, count, spots)
end, ShopPerks.Instant)
-- (B, 2026-12-17) SAFE CRACKED's charge and THE PLAN's clock
-- (B, 2026-12-19, pre-publish: no Update 1 on live) only with UPDATE 1 (ReleaseFlags.Update1): ClassTick is class work only
local UPDATE1 = (require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ReleaseFlags")) :: any).Update1 == true -- (B, 2026-12-19, pre-publish: no Update 1 on live)
task.spawn(function()
	if not UPDATE1 then
		return -- (B, 2026-12-19, pre-publish: no Update 1 on live) no classes: no signature timers
	end
	local last = os.clock()
	while true do
		task.wait(0.25)
		local now = os.clock()
		local ok, err = pcall(TalentSystem.ClassTick, math.min(now - last, 1))
		if not ok then
			warn("[TalentService] ClassTick: " .. tostring(err))
		end
		last = now
	end
end)

remote.OnServerEvent:Connect(function(player: Player, action: unknown, id: unknown)
	TalentSystem.Request(player, action, id)
end)
Players.PlayerRemoving:Connect(TalentSystem.Forget)
