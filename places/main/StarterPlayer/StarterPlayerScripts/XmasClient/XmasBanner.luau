--!nonstrict
-- XmasBanner (Agent A, 2026-12-18): binds StarterGui/WH_XmasBanner (FolkXmasUI.banner), the end-of-event banner: "N DAYS LEFT"
-- for the cane packs (6 Jan) and the crates (13 Jan); gold, red when urgent. The text and the dates come from
-- XmasUiData.Banner() (dates in its config). Lobby only; X hides it for this session until the banner changes; GO TO SHOP
-- opens the crate window.
-- (round 5) It never overlaps the lobby's other HUD. Every visible element of the lobby HUD guis (the left rail, the top-right
-- panels, the pass card, ...; all read-only here) is measured at runtime relative to THIS gui's own origin (a ScreenGui's
-- AbsolutePosition can read 58 px off), and the banner takes the free band between them: the Wide layout (1000 design px)
-- when it fits, else the Compact one (640), at the wanted height or the nearest height where a band is free. With no free band
-- at all it stays hidden (gui attribute NoRoom) instead of covering anything.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Folk = require(ReplicatedStorage:WaitForChild("FolkStudUI"))
local X = require(ReplicatedStorage:WaitForChild("FolkXmasUI"))
local D = require(Shared:WaitForChild("XmasUI"):WaitForChild("XmasUiData"))
local Device = Folk.Device

