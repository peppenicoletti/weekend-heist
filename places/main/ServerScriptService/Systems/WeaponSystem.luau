--!strict
-- WeaponSystem (Agent B, 2026-11-16): server side of the ARMORY weapons (ReplicatedStorage.Shared.Weapons.WeaponConfig).
-- Record: agent-coordination tasks/B-2026-11-16-armory-weapons.md. The server is authoritative:
--   * ownership: bought with tokens at the ARMORY rack (WeaponService), for this session like the tools; Studio:
--     ReplicatedStorage attribute DevAllWeapons = true gives everyone every weapon;
--   * the weapon SLOT (user 2026-11-16): one selected weapon (the last bought / equipped at the rack); "Toggle" (Q) puts it
--     in the right hand or away. While it is out the collection tool is hidden and does nothing (ToolSystem.SetHidden),
--     and the Hand does not grab (VaultSystem.Grab checks the attribute WeaponOut);
--   * attacks: swing cooldown / fire delay, magazine and reload are checked here; the server finds where the swing or shot
--     lands and tells every client (WeaponFx) for the effects. DAMAGE (2026-11-16, world events, record
--     B-2026-11-16-world-events): only enemies (guards, the juggernaut: Systems/EnemySystem) take WeaponConfig Damage, never
--     players. A swing hits the nearest enemy inside its Range and Arc (no exact aim needed); a shot hits the enemy its
--     ray meets. WeaponFx then carries Enemy = true and Dmg for the hit marker.
-- Player attributes for the clients: WeaponsOwned ("BaseballBat,Pistol"), Weapon (selected id or ""), WeaponOut,
-- WeaponAmmo (rounds in the magazine, -1 for melee), WeaponReloading.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local WeaponConfig = require(ReplicatedStorage.Shared.Weapons.WeaponConfig)
local WeaponModels = require(ReplicatedStorage.Shared.Weapons.WeaponModels)
local LoopState = require(script.Parent.LoopState)
local ToolSystem = require(script.Parent.ToolSystem)
local EnemySystem = require(script.Parent.EnemySystem)
-- Economy v5 (Agent A, 2026-11-16): prices follow the crew factor (def.Cost, Economy.Track in WeaponConfig); a player who
-- comes back within Economy.RejoinSeconds gets their weapons back (RejoinCache).
local Economy = require(ReplicatedStorage.Shared.Economy)
local ShopPrice = require(ReplicatedStorage.Shared:WaitForChild("ShopPrice")) -- the VIP price (B, 2026-11-21)
local RejoinCache = require(script.Parent.RejoinCache)
-- (B, 2026-12-19, record B-2026-12-18-rack-viewer) Shared/ReleaseFlags.RackV2: the rack viewer's Robux INSTANT of a weapon
-- (Systems/MatchToolShop): Owns, GrantInstant, and BuyOrEquip waits for an open INSTANT window. Off: nothing changes.
local RACK_V2 = (require(ReplicatedStorage.Shared:WaitForChild("ReleaseFlags")) :: any).RackV2 == true

local IS_STUDIO = RunService:IsStudio()
local MAX_EVENTS = 30 -- WeaponUse events accepted per player per second (the AR fires 10 a second)
local FIRE_SLACK = 0.06 -- a swing or shot may arrive this early (network jitter); the next one stays a full delay later
local EYE_TOLERANCE = 12 -- studs between the client's head and the server's (latency while moving)
local COMBO_WINDOW = 1.2 -- seconds: a swing this soon after the last one comes back the other way

type State = {
	Owned: { [string]: boolean },
	Selected: string?,
	Out: boolean,
	Ammo: { [string]: number },
	ReloadUntil: number, -- os.clock() when the reload ends; 0 = not reloading
	ReloadId: string?,
	NextAttack: number,
	LastSwing: number, -- melee combo: swings within COMBO_WINDOW alternate direction (1 = right to left, 2 = back)
	Combo: number,
	Held: Model?,
	Events: number,
	WindowAt: number,
}

local WeaponSystem = {}

