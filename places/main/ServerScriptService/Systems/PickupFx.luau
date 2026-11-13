--!strict
-- PickupFx (Agent A, 2026-11-13): who sees which pickup effect. User 2026-11-13: each player sees their own pickups
-- exactly as before; other players' pickups are simpler, with fewer details.
--   * The grabber gets every item, as before: Remotes/GrabFx (grabber, cframes, kinds, requestId). MountainGrab settles
--     the prediction and plays the snaps, the flyers and the "+N".
--   * Everyone else gets at most one small message per grabber every WINDOW seconds: Remotes/GrabFxOthers, an
--     UnreliableRemoteEvent (a lost one is only a missed puff), with (grabber, centre, count, gold, diamond).
--     MountainGrab shows a few generic flyers from that spot. Players farther than RANGE studs get nothing.
-- Purely cosmetic: VaultSystem has already done the take (and the accounting) before any of this runs.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WINDOW = 0.25 -- seconds: the other players get at most one message per grabber in this time
local RANGE = 160 -- studs from the pickups: players farther away could not see them

local PickupFx = {}

type Pending = { Count: number, Gold: number, Diamond: number, Sum: Vector3 }
local pending: { [Player]: Pending } = {}
local grabFx: RemoteEvent? = nil
local othersFx: UnreliableRemoteEvent? = nil

-- Main creates both remotes at start-up (Remotes folder); found once, then cached
local function remotes(): (RemoteEvent?, UnreliableRemoteEvent?)
	if not (grabFx and othersFx) then
		local folder = ReplicatedStorage:FindFirstChild("Remotes")
		local full = folder and folder:FindFirstChild("GrabFx")
		local light = folder and folder:FindFirstChild("GrabFxOthers")
		if full and full:IsA("RemoteEvent") then
			grabFx = full
		end
		if light and light:IsA("UnreliableRemoteEvent") then
			othersFx = light
		end
	end
	return grabFx, othersFx
end

-- the grabber: every item, unchanged
function PickupFx.ToGrabber(player: Player, cframes: { CFrame }, kinds: { string }?, requestId: number?)
	local full = remotes()
	if full and player.Parent then
		full:FireClient(player, player, cframes, kinds, requestId)
	end
end

local function flush(player: Player)
	local p = pending[player]
	pending[player] = nil
	local _, light = remotes()
	if not p or not light or not player.Parent or p.Count <= 0 then
		return
	end
	local centre = p.Sum / p.Count
	for _, other in Players:GetPlayers() do
		if other ~= player then
			local character = other.Character
			local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
			if root and root:IsA("BasePart") and (root.Position - centre).Magnitude <= RANGE then
				light:FireClient(other, player, centre, p.Count, p.Gold, p.Diamond)
			end
		end
	end
end

-- everyone else: added up here and sent once per WINDOW
function PickupFx.ToOthers(player: Player, cframes: { CFrame }, kinds: { string }?)
	if #cframes == 0 or #Players:GetPlayers() < 2 then
		return
	end
	local p = pending[player]
	if not p then
		p = { Count = 0, Gold = 0, Diamond = 0, Sum = Vector3.zero }
		pending[player] = p
		task.delay(WINDOW, flush, player)
	end
	for i, cf in cframes do
		if typeof(cf) == "CFrame" then
			p.Count += 1
			p.Sum += cf.Position
			local kind = if kinds then kinds[i] else nil
			if kind == "Gold" then
				p.Gold += 1
			elseif kind == "Diamond" then
				p.Diamond += 1
			end
		end
	end
end

-- both at once (one hand grab)
function PickupFx.Send(player: Player, cframes: { CFrame }, kinds: { string }?, requestId: number?)
	PickupFx.ToGrabber(player, cframes, kinds, requestId)
	PickupFx.ToOthers(player, cframes, kinds)
end

Players.PlayerRemoving:Connect(function(player)
	pending[player] = nil
end)

return PickupFx
