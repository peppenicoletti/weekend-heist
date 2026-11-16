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
--   * Player attributes: InGame, Eliminated, OutAt. State folder (ReplicatedStorage.EventState): GameOver, GameOverAt.
--   * EventFx to clients: ("Hurt", amount, from) to the hurt player, ("Out", player) to all, ("Restarting") /
--     ("RestartFailed", text) to all.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")

local EventConfig = require(ReplicatedStorage.Shared.Events.EventConfig)
local P = EventConfig.Player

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

-- in the game and alive: can be hurt, chased and rained on
function LifeSystem.IsActive(player: Player): boolean
	if gameOver or not started[player] or out[player] then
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

function LifeSystem.MarkStarted(player: Player)
	if started[player] or gameOver or out[player] then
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
	if gameOver then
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
	player:SetAttribute("Eliminated", true)
	player:SetAttribute("OutAt", workspace:GetServerTimeNow())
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
	h:TakeDamage(amount)
	fire(player, "Hurt", amount, from)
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
		local root = char:FindFirstChild("HumanoidRootPart")
		local where = if root and root:IsA("BasePart") then root.Position else nil
		local hurt = lastHurt[player]
		if started[player] and hurt and os.clock() - hurt <= P.KillCredit and not gameOver then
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
	local spawn = workspace:FindFirstChildWhichIsA("SpawnLocation", true)
	spawnPos = if spawn then spawn.Position else nil
	-- characters are loaded here: a player who is out of the game must not come back
	Players.CharacterAutoLoads = false
	local function added(player: Player)
		player.CharacterAdded:Connect(function(c)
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
		out[p] = nil
		lastHurt[p] = nil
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
			if h and h.Health > 0 and h.Health < h.MaxHealth and now - (lastHurt[p] or -math.huge) >= P.RegenDelay then
				h.Health = math.min(h.MaxHealth, h.Health + P.RegenRate * step)
			end
		end
	end
	startAcc += dt
	if startAcc >= 1 then
		startAcc = 0
		local sp = spawnPos
		if sp then
			for _, p in Players:GetPlayers() do
				if not started[p] then
					local r = rootOf(p)
					if r and (r.Position - sp).Magnitude > P.StartDistance then
						LifeSystem.MarkStarted(p)
					end
				end
			end
		end
	end
end

-- GAME OVER -> PLAY AGAIN: everyone in the server goes together to a new, fresh game (a reserved server)
function LifeSystem.PlayAgain(_player: Player)
	if not gameOver or teleporting then
		return
	end
	teleporting = true
	fire(nil, "Restarting")
	task.spawn(function()
		local ok = pcall(function()
			local opts = Instance.new("TeleportOptions")
			opts.ShouldReserveServer = true
			TeleportService:TeleportAsync(game.PlaceId, Players:GetPlayers(), opts)
		end)
		if not ok then
			teleporting = false
			fire(nil, "RestartFailed", if RunService:IsStudio() then "Studio can't teleport: stop the test and press Play again" else "Could not restart: try again")
		end
	end)
end

return LifeSystem