local states: { [Player]: State } = {}
local weaponFx: RemoteEvent? = nil
local rng = Random.new()

local function devAll(): boolean
	return IS_STUDIO and ReplicatedStorage:GetAttribute("DevAllWeapons") == true
end

local function owns(st: State, id: string): boolean
	return st.Owned[id] == true or (devAll() and WeaponConfig.ById[id] ~= nil)
end

local function ammoOf(st: State, def: WeaponConfig.WeaponDef): number
	local a = st.Ammo[def.Id]
	return if a then a else (def.MagSize or 0)
end

local function publish(player: Player, st: State)
	local list = {}
	for _, def in WeaponConfig.Weapons do
		if owns(st, def.Id) then
			table.insert(list, def.Id)
		end
	end
	player:SetAttribute("WeaponsOwned", table.concat(list, ","))
	player:SetAttribute("Weapon", st.Selected or "")
	player:SetAttribute("WeaponOut", st.Out)
	local def = if st.Selected then WeaponConfig.ById[st.Selected] else nil
	player:SetAttribute("WeaponAmmo", if def and def.Kind == "Gun" then ammoOf(st, def) else -1)
	player:SetAttribute("WeaponReloading", st.ReloadUntil > 0)
end

local function fire(kind: string, player: Player, id: string, data: { [string]: any })
	if weaponFx then
		weaponFx:FireAllClients(kind, player, id, data)
	end
end

