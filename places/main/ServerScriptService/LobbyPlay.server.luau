--!strict
-- LobbyPlay (Agent A, 2026-12-10, record A-2026-12-10-tutorial-camera-play-button; vault note "Weekend Heist - Lobby",
-- ## PLAY button). User: "aggiungere un tasto play in basso al centro dello schermo che lo teletrasporta in automatico su
-- un pad libero, se non ce alcun libero (deve essere comunque puntato verso la direzione dei pad)".
-- The lobby's PLAY button (StarterPlayerScripts/LobbyPlayClient) asks here (Remotes.LobbyPlay "Play"). The server picks:
--   1. an empty pad (nobody on it), the nearest;
--   2. else a pad whose heist is chosen (its countdown runs: EndsAt > 0) with room (Count < Capacity) and at least
--      JOIN_LEFT seconds to go, the nearest;
--   a pad whose leader is still choosing (someone on it, no countdown) is never free: LobbyService puts others off it.
-- A free pad is held for the presser HOLD seconds (two presses at once never get the same empty pad), and the character
-- is put on a free place of it at once, facing away from the spawns, with no arrow pulse (user, 2026-12-10: instant).
-- LobbyService then treats them as if they had walked on (leader: the heist window; else they join the crew).
-- No free pad: the character is put WAIT studs in front of the pad that frees soonest (a countdown first), facing it, and
-- hears ("Go", pad, "front", 0), with a notice.
-- LobbyService (Agent B's) is not changed: the pads are read through their Pad parts' attributes (Count, Capacity, EndsAt)
-- and the players' PadName / InLobby. Checks: a player in the lobby, alive, not on a pad, one press a second.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local LoopState = require(script.Parent:WaitForChild("Systems"):WaitForChild("LoopState"))

-- (2026-12-10, user: "il tp dovrebbe essere istantaneo se ce un pad libero, skippando l evidenziamento della freccia") a free
-- pad: the player is put on it at once; only "every pad busy" sends the client "Go" (arrow pulse, camera turn)
local HOLD = 2 -- s a picked pad stays the presser's (LobbyService sees the player on it within 0.2 s)
local COOLDOWN = 1 -- s between two presses of one player
local JOIN_LEFT = 2.5 -- s a running countdown must still have for the button to send a player onto that crew
local WAIT = 12 -- studs in front of a busy pad's edge where a player waits
local BUSY_TEXT = "Every pad is busy: wait here for the next one"

local lobby = workspace:WaitForChild("Lobby")
local padsFolder = lobby:WaitForChild("HeistGate"):WaitForChild("Pads")
local spawnFolder = lobby:WaitForChild("Spawns")

local remote = Instance.new("RemoteEvent")
remote.Name = "LobbyPlay"
remote.Parent = ReplicatedStorage:WaitForChild("Remotes", math.huge)

-- the middle of the lobby's spawns: "in front of a pad" is its side facing them (as LobbyService's pushOff)
local spawnCentre = Vector3.zero
do
	local n = 0
	for _, s in spawnFolder:GetChildren() do
		if s:IsA("BasePart") then
			spawnCentre += s.Position
			n += 1
		end
	end
	if n > 0 then
		spawnCentre /= n
	end
end

local function rootOf(player: Player): BasePart?
	local c = player.Character
	local r = c and c:FindFirstChild("HumanoidRootPart")
	return if r and r:IsA("BasePart") then r else nil
end
local function humOf(player: Player): Humanoid?
	local c = player.Character
	return c and c:FindFirstChildOfClass("Humanoid")
end
local function canPlay(player: Player): boolean
	local hum = humOf(player)
	return player.Parent ~= nil and player:GetAttribute("InLobby") == true and player:GetAttribute("PadName") == nil
		and player:GetAttribute("InCutscene") ~= true and hum ~= nil and hum.Health > 0 and rootOf(player) ~= nil
end
-- the root's height over the floor it stands on
local function standHeight(player: Player): number
	local hum, root = humOf(player), rootOf(player)
	if hum and root and hum.RigType == Enum.HumanoidRigType.R15 then
		return hum.HipHeight + root.Size.Y / 2
	end
	return 3
end

local holds: { [Instance]: { Player: Player, Until: number } } = {}

local function num(part: BasePart, name: string, default: number): number
	local v = part:GetAttribute(name)
	return if typeof(v) == "number" then v else default
end
-- "empty", "join" or "busy" (for this player: a hold by someone else is busy)
local function stateOf(model: Instance, player: Player): (string, BasePart?)
	local part = model:FindFirstChild("Pad")
	if not part or not part:IsA("BasePart") then
		return "none", nil
	end
	local hold = holds[model]
	if hold and hold.Player ~= player and hold.Player.Parent and os.clock() < hold.Until then
		return "busy", part
	end
	if RunService:IsStudio() and ReplicatedStorage:GetAttribute("DevPadLocked") == model.Name then
		return "busy", part
	end
	-- the pad's own sign says when nobody can start here (a finished heist in Studio)
	local timer = model:FindFirstChild("Timer", true)
	if timer and timer:IsA("TextLabel") and timer.Text == "HEIST OVER" then
		return "busy", part
	end
	-- who stands on it now (LobbyService's PadName) can be ahead of the Count it writes every 0.2 s
	local standing = 0
	for _, p in Players:GetPlayers() do
		if p ~= player and p:GetAttribute("PadName") == model.Name then
			standing += 1
		end
	end
	local count = math.max(num(part, "Count", 0), standing)
	if count <= 0 then
		return "empty", part
	end
	local ends = num(part, "EndsAt", 0)
	if ends > 0 and count < num(part, "Capacity", 4) and ends - workspace:GetServerTimeNow() > JOIN_LEFT then
		return "join", part
	end
	return "busy", part
end
local function flatDist(a: Vector3, b: Vector3): number
	return Vector2.new(a.X - b.X, a.Z - b.Z).Magnitude
end
-- the pad to go to and how: "pad" (onto it) or "front" (every pad busy: in front of the one that frees soonest)
local function pick(player: Player, from: Vector3): (Instance?, string)
	local best: { [string]: { m: Instance, d: number } } = {}
	for _, m in padsFolder:GetChildren() do
		local state, part = stateOf(m, player)
		if part and state ~= "none" then
			local d = flatDist(part.Position, from)
			if state == "busy" then
				-- a countdown frees the pad first: the sooner, the better (seconds count as 10 studs each)
				local ends = num(part, "EndsAt", 0)
				d += if ends > 0 then math.max(0, ends - workspace:GetServerTimeNow()) * 10 else 1000
			end
			local b = best[state]
			if not b or d < b.d then
				best[state] = { m = m, d = d }
			end
		end
	end
	if best.empty then
		return best.empty.m, "pad"
	elseif best.join then
		return best.join.m, "pad"
	elseif best.busy then
		return best.busy.m, "front"
	end
	return nil, ""
end

-- the pad's axis toward the spawns, in the pad's own space (+-X or +-Z)
local function frontAxis(part: BasePart): Vector3
	local half = part.Size / 2
	local toward = part.CFrame:PointToObjectSpace(spawnCentre)
	local fa = part:GetAttribute("FrontAxis") if typeof(fa) == "Vector3" then toward = fa end -- (A, 2026-12-13, bigger pads) a Pad's FrontAxis attribute (pad space) picks its front side
	if math.abs(toward.X) / half.X > math.abs(toward.Z) / half.Z then
		return Vector3.new(if toward.X >= 0 then 1 else -1, 0, 0)
	end
	return Vector3.new(0, 0, if toward.Z >= 0 then 1 else -1)
end
local function place(player: Player, at: Vector3, face: Vector3)
	local char, root = player.Character, rootOf(player)
	if not char or not root then
		return
	end
	local flat = Vector3.new(face.X, 0, face.Z)
	local look = if flat.Magnitude > 0.01 then flat.Unit else Vector3.new(0, 0, -1)
	char:PivotTo(CFrame.lookAt(at, at + look))
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
end
-- onto the pad: its middle, or the corner farthest from those already on it
local function putOn(player: Player, model: Instance, part: BasePart)
	local half = part.Size / 2
	local others: { Vector3 } = {}
	for _, p in Players:GetPlayers() do
		local r = rootOf(p)
		if p ~= player and r and p:GetAttribute("PadName") == model.Name then
			table.insert(others, part.CFrame:PointToObjectSpace(r.Position))
		end
	end
	local spots = { Vector3.zero }
	local sx, sz = math.max(0, half.X - 2), math.max(0, half.Z - 2)
	for _, c in { { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } } do
		table.insert(spots, Vector3.new(c[1] * sx, 0, c[2] * sz))
	end
	local best, bestGap = spots[1], -1
	for _, s in spots do
		local gap = math.huge
		for _, o in others do
			gap = math.min(gap, Vector2.new(s.X - o.X, s.Z - o.Z).Magnitude)
		end
		if gap > bestGap + 0.01 then
			best, bestGap = s, gap
		end
	end
	local at = part.CFrame:PointToWorldSpace(Vector3.new(best.X, half.Y, best.Z)) + Vector3.new(0, standHeight(player) + 0.1, 0)
	local away = part.CFrame:VectorToWorldSpace(-frontAxis(part))
	place(player, at, away)
end
-- in front of a busy pad, facing it
local castParams = RaycastParams.new()
castParams.FilterType = Enum.RaycastFilterType.Exclude
local function putFront(player: Player, part: BasePart)
	local half = part.Size / 2
	local axis = frontAxis(part)
	local side = Vector3.new(1 - math.abs(axis.X), 0, 1 - math.abs(axis.Z)) -- along the front edge
	local along = (math.random() * 2 - 1) * 2.5
	local wait = num(part, "WaitDistance", WAIT) -- (A, 2026-12-13, bigger pads) a Pad's WaitDistance attribute: the boulevard pads use 4.5 so the spot stays on their own half of the path
	local rel = axis * (Vector3.new(half.X, 0, half.Z) + Vector3.new(wait, 0, wait)) + side * along
	local spot = part.CFrame:PointToWorldSpace(Vector3.new(rel.X, 0, rel.Z))
	local chars = {}
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(chars, p.Character)
		end
	end
	castParams.FilterDescendantsInstances = chars
	local hit = workspace:Raycast(spot + Vector3.new(0, 8, 0), Vector3.new(0, -30, 0), castParams)
	local floorY = if hit then hit.Position.Y else part.Position.Y + half.Y
	local at = Vector3.new(spot.X, floorY + standHeight(player) + 0.1, spot.Z)
	place(player, at, part.Position - at)
end

local lastPress: { [Player]: number } = {}
local function sendFront(player: Player, model: Instance, part: BasePart)
	putFront(player, part)
	remote:FireClient(player, "Go", model.Name, "front", 0)
	LoopState.Notify(player, BUSY_TEXT, "info")
end
remote.OnServerEvent:Connect(function(player: Player, kind: unknown)
	if kind ~= "Play" then
		return
	end
	local now = os.clock()
	if now - (lastPress[player] or -math.huge) < COOLDOWN then
		return
	end
	lastPress[player] = now
	local root = rootOf(player)
	if not root or not canPlay(player) then
		return
	end
	local model, how = pick(player, root.Position)
	if not model then
		return
	end
	local part = model:FindFirstChild("Pad") :: BasePart
	if how == "front" then
		sendFront(player, model, part)
		return
	end
	holds[model] = { Player = player, Until = now + HOLD } -- (so a second press in the same instant picks another pad)
	putOn(player, model, part)
end)
Players.PlayerRemoving:Connect(function(p)
	lastPress[p] = nil
	for m, h in holds do
		if h.Player == p then
			holds[m] = nil
		end
	end
end)