local M = {}
local GAP, MARGIN, WANT_TOP = 12, 8, 150
local DESIGN = { Wide = Vector2.new(1000, 214), Compact = Vector2.new(640, 214) }
-- the lobby HUD guis the banner keeps clear of (every WH_Lobby* HUD below the windows' DisplayOrder 30, and these)
local HUD_GUIS = { WH_PassCard = true, UpgradeRail = true, WH_GameSettingsButton = true, WH_XmasTile = true }
local REFRESH = 2 -- (polish) the obstacle list is re-collected at most every 2 s unless the viewport or a lobby gui's Enabled changed

-- Pure: where a w x h box goes on a sw x sh screen without touching an obstacle ({ x0, y0, x1, y1 } in px, each kept GAP away)
-- or the screen edge. It tries the wanted top first, then the tops just below and just above each obstacle (nearest first).
-- Returns x, y (the box's top left) or nil.
function M.solve(sw, sh, w, h, obs, wantTop)
	local tops = { wantTop }
	for _, o in ipairs(obs) do
		tops[#tops + 1] = o.y1 + GAP
		tops[#tops + 1] = o.y0 - GAP - h
	end
	table.sort(tops, function(a, b)
		return math.abs(a - wantTop) < math.abs(b - wantTop)
	end)
	for _, top in ipairs(tops) do
		if top >= MARGIN and top + h <= sh - MARGIN then
			local lo, hi = MARGIN, sw - MARGIN
			for _, o in ipairs(obs) do
				if o.y0 - GAP < top + h and o.y1 + GAP > top then
					if (o.x0 + o.x1) / 2 < sw / 2 then
						lo = math.max(lo, o.x1 + GAP)
					else
						hi = math.min(hi, o.x0 - GAP)
					end
				end
			end
			if hi - lo >= w then
				return math.clamp(sw / 2 - w / 2, lo, hi - w), top
			end
		end
	end
	return nil
end

local function shown(o, g)
	local c = o
	while c and c ~= g do
		if c:IsA("GuiObject") and not c.Visible then
			return false
		end
		c = c.Parent
	end
	return true
end
-- an element that draws something (a transparent container does not block anything)
local function solid(d)
	if d:IsA("GuiButton") then
		return true
	elseif d:IsA("ImageLabel") then
		return d.Image ~= "" and d.ImageTransparency < 0.95
	elseif d:IsA("TextLabel") then
		return d.Text ~= "" and d.TextTransparency < 0.95
	elseif d:IsA("Frame") then
		return d.BackgroundTransparency < 0.95
	end
	return false
end
-- the rects (px, from the banner gui's own origin) of everything visible in the lobby HUD guis
function M.collect(gui)
	local obs = {}
	local pg = gui.Parent
	if not pg then
		return obs
	end
	local sw, sh = gui.AbsoluteSize.X, gui.AbsoluteSize.Y
	local origin = gui.AbsolutePosition
	for _, g in ipairs(pg:GetChildren()) do
		if g:IsA("ScreenGui") and g ~= gui and g.Enabled and g.DisplayOrder < 30 and g.Name ~= "WH_LobbyCrates"
			and (string.sub(g.Name, 1, 8) == "WH_Lobby" or HUD_GUIS[g.Name]) then
			for _, d in ipairs(g:GetDescendants()) do
				if d:IsA("GuiObject") and solid(d) then
					local sz = d.AbsoluteSize
					if sz.X >= 6 and sz.Y >= 6 and not (sz.X >= sw * 0.9 and sz.Y >= sh * 0.9) and shown(d, g) then
						local p = d.AbsolutePosition - origin
						if p.X + sz.X > 0 and p.X < sw and p.Y + sz.Y > 0 and p.Y < sh then
							obs[#obs + 1] = { x0 = p.X, y0 = p.Y, x1 = p.X + sz.X, y1 = p.Y + sz.Y }
						end
					end
				end
			end
		end
	end
	return obs
end

-- (polish) cached obstacle list: re-collect when the viewport size changed, a lobby / HUD gui was enabled or disabled, or after REFRESH seconds
local cache = { gui = nil, list = nil, sx = 0, sy = 0, bits = 0, n = 0, at = -math.huge }
function M.collectCached(gui)
	local pg = gui.Parent
	local sx, sy = gui.AbsoluteSize.X, gui.AbsoluteSize.Y
	local bits, n = 0, 0
	if pg then
		for _, g in ipairs(pg:GetChildren()) do
			if g ~= gui and g:IsA("ScreenGui") and (string.sub(g.Name, 1, 8) == "WH_Lobby" or HUD_GUIS[g.Name]) then
				n += 1
				bits = bits * 2 + (if g.Enabled then 1 else 0)
			end
		end
	end
	local now = os.clock()
	if cache.list and cache.gui == gui and cache.sx == sx and cache.sy == sy and cache.bits == bits and cache.n == n and now - cache.at < REFRESH then
		return cache.list
	end
	cache.gui, cache.list, cache.sx, cache.sy, cache.bits, cache.n, cache.at = gui, M.collect(gui), sx, sy, bits, n, now
	return cache.list
end

function M.start(gui, crates)
	local root = gui.Root
	local stage = root.Stage
	local dismissed = nil -- the banner key (kind .. daysLeft) hidden by X
	local shownKey = nil
	local warned = nil

	-- choose the layout and the spot: Wide when it fits (never on a phone), else Compact. Returns false when no free band exists.
	local function place()
		local fit = root.Fit.Scale
		local sw, sh = gui.AbsoluteSize.X, gui.AbsoluteSize.Y
		if sw < 50 or sh < 50 or fit <= 0 then
			return false
		end
		local obs = M.collectCached(gui)
		local order = if Device ~= nil and Device.compact() == true then { "Compact" } else { "Wide", "Compact" }
		for _, name in ipairs(order) do
			local w, h = DESIGN[name].X * fit, DESIGN[name].Y * fit
			local x, y = M.solve(sw, sh, w, h, obs, WANT_TOP)
			if x then
				for _, n in ipairs({ "Wide", "Compact" }) do
					stage[n].Visible = n == name
				end
				root.AnchorPoint = Vector2.new(0, 0)
				root.Size = UDim2.fromOffset(DESIGN[name].X, DESIGN[name].Y)
				local px, py = math.floor(x + 0.5), math.floor(y + 0.5)
				if root.Position.X.Offset ~= px or root.Position.Y.Offset ~= py or root.Position.X.Scale ~= 0 then
					root.Position = UDim2.fromOffset(px, py)
				end
				M.last = { layout = name, x = x, y = y, w = w, h = h, obstacles = #obs }
				return true
			end
		end
		return false
	end

	local function paint()
		local b = D.Banner()
		local key = b and (b.kind .. ":" .. tostring(b.daysLeft)) or nil
		if not b or key == dismissed or player:GetAttribute("InLobby") ~= true then
			gui.Enabled = false
			shownKey = nil
			return
		end
		for _, name in ipairs({ "Wide", "Compact" }) do
			local f = stage[name]
			f.Title.Text = b.title
			f.TitleDrop.Text = b.title
			f.Text.Text = if name == "Compact" and b.bodyShort then b.bodyShort else b.body
		end
		X.setBannerUrgent(gui, b.urgent == true)
		if not place() then
			-- no free band: stay hidden rather than cover the lobby's buttons
			gui.Enabled = false
			shownKey = nil
			gui:SetAttribute("NoRoom", true)
			return
		end
		gui:SetAttribute("NoRoom", nil)
		if shownKey ~= key then
			shownKey = key
			Folk.pop(gui)
		end
		gui.Enabled = true
	end
	local safePaint
	function safePaint()
		local ok, err = pcall(paint)
		if not ok and warned ~= tostring(err) then
			warned = tostring(err)
			warn("XmasBanner: " .. warned)
		end
	end

	Folk.live(gui, {
		close = function()
			local b = D.Banner()
			dismissed = b and (b.kind .. ":" .. tostring(b.daysLeft)) or nil
			safePaint()
		end,
		shop = function()
			if crates then
				crates.open()
			end
		end,
	})
	D.Changed:Connect(safePaint)
	player:GetAttributeChangedSignal("InLobby"):Connect(safePaint)
	if Device then
		Device.Changed:Connect(safePaint)
	end
	-- (round 5) the free band moves with the screen and the other HUD, so the banner is placed again twice a second; one provider
	-- or layout error never kills the loop (each new error text is warned once)
	task.spawn(function()
		while gui.Parent do
			safePaint()
			task.wait(0.5)
		end
	end)
	M.tick = safePaint -- tests call the same function the loop calls
	safePaint()
end

return M