----------------------------------------------------------------------------------------------------
-- Held model (welded to the right hand like the tools: Shared/Tools/ToolModels' grip convention)
----------------------------------------------------------------------------------------------------

local function clearHeld(st: State)
	if st.Held then
		st.Held:Destroy()
		st.Held = nil
	end
end

local function attachHeld(player: Player, st: State)
	clearHeld(st)
	if not st.Out or not st.Selected then
		return
	end
	local character = player.Character
	local hand = if character then (character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm")) else nil
	if not hand or not hand:IsA("BasePart") then
		return
	end
	local model = WeaponModels.Build(st.Selected)
	if not model then
		return
	end
	model.Name = "WH_HeldWeapon"
	model:SetAttribute("WeaponId", st.Selected)
	local grip = hand:FindFirstChild("RightGripAttachment")
	local gripCF = if grip and grip:IsA("Attachment") then grip.WorldCFrame else hand.CFrame * CFrame.new(0, -hand.Size.Y / 2, 0) * CFrame.Angles(math.rad(-90), 0, 0)
	model:PivotTo(gripCF)
	-- rigged weapons (the casino pistol, 2026-11-16): model attributes JointRoot / Joints / Followers. The joints become
	-- Motor6Ds from the root (every client moves their C0: slide recoil, trigger, magazine swap); a follower is welded to
	-- its leader; everything else is welded to the hand
	local rootName = model:GetAttribute("JointRoot")
	local root = if typeof(rootName) == "string" then model:FindFirstChild(rootName) else nil
	local jointed: { [Instance]: boolean } = {}
	local leaderOf: { [Instance]: BasePart } = {}
	if root and root:IsA("BasePart") then
		local joints = model:GetAttribute("Joints")
		if typeof(joints) == "string" then
			for name in joints:gmatch("[^,]+") do
				local p = model:FindFirstChild(name)
				if p and p:IsA("BasePart") then
					local m = Instance.new("Motor6D")
					m.Name = name .. "Joint"
					m.Part0 = root
					m.Part1 = p
					m.C0 = root.CFrame:ToObjectSpace(p.CFrame)
					m.C1 = CFrame.identity
					m:SetAttribute("RestC0", m.C0)
					m.Parent = root
					jointed[p] = true
				end
			end
		end
		local followers = model:GetAttribute("Followers")
		if typeof(followers) == "string" then
			for pair in followers:gmatch("[^,]+") do
				local f, l = pair:match("^(.-)=(.+)$")
				local fp = f and model:FindFirstChild(f)
				local lp = l and model:FindFirstChild(l)
				if fp and lp and fp:IsA("BasePart") and lp:IsA("BasePart") then
					leaderOf[fp] = lp
				end
			end
		end
	end
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			if not jointed[d] then
				local w = Instance.new("WeldConstraint")
				w.Part0 = leaderOf[d] or hand
				w.Part1 = d
				w.Parent = d
			end
			d.Anchored = false
		end
	end
	model.Parent = character
	st.Held = model
end

----------------------------------------------------------------------------------------------------
-- Helpers
----------------------------------------------------------------------------------------------------

local function body(player: Player): (Vector3?, BasePart?)
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	if not character or not root or not root:IsA("BasePart") or not humanoid or humanoid.Health <= 0 then
		return nil, nil
	end
	local head = character:FindFirstChild("Head")
	return (if head and head:IsA("BasePart") then head.Position else root.Position + Vector3.new(0, 1.5, 0)), root
end

local function rayParams(player: Player): RaycastParams
	local p = RaycastParams.new()
	p.FilterType = Enum.RaycastFilterType.Exclude
	p.FilterDescendantsInstances = if player.Character then { player.Character } else {}
	p.IgnoreWater = true
	return p
end

local function validVector(v: unknown): boolean
	return typeof(v) == "Vector3" and v.X == v.X and v.Y == v.Y and v.Z == v.Z
end

-- a random direction within `degrees` of aim
local function spread(aim: Vector3, degrees: number): Vector3
	if degrees <= 0 then
		return aim
	end
	local cf = CFrame.lookAt(Vector3.zero, aim)
	local r = math.rad(degrees) * math.sqrt(rng:NextNumber())
	local a = rng:NextNumber() * math.pi * 2
	return (cf * CFrame.Angles(math.sin(a) * r, math.cos(a) * r, 0)).LookVector
end

-- The Royal Flush's card (Agent B, 2026-11-20, Black Market): a ray that goes through up to `pierce` more enemies,
-- each one taking `falloff` x the damage of the one before; a wall stops it. Returns where it ends, the enemies hit and
-- the damage dealt.
local pierceKills = 0 -- (Agent A, 2026-11-22) knock-outs by the cards of one shot, for the client's kill marker
local function pierceRay(player: Player, from: Vector3, dir: Vector3, range: number, pierce: number, falloff: number, damage: number): (Vector3, number, number)
	local params = rayParams(player)
	local skip = table.clone(params.FilterDescendantsInstances)
	local origin, left, dmg, hits, dealt = from, range, damage, 0, 0
	for _ = 0, pierce do
		local result = workspace:Raycast(origin, dir * left, params)
		if not result then
			return origin + dir * left, hits, dealt
		end
		local enemy = EnemySystem.FromPart(result.Instance)
		if not enemy then
			return result.Position, hits, dealt
		end
		EnemySystem.Damage(enemy, dmg, player)
		if enemy.Dead then
			pierceKills += 1
		end
		hits += 1
		dealt += dmg
		dmg *= falloff
		table.insert(skip, enemy.Model)
		params.FilterDescendantsInstances = skip
		left -= (result.Position - origin).Magnitude
		origin = result.Position
		if left <= 0.5 then
			return origin, hits, dealt
		end
	end
	return origin, hits, dealt
end

local function stopReload(st: State)
	st.ReloadUntil = 0
	st.ReloadId = nil
end

local function startReload(player: Player, st: State, def: WeaponConfig.WeaponDef)
	if def.Kind ~= "Gun" or st.ReloadUntil > 0 or ammoOf(st, def) >= (def.MagSize or 0) then
		return
	end
	st.ReloadUntil = os.clock() + (def.ReloadTime or 1)
	st.ReloadId = def.Id
	publish(player, st)
	fire("Reload", player, def.Id, { Time = def.ReloadTime })
end

----------------------------------------------------------------------------------------------------
-- API (WeaponService)
----------------------------------------------------------------------------------------------------

function WeaponSystem.Init(fxRemote: RemoteEvent)
	weaponFx = fxRemote
	if IS_STUDIO then
		ReplicatedStorage:GetAttributeChangedSignal("DevAllWeapons"):Connect(function()
			for player, st in states do
				if not st.Selected and devAll() then
					st.Selected = WeaponConfig.Weapons[1].Id
				end
				publish(player, st)
			end
		end)
	end
end

function WeaponSystem.AddPlayer(player: Player)
	if states[player] then
		return
	end
	local st: State = {
		Owned = {}, Selected = nil, Out = false, Ammo = {}, ReloadUntil = 0, ReloadId = nil, NextAttack = 0, LastSwing = 0, Combo = 0, Held = nil,
		Events = 0, WindowAt = 0,
	}
	if devAll() then
		st.Selected = WeaponConfig.Weapons[1].Id
	end
	-- back within Economy.RejoinSeconds: the weapons it owned and its selected one
	local saved = RejoinCache.Take(player.UserId, "Weapons")
	if typeof(saved) == "table" then
		for id, owned in saved.Owned or {} do
			if owned == true and WeaponConfig.ById[id] then
				st.Owned[id] = true
			end
		end
		if typeof(saved.Selected) == "string" and st.Owned[saved.Selected] then
			st.Selected = saved.Selected
		end
	end
	states[player] = st
	publish(player, st)
	player.CharacterAdded:Connect(function(character)
		-- a respawn: the weapon (if it was out) goes back in the hand
		character:WaitForChild("HumanoidRootPart", 10)
		character:WaitForChild("RightHand", 5)
		if states[player] == st then
			attachHeld(player, st)
		end
	end)
end

-- (Agent A, 2026-11-30, record A-2026-11-30-quit-points-data-safety, heist save slots) called with a leaving player's weapons, before they are dropped
local leaveHook: ((Player, { [string]: any }?) -> ())? = nil
function WeaponSystem.RemovePlayer(player: Player)
	local st = states[player]
	if st then
		RejoinCache.Put(player.UserId, "Weapons", { Owned = table.clone(st.Owned), Selected = st.Selected })
		local hook = leaveHook -- (A, 2026-11-30) Systems/HeistSave keeps this for the leave save
		if hook then
			pcall(hook, player, WeaponSystem.Export(player))
		end
		clearHeld(st)
	end
	states[player] = nil
end

-- a weapon given for free (B, 2026-11-20, record B-2026-11-20-difficulty-balance: the Baseball Bat on HARD / IMPOSSIBLE):
-- owned and selected if nothing is; false if already owned
function WeaponSystem.Grant(player: Player, id: string): boolean
	local st = states[player]
	local def = WeaponConfig.ById[id]
	if not st or not def or st.Owned[id] then
		return false
	end
	st.Owned[id] = true
	if not st.Selected then
		st.Selected = id
	end
	publish(player, st)
	return true
end

-- (B, 2026-12-19, record B-2026-12-18-rack-viewer) does the player own this weapon; nil: no state for the player here
-- (Systems/MatchToolShop)
function WeaponSystem.Owns(player: Player, id: string): boolean?
	local st = states[player]
	if not st then
		return nil
	end
	return owns(st, id)
end

-- (B, 2026-12-19, record B-2026-12-18-rack-viewer) RACK V2: a Robux INSTANT (Systems/MatchToolShop, THIS MATCH ONLY): ids
-- owned for this heist like a token buy (never saved as owned), selectId selected and put in the hand as a buy does.
-- False when RackV2 is off, there is no state here or selectId is unknown. No yields.
function WeaponSystem.GrantInstant(player: Player, ids: { string }, selectId: string): boolean
	local st = states[player]
	if not RACK_V2 or not st or not WeaponConfig.ById[selectId] then
		return false
	end
	for _, id in ids do
		if WeaponConfig.ById[id] then
			st.Owned[id] = true
		end
	end
	if st.Selected ~= selectId then
		stopReload(st)
		st.Selected = selectId
	end
	if st.Out or player:GetAttribute("InLobby") == true then
		attachHeld(player, st)
		publish(player, st)
	else
		WeaponSystem.SetOut(player, true)
	end
	fire("Bought", player, selectId, {})
	return true
end

-- out: the selected weapon in the hand (the collection tool hidden) or away (the tool back)
function WeaponSystem.SetOut(player: Player, out: boolean)
	local st = states[player]
	if not st then
		return
	end
	if out and player:GetAttribute("InLobby") == true then
		return -- (B, 2026-11-25) no weapon in the hand in the hideout lobby (the client's Q is already off there: InMenu)
	end
	if out and not (st.Selected and owns(st, st.Selected)) then
		LoopState.Notify(player, "No weapon yet: buy one at the ARMORY", "bad")
		return
	end
	if st.Out == out then
		return
	end
	st.Out = out
	stopReload(st) -- a reload stops when the weapon goes away (it starts again by itself if the magazine is empty)
	ToolSystem.SetHidden(player, out)
	attachHeld(player, st)
	publish(player, st)
end

-- the ARMORY rack prompt: buy (tokens) or, if owned, put it in the slot and in the hand
function WeaponSystem.BuyOrEquip(player: Player, id: unknown)
	local st = states[player]
	if not st or typeof(id) ~= "string" then
		return
	end
	local def = WeaponConfig.ById[id]
	if not def then
		return
	end
	if not owns(st, id) then
		-- Black Market gear (Agent B, 2026-11-20, record B-2026-11-20-black-market-gear): unlocked with gems in the lobby,
		-- then bought after the weapon before it (the Royal Flush after the Casino Pistol)
		if def.BlackMarket and not (require(script.Parent.GearSystem) :: any).Owns(player, id) then
			LoopState.Notify(player, string.format("Locked: unlock the %s in the lobby's Black Market first", def.Name), "bad:locked")
			return
		end
		-- in order, like the tools (B, 2026-11-21, record B-2026-11-21-armory-like-racks; user: the weapons like the
		-- equipment): the weapon before this one must be owned (it was the Royal Flush only)
		local before = WeaponConfig.Weapons[def.Number - 1]
		if before and not owns(st, before.Id) then
			LoopState.Notify(player, string.format("Locked: buy the %s first", before.Name), "bad:locked")
			return
		end
		if LoopState.PurchaseRefused(player, "Weapon", id) then -- the tutorial (A, 2026-11-22)
			return
		end
		-- (B, 2026-12-19, record B-2026-12-18-rack-viewer) RACK V2: Roblox's window for this weapon's INSTANT is open (the
		-- rack viewer): no token buy meanwhile, so one weapon is never paid twice. Required here, as ToolSystem does.
		if RACK_V2 then
			local okM, MatchToolShop = pcall(require, script.Parent:FindFirstChild("MatchToolShop") :: any)
			if okM and type(MatchToolShop) == "table" and MatchToolShop.IsPromptOpen(player, id) then
				LoopState.Notify(player, "Finish the Robux purchase first", "bad")
				return
			end
		end
		local cost = ShopPrice.For(player, def.Cost) -- VIP: 20% off (B, 2026-11-21)
		if not LoopState.TrySpendTokens(player, cost) then
			LoopState.Notify(player, string.format("Not enough tokens: %s costs %s", def.Name, Economy.Format(cost)), "bad:tokens")
			return
		end
		st.Owned[id] = true
		-- (B, 2026-11-27, release review #4) {WEAPON_KEY}: the HUD writes this player's Slot2 control (was "%s bought! Q:
		-- in / out"); the hint in brackets is the notice's detail line, so the headline stays "<WEAPON> BOUGHT!"
		LoopState.Notify(player, string.format("%s bought! ({WEAPON_KEY}: in / out)", def.Name), "good")
		fire("Bought", player, id, {})
	elseif st.Selected == id and st.Out then
		LoopState.Notify(player, def.Name .. " is already in your hands", "info") -- (Agent A, 2026-11-22: it was silent)
		return
	else
		LoopState.Notify(player, def.Name .. " equipped ({WEAPON_KEY})", "good") -- (B, 2026-11-27, release review #4) was "(Q)"
	end
	if st.Selected ~= id then
		stopReload(st)
		st.Selected = id
	end
	if st.Out then
		attachHeld(player, st)
		publish(player, st)
	else
		WeaponSystem.SetOut(player, true)
	end
end

local function attack(player: Player, st: State, aim: unknown, eye: unknown)
	if not st.Out or not st.Selected or LoopState.IsCompleted() then
		return
	end
	local def = WeaponConfig.ById[st.Selected]
	if not def or not owns(st, def.Id) then
		return
	end
	if not validVector(aim) then
		return
	end
	local dir = aim :: Vector3
	if dir.Magnitude < 0.5 or dir.Magnitude > 2 then
		return
	end
	dir = dir.Unit
	local now = os.clock()
	if now < st.NextAttack - FIRE_SLACK then
		return
	end
	local serverEye = body(player)
	if not serverEye then
		return
	end
	local from = serverEye
	if validVector(eye) and ((eye :: Vector3) - serverEye).Magnitude <= EYE_TOLERANCE then
		from = eye :: Vector3
	end
	if def.Kind == "Melee" then
		st.NextAttack = math.max(now - FIRE_SLACK, st.NextAttack) + (def.Cooldown or 0.6)
		st.Combo = if now - st.LastSwing < COMBO_WINDOW then (st.Combo % 2) + 1 else 1
		st.LastSwing = now
		-- an enemy inside the swing's arc takes the hit (the nearest); otherwise the first thing within reach shows it
		local enemy, point = EnemySystem.MeleeTarget(from, dir, def.Range, def.Arc or 60)
		if enemy and point then
			EnemySystem.Damage(enemy, def.Damage, player)
			local back = Vector3.new(from.X - point.X, 0, from.Z - point.Z)
			fire("Swing", player, def.Id, { Hit = point, Normal = if back.Magnitude > 0.1 then back.Unit else nil, Combo = st.Combo, Enemy = true, Kill = enemy.Dead == true, Dmg = def.Damage })
			return
		end
		local hit = workspace:Raycast(from, dir * def.Range, rayParams(player))
		fire("Swing", player, def.Id, { Hit = if hit then hit.Position else nil, Normal = if hit then hit.Normal else nil, Combo = st.Combo })
		return
	end
	if st.ReloadUntil > 0 then
		return
	end
	local ammo = ammoOf(st, def)
	if ammo <= 0 then
		fire("Empty", player, def.Id, {})
		startReload(player, st, def)
		return
	end
	st.Ammo[def.Id] = ammo - 1
	st.NextAttack = math.max(now - FIRE_SLACK, st.NextAttack) + (def.FireDelay or 0.2)
	if def.Rig == "RoyalFlush" then
		-- the Royal Flush (Agent B, 2026-11-20, Black Market): every card goes through up to Pierce more enemies; every
		-- FlushEvery-th shot fans out FlushCards cards (FlushDamage each, FlushSpread degrees apart, around world up)
		local count = ((st :: any).FlushCount or 0) + 1
		local isFlush = (def.FlushEvery or 0) > 0 and count >= (def.FlushEvery or 0)
		;(st :: any).FlushCount = if isFlush then 0 else count
		local n = if isFlush then def.FlushCards or 5 else 1
		local cards, anyHit, total = {}, 0, 0
		pierceKills = 0
		for k = 1, n do
			local yaw = if isFlush then math.rad((k - (n + 1) / 2) * (def.FlushSpread or 4)) else 0
			local d = spread(CFrame.fromAxisAngle(Vector3.yAxis, yaw):VectorToWorldSpace(dir), def.Spread or 0)
			local to, hits, dealt = pierceRay(player, from, d, def.Range, def.Pierce or 0, def.PierceFalloff or 0.7, if isFlush then def.FlushDamage or def.Damage else def.Damage)
			table.insert(cards, { To = to, Hits = hits })
			anyHit += hits
			total += dealt
		end
		local mid = cards[math.ceil(n / 2)]
		fire("Shot", player, def.Id, { To = mid.To, Hit = (mid.Hits or 0) > 0, Cards = cards, Flush = isFlush, Card = ammo, Enemy = anyHit > 0, Kill = pierceKills > 0, Dmg = if anyHit > 0 then math.floor(total + 0.5) else nil })
		if ammo - 1 <= 0 then
			startReload(player, st, def)
		else
			publish(player, st)
		end
		return
	end
	local shot = spread(dir, def.Spread or 0)
	local result = workspace:Raycast(from, shot * def.Range, rayParams(player))
	local to = if result then result.Position else from + shot * def.Range
	local enemy = if result then EnemySystem.FromPart(result.Instance) else nil
	if enemy then
		EnemySystem.Damage(enemy, def.Damage, player)
	end
	-- Card: which round this was (the card fan throws card 5 first, then 4 ... 1)
	fire("Shot", player, def.Id, { To = to, Hit = result ~= nil, Normal = if result then result.Normal else nil, Card = ammo, Enemy = enemy ~= nil, Kill = enemy ~= nil and enemy.Dead == true, Dmg = if enemy then def.Damage else nil })
	if ammo - 1 <= 0 then
		startReload(player, st, def) -- empty: reloads by itself
	else
		publish(player, st)
	end
end

-- action: "Toggle" | "Holster" | "Attack" | "Reload"; aim: camera direction (unit); eye: the client's head position
function WeaponSystem.Input(player: Player, action: unknown, aim: unknown?, eye: unknown?)
	if player:GetAttribute("Downed") == true then -- (Agent A, 2026-11-22) a downed player waits for a revive
		return
	end
	local st = states[player]
	if not st then
		return
	end
	local now = os.clock()
	if now - st.WindowAt >= 1 then
		st.WindowAt = now
		st.Events = 0
	end
	st.Events += 1
	if st.Events > MAX_EVENTS then
		return
	end
	if action == "Toggle" then
		WeaponSystem.SetOut(player, not st.Out)
	elseif action == "Holster" then
		WeaponSystem.SetOut(player, false)
	elseif action == "Attack" then
		attack(player, st, aim, eye)
	elseif action == "Reload" then
		local def = if st.Out and st.Selected then WeaponConfig.ById[st.Selected] else nil
		if def then
			startReload(player, st, def)
		end
	end
end

function WeaponSystem.Step()
	local now = os.clock()
	for player, st in states do
		if st.ReloadUntil > 0 and now >= st.ReloadUntil then
			local def = if st.ReloadId then WeaponConfig.ById[st.ReloadId] else nil
			if def and def.MagSize then
				st.Ammo[def.Id] = def.MagSize
			end
			stopReload(st)
			publish(player, st)
		end
	end
end

function WeaponSystem.IsOut(player: Player): boolean
	local st = states[player]
	return st ~= nil and st.Out
end

-- (Agent A, 2026-11-30, record A-2026-11-30-quit-points-data-safety, heist save slots): Systems/HeistSave only
function WeaponSystem.SetLeaveHook(fn: ((Player, { [string]: any }?) -> ())?)
	leaveHook = fn
end
-- the weapons a player owns (a sorted list of ids) and the selected one (nil: no state here)
function WeaponSystem.Export(player: Player): { [string]: any }?
	local st = states[player]
	if not st then
		return nil
	end
	local ids: { string } = {}
	for id, owned in st.Owned do
		if owned then
			table.insert(ids, id)
		end
	end
	table.sort(ids)
	return { Owned = ids, Selected = st.Selected }
end
-- those weapons put back on a player of a continued heist (ids this version does not know are left out; full
-- magazines, the weapon away). False: no state here.
function WeaponSystem.Restore(player: Player, owned: any, selected: any): boolean
	local st = states[player]
	if not st then
		return false
	end
	if type(owned) == "table" then
		for _, id in owned do
			if type(id) == "string" and WeaponConfig.ById[id] then
				st.Owned[id] = true
			end
		end
	end
	if type(selected) == "string" and st.Owned[selected] then
		st.Selected = selected
	end
	publish(player, st)
	return true
end

return WeaponSystem
