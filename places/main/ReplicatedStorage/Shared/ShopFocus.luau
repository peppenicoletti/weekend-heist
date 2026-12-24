--!strict
-- ShopFocus (Agent B, 2026-12-04, record B-2026-12-04-shop-ui-focus; user: "ogni tanto le ui dei tool e dei gamepass si
-- overlappano, fixa. in base all'item o gamepass che sei piu vicino ti si apre la ui"). Client only.
-- One shop UI at a time. RackDisplay (the tool, bag and weapon racks) and PassSpotClient (the game-pass stands) each
-- offer their own pick with its flat distance from the character; the nearer pick wins, and only the winner's card and
-- prompt show. A challenger must be MARGIN studs nearer to take over (no flicker at equal distance). An offer older than
-- STALE seconds no longer counts (its script stopped offering).
-- The winner can post the screen rectangle its UI covers (viewport pixels, as WorldToViewportPoint); RackDisplay fades
-- its floating labels there (they are AlwaysOnTop and would draw over a pass card).

local ShopFocus = {}

local MARGIN = 0.75 -- studs
local STALE = 0.4 -- seconds

type Offer = { Dist: number, At: number }
local offers: { [string]: Offer } = {}
local current: string? = nil
local blocks: { [string]: { Rect: Rect, At: number } } = {}

local function decide()
	local now = os.clock()
	local best: string?, bestD = nil, math.huge
	for owner, o in offers do
		if now - o.At > STALE then
			offers[owner] = nil
		elseif o.Dist < bestD then
			best, bestD = owner, o.Dist
		end
	end
	local cur = if current then offers[current] else nil
	if cur and best ~= current and cur.Dist <= bestD + MARGIN then
		best = current
	end
	current = best
end

-- owner: "Rack" or "Pass". dist: the owner's pick, in studs from the character (flat); nil: nothing to show
function ShopFocus.offer(owner: string, dist: number?)
	if dist == nil then
		offers[owner] = nil
		blocks[owner] = nil
	else
		offers[owner] = { Dist = dist, At = os.clock() }
	end
	decide()
end

-- true when this owner's pick is the one whose UI may show now
function ShopFocus.mine(owner: string): boolean
	decide()
	return current == owner
end

-- the screen area this owner's UI covers now (nil: none)
function ShopFocus.block(owner: string, rect: Rect?)
	blocks[owner] = if rect then { Rect = rect, At = os.clock() } else nil
end

-- does the box min..max (viewport pixels) overlap another owner's UI?
function ShopFocus.blocked(owner: string, min: Vector2, max: Vector2): boolean
	local now = os.clock()
	for who, b in blocks do
		if who ~= owner and now - b.At <= STALE then
			local r = b.Rect
			if min.X < r.Max.X and max.X > r.Min.X and min.Y < r.Max.Y and max.Y > r.Min.Y then
				return true
			end
		end
	end
	return false
end

return ShopFocus
