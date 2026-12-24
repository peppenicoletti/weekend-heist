--!nonstrict
-- XmasTile (Agent A, 2026-12-18): binds StarterGui/WH_XmasTile (FolkXmasUI.tile), the XMAS CRATES tile beside PLAY. It reads
-- WH_LobbyPlay's PLAY button position at runtime (WH_LobbyPlay itself is never edited): left of PLAY on a desktop, right of it
-- on a phone. Shown only in the lobby while the policy answer is known (a restricted account sees XMAS SHOP / FOR CANES
-- instead; nobody sees a crate tile while it is still loading) and the event is not closed. The tile opens WH_LobbyCrates.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Folk = require(ReplicatedStorage:WaitForChild("FolkStudUI"))
local X = require(ReplicatedStorage:WaitForChild("FolkXmasUI"))
local D = require(Shared:WaitForChild("XmasUI"):WaitForChild("XmasUiData"))
local Device = Folk.Device

local M = {}
local GAP = 14
local TILE_CY = 68 / 126 -- the Tile button's centre inside the 126 px high root: the BUTTON (not the root) is centred on PLAY

function M.start(gui, crates)
	local root = gui.Root
	local tile = root.Stage.Tile
	local seen = false -- the NEW! sticker goes once the window was opened this session
	local pg = player:WaitForChild("PlayerGui")

	local function playButton()
		local g = pg:FindFirstChild("WH_LobbyPlay")
		return g, g and g:FindFirstChild("Play", true)
	end
	-- the touch controls (jump button, thumbstick) as rects in THIS gui's own space
	local function shownIn(o, top)
		local c = o
		while c and c ~= top do
			if c:IsA("GuiObject") and not c.Visible then
				return false
			end
			c = c.Parent
		end
		return true
	end
	local function touchRects()
		local out = {}
		local tg = pg:FindFirstChild("TouchGui")
		if not (tg and tg:IsA("ScreenGui") and tg.Enabled) then
			return out
		end
		local origin = gui.AbsolutePosition
		for _, n in ipairs({ "JumpButton", "ThumbstickStart", "ThumbstickFrame" }) do
			local o = tg:FindFirstChild(n, true)
			if o and o:IsA("GuiObject") and o.AbsoluteSize.X > 4 and shownIn(o, tg) then
				local p = o.AbsolutePosition - origin
				out[#out + 1] = { p.X, p.Y, p.X + o.AbsoluteSize.X, p.Y + o.AbsoluteSize.Y }
			end
		end
		return out
	end
	local function place()
		local g, play = playButton()
		if not (g and play and play:IsA("GuiObject") and play.AbsoluteSize.X > 4) then
			return false
		end
		local c = Device ~= nil and Device.compact() == true
		-- both guis ignore the top bar inset, but a ScreenGui's AbsolutePosition can read (0, -inset) (measured in Studio:
		-- 58 px off): take Play's position relative to THIS gui's own origin
		local pos, size = play.AbsolutePosition - gui.AbsolutePosition, play.AbsoluteSize
		local y = pos.Y + size.Y / 2
		-- (review 2026-12-18) the tile always stays inside the screen: right of PLAY on a phone unless it would leave the screen,
		-- then left of PLAY; if neither side has room, against the screen edge
		local w, sw = root.AbsoluteSize.X, gui.AbsoluteSize.X
		local margin = 8
		local rightFits = pos.X + size.X + GAP + w <= sw - margin
		local leftFits = pos.X - GAP - w >= margin
		local onRight = if c then (rightFits or not leftFits) else not leftFits and rightFits
		local function put(x, ax, yy)
			root.AnchorPoint = Vector2.new(ax, TILE_CY)
			root.Position = UDim2.fromOffset(x, yy or y)
		end
		if onRight then
			local x = pos.X + size.X + GAP
			if w > 0 and sw > 0 then
				x = math.clamp(x, margin, math.max(margin, sw - margin - w))
			end
			put(x, 0)
		else
			put(math.max(pos.X - GAP, margin + w), 1)
		end
		-- (emulator pass 2026-12-18) on a touch screen the tile must not sit on the jump button or the thumbstick (Studio's
		-- phone emulator showed it touching the jump button). If it does: right of PLAY with a small gap, then left of PLAY,
		-- then centred above PLAY. The tile button's rect is worked out from the root's position, not read back.
		local touch = touchRects()
		if #touch > 0 then
			local rs, ts = root.AbsoluteSize, tile.AbsoluteSize
			local ox = tile.AbsolutePosition.X - root.AbsolutePosition.X
			local oy = tile.AbsolutePosition.Y - root.AbsolutePosition.Y
			local function blocked()
				local ap, p = root.AnchorPoint, root.Position
				local x0 = p.X.Offset - ap.X * rs.X + ox
				local y0 = p.Y.Offset - ap.Y * rs.Y + oy
				local x1, y1 = x0 + ts.X, y0 + ts.Y
				if x0 < margin or x1 > sw - margin or y0 < 0 then
					return true
				end
				for _, r in ipairs(touch) do
					if x0 < r[3] + 4 and x1 > r[1] - 4 and y0 < r[4] + 4 and y1 > r[2] - 4 then
						return true
					end
				end
				return false
			end
			if blocked() then
				local tries = {
					function() put(pos.X + size.X + 10 - ox, 0) end,
					function() put(pos.X + size.X + 4 - ox, 0) end,
					function() put(pos.X - GAP, 1) end,
					function() put(pos.X - 6 + (rs.X - ox - ts.X), 1) end,
					function() put(pos.X + size.X / 2, 0.5, pos.Y - 8 - ts.Y / 2) end,
				}
				local ok = false
				for _, f in ipairs(tries) do
					f()
					if not blocked() then
						ok = true
						break
					end
				end
				if not ok then
					tries[1]()
				end
			end
		end
		return g.Enabled
	end

	local function paint()
		local st = D.State()
		local show = player:GetAttribute("InLobby") == true and st.loaded and st.policyKnown and st.eventPhase ~= "closed"
		local restricted = not st.paidAllowed
		tile.Title.Visible = not restricted
		-- (polish) a restricted account sees the shop bag, not the crate gift box ("hide, do not tease")
		local iconR = tile:FindFirstChild("IconR")
		if iconR then
			iconR.Visible = restricted
			tile.Icon.Visible = not restricted
		end
		tile.Cane.Visible = not restricted
		tile.Balance.Visible = not restricted
		tile.TitleR.Visible = restricted
		local drop = tile:FindFirstChild("TitleRDrop")
		if drop then
			drop.Visible = restricted
		end
		tile.SubR.Visible = restricted
		tile.Balance.Text = X.commas(st.balance.total)
		tile.New.Visible = not seen
		local placed = place()
		gui.Enabled = show and placed
	end

	Folk.live(gui, {
		open = function()
			seen = true
			if crates then
				crates.open()
			end
			paint()
		end,
	})
	D.Changed:Connect(paint)
	player:GetAttributeChangedSignal("InLobby"):Connect(paint)
	if Device then
		Device.Changed:Connect(paint)
	end
	-- (round 5) one provider error never kills the loop: the next tick repaints (each new error text is warned once)
	local warned = nil
	task.spawn(function()
		while gui.Parent do
			local ok, err = pcall(paint)
			if not ok and warned ~= tostring(err) then
				warned = tostring(err)
				warn("XmasTile: " .. warned)
			end
			task.wait(0.5)
		end
	end)
	paint()
end

return M
