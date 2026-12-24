--!strict
-- LifeSystem (Agent B, 2026-11-16): players' health for the world events (record B-2026-11-16-world-events).
-- User 2026-11-16: guards and the juggernaut deal damage; at 0 HP the player dies and is OUT of the game: in co-op they
-- spectate; when every player in the game is out it is GAME OVER for all (then PLAY AGAIN starts a new game); health
-- comes back after a while without hits.
--   * Health: MaxHealth 100 (EventConfig.Player). Roblox's own regeneration is off (an empty "Health" script in
--     StarterCharacterScripts); here it comes back RegenRate HP/s after RegenDelay s without damage.
--   * Characters: Players.CharacterAutoLoads is off and characters are loaded here, so a player who is out does not come
--     back. A death within KillCredit s of an enemy hit puts the player out; any other death (a fall) respawns as before.
--   * "In the game": a player is started once their client says PLAY was pressed (EventService "Started"), or once they are
--     StartDistance studs from the spawn (the menu blocks walking, so nobody can hide in it). Not started = never hurt.
--   * Lobby (2026-11-18): a player with the attribute InLobby (LobbyService) is never started by the distance rule.
--   * Player attributes: InGame, Eliminated, OutAt. State folder (ReplicatedStorage.EventState): GameOver, GameOverAt.
--   * EventFx to clients: ("Hurt", amount, from) to the hurt player, ("Out", player) to all, ("Restarting") /
--     ("RestartFailed", text) to all.
--   * Talents (2026-11-18, record B-2026-11-18-gem-skill-tree; TalentService sets the hooks): SetTalentHooks(regen, lethal):
--     regen(player) -> (delay, rate) for Secondo fiato; lethal(player, amount, health) -> (hp, immune s) for Ultima
--     possibilita (a hit that would knock the player out leaves hp, with a short invisible ForceField). OnHurt(listener):
--     called after every enemy hit (Adrenalina: who fought in the raid).
--   * Extra lives (2026-11-20, record B-2026-11-20-difficulty-balance; user: one extra life on HARD and IMPOSSIBLE):
--     SetReviveHook(fn): fn(player) -> true spends one of that player's extra lives (Systems/DifficultySystem.TakeLife). A
--     knock-out that would put the player out then calls the OnRevive listeners (EventSystem drops the bag where they fell)
--     and the player comes back at the casino spawn after REVIVE_DELAY s, in the game; the next knock-out is out as before.
--   * Downed and revive (Agent A, 2026-11-22, record A-2026-11-22-ideas-1-3-4-5; Shared/CrewConfig.Revive): a knock-out
--     while a teammate is up leaves the player DOWNED (attributes Downed, DownedUntil; flat, not IsActive, no regen) for
--     DownedSeconds; a teammate holds the WH_Revive prompt (HoldSeconds) -> Revive(player, by): half health, a short
--     ForceField, OnRevived listeners, EventFx ("Revived", player, by). Time out, or nobody up: the knock-out goes on as
--     before (extra life, else out). EventFx ("Downed", player, until). Alone: as before. SetBankedHook: the gems earned
--     in the match go with ToLobby's teleport data (WH_Banked) for the lobby's toast.
--   * Release review (B, 2026-11-27, record B-2026-11-27-release-bugfixes): "Started" does nothing in the lobby (InLobby) or
--     while LobbyService holds a match server's arrivals (SetHeld, #10); a user knocked out of this match who comes back
--     (rejoin) is a spectator again, by UserId (#6).
--   * Robux REVIVE (Agent A, 2026-11-29, record A-2026-11-29-robux-revive; Systems/ReviveShop, Shared/CrewConfig
--     .RobuxRevive): a knock-out with nobody up to revive is held DOWNED (Solo, attribute DownedSolo) for OfferSeconds while
--     the player can still buy or use a revive (SetOfferHook), instead of going out at once (alone: the GAME OVER waits).
--     OnDowned listeners hear every knock-out; DownedInfo / SetDownedUntil (Roblox's purchase window pauses it); GiveUp
--     (Solo only); SelfRevive (where they lie, full health, a visible shield, EventFx ("SelfRevived", player, shield)).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")

local EventConfig = require(ReplicatedStorage.Shared.Events.EventConfig)
local P = EventConfig.Player
local R = require(ReplicatedStorage.Shared:WaitForChild("CrewConfig")).Revive -- (A, 2026-11-22)
local IS_STUDIO = RunService:IsStudio()

local LifeSystem = {}

local remote: RemoteEvent? = nil
local state: Folder? = nil
local started: { [Player]: boolean } = {}
local out: { [Player]: boolean } = {}
local lastHurt: { [Player]: number } = {}
local gameOver = false
local teleporting = false
local spawnPos: Vector3? = nil
local outListeners: { (Player, Vector3?) -> () } = {}
local gameOverListeners: { () -> () } = {}
local regenFor: ((Player) -> (number?, number?))? = nil
local lethalGuard: ((Player, number, number) -> (number?, number?))? = nil
local hurtListeners: { (Player) -> () } = {}
local reviveHook: ((Player) -> boolean)? = nil
local reviveListeners: { (Player, Vector3?) -> () } = {}
local REVIVE_DELAY = 4 -- s from the knock-out to the respawn with an extra life
type Downed = { Until: number, Hum: Humanoid?, Prompt: ProximityPrompt?, Conn: RBXScriptConnection?, Solo: boolean? }
local downed: { [Player]: Downed } = {} -- (A, 2026-11-22) knocked out, waiting for a teammate's revive
local revivedListeners: { (Player, Player) -> () } = {}
local bankedHook: ((Player) -> number)? = nil
-- (B, 2026-11-27, release review #6) users knocked out of this match, by UserId (a rejoin is a new Player object), kept for
-- the whole match: one who leaves and comes back within RejoinSeconds is a spectator again, never a fresh player
local outUsers: { [number]: number } = {} -- UserId -> OutAt (server time)
-- (B, 2026-11-27, release review #10) a match server's arrivals until LobbyService lets the crew in (SetHeld)
local held: { [Player]: boolean } = {}
-- (Agent A, 2026-11-29, record A-2026-11-29-robux-revive) the Robux REVIVE: offerHook(player) = this player can still get
-- back up by a purchase or a saved revive (Systems/ReviveShop); downListeners hear every knock-out
local RR = require(ReplicatedStorage.Shared:WaitForChild("CrewConfig")).RobuxRevive
local offerHook: ((Player) -> boolean)? = nil
local downListeners: { (Player) -> () } = {}

function LifeSystem.SetReviveHook(fn: (Player) -> boolean)
	reviveHook = fn
end

function LifeSystem.OnRevive(listener: (Player, Vector3?) -> ())
	table.insert(reviveListeners, listener)
end

function LifeSystem.SetTalentHooks(regen: (Player) -> (number?, number?), lethal: (Player, number, number) -> (number?, number?))
	regenFor = regen
	lethalGuard = lethal
end

function LifeSystem.OnHurt(listener: (Player) -> ())
	table.insert(hurtListeners, listener)
end

local function fire(player: Player?, ...: any)
	local r = remote
	if not r then
		return
	end
	if player then
		r:FireClient(player, ...)
	else
		r:FireAllClients(...)
	end
end

local function humanoidOf(player: Player): Humanoid?
	local c = player.Character
	return if c then c:FindFirstChildOfClass("Humanoid") else nil
end

local function rootOf(player: Player): BasePart?
	local c = player.Character
	local r = c and c:FindFirstChild("HumanoidRootPart")
	return if r and r:IsA("BasePart") then r else nil
end
LifeSystem.RootOf = rootOf

function LifeSystem.IsStarted(player: Player): boolean
	return started[player] == true
end

function LifeSystem.IsOut(player: Player): boolean
	return out[player] == true
end

function LifeSystem.IsGameOver(): boolean
	return gameOver
end

-- (B, 2026-12-17, Christmas update, record B-2026-12-17-xmas-m1-foundations) XmasMatch calls this just before it
-- declares a Christmas win (the Blitz timer, the loot done): from then on no knock-out can end in a GAME OVER (a downed
-- timer that runs out during the escape). The casino never calls it.
local gameOverFrozen = false
function LifeSystem.FreezeGameOver()
	gameOverFrozen = true
end

-- (B, 2026-11-27, release review #10) LobbyService holds a match server's arrivals until it lets the crew in (the arrival
-- barrier): until then neither the client's "Started" nor the distance rule starts them
function LifeSystem.SetHeld(player: Player, on: boolean)
	held[player] = if on then true else nil
end

-- in the game and alive: can be hurt, chased and rained on
function LifeSystem.IsActive(player: Player): boolean
	if gameOver or not started[player] or out[player] or downed[player] then
		return false
	end
	local h = humanoidOf(player)
	return h ~= nil and h.Health > 0 and rootOf(player) ~= nil
end

function LifeSystem.ActivePlayers(): { Player }
	local list = {}
	for _, p in Players:GetPlayers() do
		if LifeSystem.IsActive(p) then
			table.insert(list, p)
		end
	end
	return list
end

-- someone is playing (the event clock runs)
function LifeSystem.AnyInGame(): boolean
	if gameOver then
		return false
	end
	for _, p in Players:GetPlayers() do
		if started[p] and not out[p] then
			return true
		end
	end
	return false
end

local keepOut: (Player) -> () -- (B, 2026-11-27, release review #6) set below, after eliminate
function LifeSystem.MarkStarted(player: Player)
	if started[player] or gameOver or out[player] then
		return
	end
	-- (B, 2026-11-27, release review #10) never from the hideout lobby, nor on a match server before LobbyService lets the
	-- crew in: a modified client's early "Started" locked NORMAL for everyone and set the crew (and its prices) too early
	if player:GetAttribute("InLobby") == true or held[player] then
		return
	end
	-- (B, 2026-11-27, release review #6) knocked out of this match earlier, then left and came back: a spectator again
	if outUsers[player.UserId] then
		keepOut(player)
		return
	end
	started[player] = true
	player:SetAttribute("InGame", true)
end

function LifeSystem.OnOut(listener: (Player, Vector3?) -> ())
	table.insert(outListeners, listener)
end

function LifeSystem.OnGameOver(listener: () -> ())
	table.insert(gameOverListeners, listener)
end

local function checkGameOver()
	if gameOver or gameOverFrozen then
		return
	end
	local anyStarted, anyIn = false, false
	for _, p in Players:GetPlayers() do
		if started[p] then
			anyStarted = true
			if not out[p] then
				anyIn = true
			end
		end
	end
	if anyStarted and not anyIn then
		gameOver = true
		if state then
			state:SetAttribute("GameOver", true)
			state:SetAttribute("GameOverAt", workspace:GetServerTimeNow())
		end
		for _, cb in gameOverListeners do
			task.spawn(cb)
		end
	end
end

local function eliminate(player: Player, where: Vector3?)
	if out[player] then
		return
	end
	out[player] = true
	local at = workspace:GetServerTimeNow()
	outUsers[player.UserId] = at -- (B, 2026-11-27, release review #6) out for the whole match, also after a rejoin
	player:SetAttribute("Eliminated", true)
	player:SetAttribute("OutAt", at)
	for _, cb in outListeners do
		task.spawn(cb, player, where)
	end
	fire(nil, "Out", player)
	local char = player.Character
	task.delay(3, function()
		if out[player] and char and player.Character == char then
			char:Destroy()
		end
	end)
	checkGameOver()
end

-- (B, 2026-11-27, release review #6; user: an eliminated player who rejoins within RejoinSeconds comes back as a spectator)
-- The rejoin record still brings them back to their match (MatchService, LobbyService arrive); at their start they are out
-- again as at the knock-out: Eliminated (EventController's spectator camera), InGame as before, the character goes after a
-- moment. The out listeners (the bag drop) are not called again: the bag went back to the vault when they left.
keepOut = function(player: Player)
	started[player] = true
	out[player] = true
	player:SetAttribute("Eliminated", true) -- (before InGame: its listeners see a spectator)
	player:SetAttribute("OutAt", outUsers[player.UserId])
	player:SetAttribute("InGame", true)
	local char = player.Character
	task.delay(3, function()
		if out[player] and char and player.Character == char then
			char:Destroy()
		end
	end)
	checkGameOver()
end

-- ===== downed and revive (Agent A, 2026-11-22, record A-2026-11-22-ideas-1-3-4-5; user: "Entro 30 s, tieni E 4 s") =====
-- (can go down, solo = nobody up to revive: held only for the Robux REVIVE)
local function canDown(player: Player): (boolean, boolean)
	if not R.Enabled or downed[player] or gameOver or not started[player] or out[player] then
		return false, false
	end
	for _, p in Players:GetPlayers() do
		if p ~= player and LifeSystem.IsActive(p) then
			return true, false
		end
	end
	-- (A, 2026-11-29) nobody up: held OfferSeconds while this player can still get back up by the REVIVE
	local hook = offerHook
	if RR and RR.Enabled and hook and hook(player) then
		return true, true
	end
	-- Studio test only: the downed state alone too (it then waits for its time or a dev revive)
	return IS_STUDIO and ReplicatedStorage:GetAttribute("DevDownedSolo") == true, false
end

local function clearDowned(player: Player)
	local d = downed[player]
	if not d then
		return
	end
	downed[player] = nil
	if d.Conn then
		d.Conn:Disconnect()
	end
	if d.Prompt then
		d.Prompt:Destroy()
	end
	player:SetAttribute("Downed", nil)
	player:SetAttribute("DownedUntil", nil)
	player:SetAttribute("DownedSolo", nil) -- (A, 2026-11-29)
	local h = humanoidOf(player)
	if h then
		h.PlatformStand = false
	end
end

local function down(player: Player, solo: boolean?)
	local root = rootOf(player)
	local h = humanoidOf(player)
	if not root or not h then
		return
	end
	local d: Downed = { Until = workspace:GetServerTimeNow() + (if solo then RR.OfferSeconds else R.DownedSeconds), Hum = h, Solo = solo == true }
	downed[player] = d
	player:SetAttribute("Downed", true)
	player:SetAttribute("DownedUntil", d.Until)
	player:SetAttribute("DownedSolo", if solo then true else nil) -- (A, 2026-11-29) nobody up: held only for the REVIVE
	h.PlatformStand = true -- flat on the floor; no walking
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "WH_Revive"
	prompt.ActionText = R.ActionText
	prompt.ObjectText = player.DisplayName
	prompt.HoldDuration = R.HoldSeconds
	prompt.MaxActivationDistance = R.Range
	prompt.RequiresLineOfSight = false
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.Parent = root
	d.Prompt = prompt
	d.Conn = prompt.Triggered:Connect(function(by: Player)
		LifeSystem.Revive(player, by)
	end)
	fire(nil, "Downed", player, d.Until)
	for _, cb in downListeners do -- (A, 2026-11-29) Systems/ReviveShop
		task.spawn(cb, player)
	end
end

-- the time ran out (or nobody is left up): the knock-out goes on as before (extra life, else out)
local function finishDowned(player: Player)
	local d = downed[player]
	if not d then
		return
	end
	clearDowned(player)
	local h = humanoidOf(player)
	if h and h == d.Hum and h.Health > 0 then -- (only the humanoid that went down)
		lastHurt[player] = os.clock() -- an enemy's knock-out for the Died handler
		h.Health = 0
	end
end

function LifeSystem.IsDowned(player: Player): boolean
	return downed[player] ~= nil
end

-- ===== the Robux REVIVE (Agent A, 2026-11-29, record A-2026-11-29-robux-revive; Systems/ReviveShop) =====
function LifeSystem.SetOfferHook(fn: (Player) -> boolean)
	offerHook = fn
end

function LifeSystem.OnDowned(listener: (Player) -> ())
	table.insert(downListeners, listener)
end

-- the knock-out's end (server time) and whether nobody up can revive them (held only for the REVIVE); nil when not down
function LifeSystem.DownedInfo(player: Player): (number?, boolean)
	local d = downed[player]
	if not d then
		return nil, false
	end
	return d.Until, d.Solo == true
end

-- move the knock-out's end (Roblox's purchase window pauses it); published as DownedUntil
function LifeSystem.SetDownedUntil(player: Player, t: number)
	local d = downed[player]
	if d and typeof(t) == "number" and t == t then
		d.Until = t
		player:SetAttribute("DownedUntil", t)
	end
end

-- the player gives up a knock-out nobody can revive (Solo): it goes on now (out; alone, the GAME OVER)
function LifeSystem.GiveUp(player: Player): boolean
	local d = downed[player]
	if not d or not d.Solo then
		return false
	end
	finishDowned(player)
	return true
end

-- back up by the REVIVE (bought or saved): where they lie, full health, a visible shield for `shield` s. True when done.
function LifeSystem.SelfRevive(player: Player, shield: number): boolean
	local d = downed[player]
	if not d or gameOver or out[player] then
		return false
	end
	local h = humanoidOf(player)
	if not h or h ~= d.Hum or h.Health <= 0 then
		return false
	end
	clearDowned(player)
	h.Health = h.MaxHealth
	local char = player.Character
	if char and shield > 0 then
		local ff = Instance.new("ForceField")
		ff.Name = "ReviveShield"
		ff.Visible = true
		ff.Parent = char
		task.delay(shield, function()
			ff:Destroy()
		end)
	end
	lastHurt[player] = os.clock()
	fire(nil, "SelfRevived", player, shield)
	return true
end

-- a teammate (up, near) brings a downed player back: ReviveHealth of max health, Immune s of protection
function LifeSystem.Revive(player: Player, by: Player): boolean
	local d = downed[player]
	if not d or by == player or gameOver or not LifeSystem.IsActive(by) or humanoidOf(player) ~= d.Hum then
		return false
	end
	local rr, br = rootOf(player), rootOf(by)
	if not rr or not br or (rr.Position - br.Position).Magnitude > R.Range + 4 then
		return false
	end
	clearDowned(player)
	local h = humanoidOf(player)
	if h then
		h.Health = math.max(1, h.MaxHealth * R.ReviveHealth)
		local char = player.Character
		if char and R.Immune > 0 then
			local ff = Instance.new("ForceField")
			ff.Name = "Revived"
			ff.Visible = false
			ff.Parent = char
			task.delay(R.Immune, function()
				ff:Destroy()
			end)
		end
	end
	lastHurt[player] = os.clock() -- health comes back as after a hit
	fire(nil, "Revived", player, by)
	for _, cb in revivedListeners do
		task.spawn(cb, player, by)
	end
	return true
end

-- (downed player, the teammate who revived them)
function LifeSystem.OnRevived(listener: (Player, Player) -> ())
	table.insert(revivedListeners, listener)
end

-- the gems this player earned in the match (Systems/CrewStats), sent to the lobby for its "banked" toast
function LifeSystem.SetBankedHook(fn: (Player) -> number)
	bankedHook = fn
end

-- an enemy hits a player (only while they are in the game); `from` = where the hit came from (for the client's arrow)
function LifeSystem.Damage(player: Player, amount: number, from: Vector3?): boolean
	if not LifeSystem.IsActive(player) or amount <= 0 then
		return false
	end
	local char = player.Character
	local h = humanoidOf(player)
	if not char or not h then
		return false
	end
	if char:FindFirstChildOfClass("ForceField") then
		return false
	end
	lastHurt[player] = os.clock()
	local guard = lethalGuard
	local saved = false
	if guard and amount >= h.Health then
		local keep, immune = guard(player, amount, h.Health)
		if keep then
			saved = true
			h.Health = math.clamp(keep, 1, h.MaxHealth)
			if immune and immune > 0 then
				local ff = Instance.new("ForceField")
				ff.Name = "LastChance"
				ff.Visible = false
				ff.Parent = char
				task.delay(immune, function()
					ff:Destroy()
				end)
			end
		end
	end
	local downOk, solo = false, false
	if not saved and amount >= h.Health then
		downOk, solo = canDown(player)
	end
	if downOk then
		-- (A, 2026-11-22) a teammate is up: downed, waiting for a revive, instead of the knock-out
		-- (A, 2026-11-29) or nobody is up but the Robux REVIVE can still get this player up: held OfferSeconds (solo)
		h.Health = 1
		down(player, solo)
	elseif not saved then
		h:TakeDamage(amount)
	end
	fire(player, "Hurt", amount, from)
	for _, cb in hurtListeners do
		task.spawn(cb, player)
	end
	return true
end

-- a knock back (the client owns its character's physics, so it applies the push itself)
function LifeSystem.Knock(player: Player, velocity: Vector3)
	if LifeSystem.IsActive(player) then
		fire(player, "Knock", velocity)
	end
end

local function onCharacter(player: Player, char: Model)
	local h = char:WaitForChild("Humanoid", 10)
	if not h or not h:IsA("Humanoid") then
		return
	end
	h.MaxHealth = P.MaxHealth
	h.Health = P.MaxHealth
	h.Died:Connect(function()
		clearDowned(player) -- (A, 2026-11-22) a death while downed (a fall) ends that state
		local root = char:FindFirstChild("HumanoidRootPart")
		local where = if root and root:IsA("BasePart") then root.Position else nil
		local hurt = lastHurt[player]
		local hook = reviveHook
		if started[player] and hurt and os.clock() - hurt <= P.KillCredit and not gameOver and hook and hook(player) then
			-- an extra life (HARD / IMPOSSIBLE): the bag drops here, the player comes back at the spawn, still in the game
			lastHurt[player] = nil
			for _, cb in reviveListeners do
				task.spawn(cb, player, where)
			end
			task.delay(REVIVE_DELAY, function()
				if player.Parent and not out[player] and not gameOver and player.Character == char then
					player:LoadCharacter()
				end
			end)
		elseif started[player] and hurt and os.clock() - hurt <= P.KillCredit and not gameOver then
			eliminate(player, where)
		elseif not out[player] then
			task.delay(Players.RespawnTime, function()
				if player.Parent and not out[player] and player.Character == char then
					player:LoadCharacter()
				end
			end)
		end
	end)
end

function LifeSystem.Init(r: RemoteEvent, folder: Folder)
	remote = r
	state = folder
	folder:SetAttribute("GameOver", false)
	-- (B, 2026-12-17) the mounted map's spawn (MapRoot: the Workshop's own; the casino's root one)
	local spawn = require(ReplicatedStorage.Shared.MapRoot).Spawn()
	spawnPos = if spawn then spawn.Position else nil
	-- characters are loaded here: a player who is out of the game must not come back
	Players.CharacterAutoLoads = false
	local function added(player: Player)
		player.CharacterAdded:Connect(function(c)
			clearDowned(player) -- (A, 2026-11-22) a new character is never downed
			onCharacter(player, c)
		end)
		if player.Character then
			task.spawn(onCharacter, player, player.Character)
		else
			task.spawn(function()
				if player.Parent and not player.Character then
					player:LoadCharacter()
				end
			end)
		end
	end
	Players.PlayerAdded:Connect(added)
	for _, p in Players:GetPlayers() do
		added(p)
	end
	Players.PlayerRemoving:Connect(function(p)
		started[p] = nil
		out[p] = nil -- (outUsers keeps the UserId for the whole match, release review #6)
		held[p] = nil
		lastHurt[p] = nil
		local d = downed[p]
		if d then
			if d.Conn then
				d.Conn:Disconnect()
			end
			downed[p] = nil
		end
		task.defer(checkGameOver)
	end)
end

local regenAcc, startAcc = 0, 0
function LifeSystem.Step(dt: number)
	regenAcc += dt
	if regenAcc >= 0.2 then
		local step = regenAcc
		regenAcc = 0
		local now = os.clock()
		for _, p in Players:GetPlayers() do
			local h = humanoidOf(p)
			if h and h.Health > 0 and h.Health < h.MaxHealth and not downed[p] then
				-- Secondo fiato (talent) may start it sooner and make it faster
				local delay, rate = P.RegenDelay, P.RegenRate
				local fn = regenFor
				if fn then
					local d, r = fn(p)
					delay = d or delay
					rate = r or rate
				end
				if now - (lastHurt[p] or -math.huge) >= delay then
					h.Health = math.min(h.MaxHealth, h.Health + rate * step)
				end
			end
		end
	end
	-- downed players (A, 2026-11-22): the time ran out, or nobody of the crew is left up to revive them
	if next(downed) ~= nil then
		local now = workspace:GetServerTimeNow()
		local anyUp = IS_STUDIO and ReplicatedStorage:GetAttribute("DevDownedSolo") == true
		if not anyUp then
			for _, p in Players:GetPlayers() do
				if LifeSystem.IsActive(p) then
					anyUp = true
					break
				end
			end
		end
		for p, d in downed do
			if gameOverFrozen and p.Parent then
				continue -- (B, 2026-12-17) a Christmas win is declared: nobody is knocked out during the escape
			end
			if not p.Parent or now >= d.Until then
				finishDowned(p)
			elseif not anyUp and not d.Solo then
				-- (A, 2026-11-29) nobody left up to revive: the Robux REVIVE still gets OfferSeconds, else out as before
				local hook = offerHook
				if RR and RR.Enabled and hook and hook(p) then
					d.Solo = true
					d.Until = math.min(d.Until, now + RR.OfferSeconds)
					p:SetAttribute("DownedSolo", true)
					p:SetAttribute("DownedUntil", d.Until)
				else
					finishDowned(p)
				end
			end
		end
	end
	startAcc += dt
	if startAcc >= 1 then
		startAcc = 0
		local sp = spawnPos
		if sp then
			for _, p in Players:GetPlayers() do
				-- players in the hideout lobby (attribute InLobby, set by LobbyService) are far from the spawn but not in
				-- the game: they start when a pad sends them in (B 2026-11-18)
				-- (B, 2026-11-27, release review #10) nor a match server's arrival that LobbyService still holds
				if not started[p] and p:GetAttribute("InLobby") ~= true and not held[p] then
					local r = rootOf(p)
					if r and (r.Position - sp).Magnitude > P.StartDistance then
						LifeSystem.MarkStarted(p)
					end
				end
			end
		end
	end
end

-- (A-match, 2026-11-25, record A-2026-11-25-match-flow; user: "non mettere un'opzione gioca ancora") there is no PLAY AGAIN any
-- more: the GAME OVER screen offers RETURN TO LOBBY only, and a match server sends everyone back to a lobby by itself after
-- the results (MatchService). EventService still routes "PlayAgain" here: it does nothing.
function LifeSystem.PlayAgain(_player: Player) end

-- LOBBY (2026-11-18, record B-2026-11-18-lobby-button-results; user: a small in-game button, and RETURN TO LOBBY on the
-- GAME OVER screen): this player alone goes to another server of the game, straight into its lobby (teleport data
-- WH_ToLobby, read by MainMenu). Gems are saved (PlayerData saves on leave); this match's tokens, tools and upgrades stay
-- here, and the bag's money goes back to the vault (Main's PlayerRemoving), as for any player who leaves.
local lobbyAsked: { [Player]: number } = {}
function LifeSystem.ToLobby(player: Player)
	local now = os.clock()
	if now - (lobbyAsked[player] or -math.huge) < 3 then
		return
	end
	lobbyAsked[player] = now
	-- (B, 2026-11-29, record B-2026-11-29-hall-of-fame-crew-return) once the heist is over (the GAME OVER screen) the button is
	-- a vote: the crew goes back to one lobby together (Systems/CrewReturn). During the heist it still sends this player now.
	local CrewReturn = require(script.Parent:WaitForChild("CrewReturn"))
	if CrewReturn.IsOpen() then
		CrewReturn.Vote(player, "lobby")
		return
	end
	fire(player, "LeavingToLobby")
	task.spawn(function()
		-- (A-match, 2026-11-25) through Systems/MatchFlow: data saved first, retries, no rejoin record (left on purpose); the
		-- gems earned in the match still go with it for the lobby's "banked" toast (WH_Banked)
		local ok = require(script.Parent:WaitForChild("MatchFlow")).SendToLobby({ player }, bankedHook)
		local err = if ok then nil else "teleport failed"
		if not ok then
			warn("[LifeSystem] ToLobby: " .. tostring(err))
			lobbyAsked[player] = nil
			if player.Parent then
				fire(player, "LobbyFailed", if RunService:IsStudio() then "Studio can't teleport: stop the test" else "Could not leave: try again")
			end
		end
	end)
end
Players.PlayerRemoving:Connect(function(p)
	lobbyAsked[p] = nil
end)

return LifeSystem
