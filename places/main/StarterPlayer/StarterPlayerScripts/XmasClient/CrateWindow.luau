--!nonstrict
-- CrateWindow (Agent A, 2026-12-18, record A-2026-12-18-xu18-19-xmas-ui): binds StarterGui/WH_LobbyCrates (FolkXmasUI.crates).
--   * Reads only Shared/XmasUI/XmasUiData: State, Odds, Packs, FixedShop, NewConfirmToken, Open, BuyFixed. The odds are shown
--     exactly as the data layer returns them; this client never rolls and never computes a percentage.
--   * Views (one at a time): Shop (crates + cane packs), Fixed (the restricted fixed-price shop), Notice (LOADING / closed),
--     Odds, Reveal. policyKnown false = LOADING, never the restricted shop; paidAllowed false = the Fixed shop.
--   * EVERY open asks first (OPEN, OPEN AGAIN too: no "don't ask again"); each confirm gets a fresh token.
--   * Lobby only: closes on leaving the lobby, a pad (PadName), death, the character's removal, a teleport and a 1 s watchdog.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local GuiService = game:GetService("GuiService")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Folk = require(ReplicatedStorage:WaitForChild("FolkStudUI"))
local X = require(ReplicatedStorage:WaitForChild("FolkXmasUI"))
local D = require(Shared:WaitForChild("XmasUI"):WaitForChild("XmasUiData"))
local Feedback = require(Shared:WaitForChild("Feedback"))
local Device = Folk.Device

local M = {}

local WHITE, GOLD, SOFT, DIM = Color3.new(1, 1, 1), Color3.fromHex("FFD84A"), Color3.fromHex("D8C8FF"), Color3.fromHex("A79BC4")
local CRATE = (D.Config and D.Config.Crate and D.Config.Crate.id) or "xmas_crate"
local SIZE = { Wide = Vector2.new(1620, 960), Compact = Vector2.new(1180, 580) }
local NEED = { Wide = Vector2.new(1644, 984), Compact = Vector2.new(1192, 594) }
local ERRORS = {
	LOADING = "ONE MOMENT: THE SHOP IS STILL LOADING.",
	RESTRICTED = "CRATES ARE NOT AVAILABLE IN YOUR REGION.",
	CLOSED = "THE CHRISTMAS CRATES ARE CLOSED.",
	NOCONFIRM = "PLEASE CONFIRM FIRST.",
	CONFIRM_USED = "THAT CONFIRMATION WAS USED: TRY AGAIN.",
	FUNDS = "NOT ENOUGH CANES.",
	BADCRATE = "THAT CRATE IS NOT AVAILABLE.",
	OWNED = "YOU ALREADY OWN THIS.",
	BADITEM = "THAT ITEM IS NOT FOR SALE.",
	NOT_RESTRICTED = "THIS SHOP IS NOT FOR YOUR ACCOUNT.",
	UNAVAILABLE = "THAT IS NOT AVAILABLE RIGHT NOW.",
	BUSY = "ONE MOMENT: TRY AGAIN.",
	NOT_IN_LOBBY = "GO BACK TO THE LOBBY TO OPEN CRATES.",
}
local ERROR_DEFAULT = "THAT DID NOT WORK: TRY AGAIN."
local VIEWS = { "Shop", "Odds", "Fixed", "Notice", "Reveal" }
local WIDE_COL = { toolCommon = "ColA", toolRare = "ColA", weaponSkin = "ColB", gems = "ColB", exclusiveEpic = "ColB", class = "ColC", tool = "ColC" }

local gui, W, K, OV, root = nil, nil, nil, nil, nil
local icons = {}
local session = nil -- { conns } while the window is open
local view = "Shop"
local viewBefore = "Shop" -- where the Odds window returns to
local revealRes = nil -- the last open's result (the Reveal view)
local pendingRes = nil -- an open's result that arrived after the window closed: shown as the Reveal at the next open
local pendingNote = nil -- (round 5) a fixed-shop buy that succeeded after the window closed: toasted at the next open
local fixedSig = {} -- (round 5) per layout: the fixed shop's cards last built (a repaint with the same items, owned flags, prices, balance and tab keeps them)
local busy = false -- an open or a purchase is under way
local inFlight = false -- (round 4) a D.Open / D.BuyFixed call is out: closeWindow never clears it, only the call's own return does
local packLocked = false -- (round 4) a D.BuyPack call has not returned yet
local packPending = false -- (round 4) a Robux prompt is up: the pack buttons stay grey until the next Changed or 15 s
local packTurn = 0
local confirmEvent = nil -- BindableEvent while the confirm is up
local confirmUp = false
local confirmPrice = nil -- the price the open confirm shows (a crate, or a fixed-shop item)
local oddsSig = {} -- per layout: the odds rows last built (a repaint with the same data keeps the rows)
local toast, toastTurn = nil, 0
local tweenOf = {}

local function commas(n)
	return X.commas(n)
end
local function reduced()
	return player:GetAttribute("ReduceEffects") == true or GuiService.ReducedMotionEnabled
end
local function compact()
	return Device ~= nil and Device.compact() == true
end
local function layout()
	return if compact() then K else W
end
local function active()
	return { layout() } -- only the layout the player sees is painted
end
local function find(o, path)
	for part in path:gmatch("[^%.]+") do
		if not o then
			return nil
		end
		o = o:FindFirstChild(part)
	end
	return o
end
local function setText(o, str)
	if o then
		o.Text = str
	end
end
local function vis(o, on)
	if o then
		o.Visible = on
	end
end
local function inLobby()
	return player:GetAttribute("InLobby") == true and player:GetAttribute("PadName") == nil
end
local function selectFirst()
	task.defer(function()
		if gui and gui.Enabled then
			if confirmUp then
				-- (polish) the confirm owns the focus: never walk it back to the shop behind the dim
				if Device ~= nil and Device.input() == "gamepad" and OV then
					local o = OV.Confirm:FindFirstChild("Open")
					if o and o:IsA("GuiButton") and o.Visible then
						GuiService.SelectedObject = o
					end
				end
				return
			end
			pcall(Folk.selectFirst, gui)
			-- (gamepad) the shop starts on OPEN, not on the pack arrow that happens to be the top-most button
			if view == "Shop" and not confirmUp and Device ~= nil and Device.input() == "gamepad" then
				local o = find(layout(), "Shop.CratePanel.Open")
				if o and o:IsA("GuiButton") and o.Visible then
					GuiService.SelectedObject = o
				end
			end
		end
	end)
end

-- (polish) while the confirm is up, every button behind the dim is not selectable (a gamepad cannot walk out of the confirm); restored on close
local lockedPrev = {}
local function lockBehind(on)
	if on then
		for _, d in ipairs(gui:GetDescendants()) do
			if d:IsA("GuiButton") and not d:IsDescendantOf(OV.Confirm) and lockedPrev[d] == nil then
				lockedPrev[d] = d.Selectable
				d.Selectable = false
			end
		end
	else
		for b, prev in pairs(lockedPrev) do
			if b.Parent then
				b.Selectable = prev
			end
		end
		lockedPrev = {}
	end
end

-- a short notice at the foot of the window (errors, purchases)
local function say(msg, good)
	if not toast then
		return
	end
	toastTurn += 1
	local turn = toastTurn
	toast.Text.Text = msg
	toast.Stroke.Color = if good then Color3.fromHex("6FD84A") else Color3.fromHex("FF5A4A")
	toast.Visible = true
	Feedback.play(if good then "Good" else "Refuse")
	task.delay(3.2, function()
		if toastTurn == turn then
			toast.Visible = false
		end
	end)
end
local function errText(code)
	return ERRORS[code] or ERROR_DEFAULT
end

------------------------------------------------------------------ layout and views
local function applyLayout()
	local c = compact()
	W.Visible, K.Visible = not c, c
	local key = if c then "Compact" else "Wide"
	root.Size = UDim2.fromOffset(SIZE[key].X, SIZE[key].Y)
	gui:SetAttribute("Layout", key)
	gui:SetAttribute("NeedW", NEED[key].X)
	gui:SetAttribute("NeedH", NEED[key].Y)
end
local function setView(name)
	view = name
	for _, l in ipairs({ W, K }) do
		for _, v in ipairs(VIEWS) do
			vis(l:FindFirstChild(v), v == name)
		end
	end
	selectFirst()
end
local function homeView(st)
	if not st.loaded or not st.policyKnown or st.eventPhase == "closed" then
		return "Notice"
	end
	return if st.paidAllowed then "Shop" else "Fixed"
end

-- (emulator pass 2026-12-18) on a phone Roblox's own top-bar buttons (menu, chat) sit over the top-left of the window. Every
-- window title moves right of them, and the confirm moves down below them when there is room. Positions are worked out from the
-- parent's position and the stored home offset, so calling this again (any frame, any number of times) gives the same result.
local function clearTopbar()
	if not (gui and root and W and K and OV) then
		return
	end
	local tb = GuiService.TopbarInset
	local inset = GuiService:GetGuiInset()
	local rx1 = tb.Min.X - inset.X
	local ry0, ry1 = -inset.Y, tb.Max.Y - inset.Y
	local s = root.AbsoluteSize.X / math.max(1, root.Size.X.Offset)
	if s <= 0 then
		return
	end
	for _, l in ipairs({ W, K }) do
		for _, d in ipairs(l:GetDescendants()) do
			if d:IsA("TextLabel") and (d.Name == "Title" or d.Name == "TitleDrop") and d.Parent:IsA("GuiObject") then
				local p = d.Position
				local hx = d:GetAttribute("TbHomeX")
				if hx == nil then
					hx = p.X.Offset
					d:SetAttribute("TbHomeX", hx)
				end
				local par = d.Parent
				local x0 = par.AbsolutePosition.X + p.X.Scale * par.AbsoluteSize.X + hx * s - d.AnchorPoint.X * d.AbsoluteSize.X
				local y0 = d.AbsolutePosition.Y
				local dx = 0
				if rx1 > 0 and y0 < ry1 and y0 + d.AbsoluteSize.Y > ry0 and x0 < rx1 + 8 then
					dx = (rx1 + 8 - x0) / s
				end
				d.Position = UDim2.new(p.X.Scale, hx + dx, p.Y.Scale, p.Y.Offset)
			end
		end
	end
	local cf = OV:FindFirstChild("Confirm")
	if cf then
		local p = cf.Position
		local hy = cf:GetAttribute("TbHomeY")
		if hy == nil then
			hy = p.Y.Offset
			cf:SetAttribute("TbHomeY", hy)
		end
		local par = cf.Parent
		local top = par.AbsolutePosition.Y + p.Y.Scale * par.AbsoluteSize.Y + hy * s - cf.AnchorPoint.Y * cf.AbsoluteSize.Y
		local left = par.AbsolutePosition.X + p.X.Scale * par.AbsoluteSize.X + p.X.Offset * s - cf.AnchorPoint.X * cf.AbsoluteSize.X
		local dy = 0
		if rx1 > 0 and top < ry1 + 6 and left < rx1 then
			local room = (gui.AbsolutePosition.Y + gui.AbsoluteSize.Y - 4) - (top + cf.AbsoluteSize.Y)
			dy = math.clamp(ry1 + 6 - top, 0, math.max(0, room))
		end
		cf.Position = UDim2.new(p.X.Scale, p.X.Offset, p.Y.Scale, hy + dy / s)
	end
end

------------------------------------------------------------------ painting
local function paintNotice(st)
	for _, l in ipairs(active()) do
		local n = l.Notice
		if not st.loaded or not st.policyKnown then
			setText(n.Head, "LOADING...")
			setText(n.Text, "Checking what is available for your account. One moment.")
		else
			setText(n.Head, "CRATES ARE CLOSED")
			setText(n.Text, "The Christmas event is over. Canes you earned became gems; canes you bought never expire.")
		end
	end
end

local function paintBalanceValues(st)
	local t = commas(st.balance.total)
	for _, l in ipairs({ W, K }) do
		setText(find(l, "Shop.Balance.Value"), t)
		setText(find(l, "Fixed.Balance.Value"), t)
		setText(find(l, "Reveal.BalanceLine.Value"), t)
	end
end

local function numColor(str, hex)
	return (string.gsub(str, "%d+", function(n)
		return "<font color=\"#" .. hex .. "\">" .. n .. "</font>"
	end, 1))
end

local function pityText(isCompact, kind, n)
	local what = if kind == "epic" then (if isCompact then "EPIC" else "EPIC OR BETTER") else (if isCompact then "TOOL" else "CHRISTMAS TOOL")
	if n <= 1 then
		return what .. " <font color=\"#FFD84A\">NEXT OPEN</font>"
	end
	return what .. " IN <font color=\"#FFD84A\">" .. n .. "</font> OPENS"
end

local function paintShop(st)
	local _, info = D.Odds(CRATE)
	local price = st.prices.crate
	local packs = D.Packs()
	local dates = D.Config.Dates
	for i, l in ipairs(active()) do
		local isC = l == K
		local S = l.Shop
		local cp = S.CratePanel
		setText(cp.PricePlate.Value, commas(price))
		-- (polish) the pity lines need a loaded, unrestricted, error-free answer with real numbers: anything else shows the loading or neutral line
		if not info.loading and not info.restricted and not info.err and type(info.epicIn) == "number" and type(info.toolIn) == "number" then
			setText(cp.PityEpic.Label, pityText(isC, "epic", info.epicIn))
			setText(cp.PityTool.Label, pityText(isC, "tool", info.toolIn))
			cp.PityEpic.Track.Fill.Size = UDim2.fromScale(math.clamp(st.crateSinceEpic / math.max(1, st.crateSinceEpic + info.epicIn), 0, 1), 1)
			cp.PityTool.Track.Fill.Size = UDim2.fromScale(math.clamp(st.crateSinceTool / math.max(1, st.crateSinceTool + info.toolIn), 0, 1), 1)
		else
			local neutral = if info.loading then "LOADING..." else "\u{2014}"
			setText(cp.PityEpic.Label, neutral)
			setText(cp.PityTool.Label, neutral)
			cp.PityEpic.Track.Fill.Size = UDim2.fromScale(0, 1)
			cp.PityTool.Track.Fill.Size = UDim2.fromScale(0, 1)
		end
		local canOpen = st.eventPhase ~= "closed"
		Folk.paintButton(cp.Open, if canOpen then Folk.COLOR.btnLime else Folk.COLOR.btnGrey)
		local packsBusy = packLocked or packPending
		-- the cane packs (not for sale after the packs end, and never for a restricted account)
		local pa = S.PacksArea
		local has = #packs > 0
		local off = S.PacksOff
		off.Visible = not has
		for _, ch in ipairs(pa:GetChildren()) do
			ch.Visible = has
		end
		vis(S:FindFirstChild("Info"), has)
		vis(S:FindFirstChild("Foot"), has)
		if not has then
			if st.eventPhase == "live" then
				-- no pack can be sold right now (the data layer offers none): never show a Robux button that buys nothing
				setText(off.Head, "CANE PACKS ARE NOT OPEN")
				setText(off.Text, "Cane packs are not on sale right now. You can still open crates with the canes you have until " .. dates.cratesEndLabel .. ".")
			else
				setText(off.Head, "CANE PACKS HAVE ENDED")
				setText(off.Text, "Cane packs ended on " .. dates.packsEndLabel .. ". You can still open crates with the canes you have until " .. dates.cratesEndLabel .. ".")
			end
		end
		local holderP = if isC then pa.PackScroll else pa
		for n, p in ipairs(packs) do
			local c = holderP:FindFirstChild("Pack" .. n)
			if c then
				c:SetAttribute("Key", p.key)
				c.Buy:SetAttribute("Offer", p.key)
				c.Odds:SetAttribute("Offer", p.key)
				vis(c.Bonus, p.bonusPct > 0)
				setText(find(c, "Bonus.Text"), D.Format.bonusLabel(p.bonusPct))
				setText(c.Canes, commas(p.canes))
				setText(c.Crates, "= " .. p.cratesText .. (if p.cratesText == "1" then " CRATE" else " CRATES"))
				setText(c.Buy.Price, tostring(p.robux))
				Folk.paintButton(c.Buy, if packsBusy then Folk.COLOR.btnGrey else Folk.COLOR.btnLime)
			end
		end
		if has then
			local info1 = S:FindFirstChild("Info")
			local txt = "Open crates with canes. Earn canes in Workshop matches or buy a pack. Packs end " .. dates.packsEndLabel .. "; crates open until " .. dates.cratesEndLabel .. ". After that, canes you earned become gems (1 gem per 100). Canes you bought never expire."
			if isC then
				-- phone: plain text is 26 design px (14 screen px at the smallest fit), so the same facts in fewer words
				txt = "Packs end " .. dates.packsEndLabel .. ". Crates open until " .. dates.cratesEndLabel .. ", then canes you earned become gems (1 per 100). Bought canes never expire."
			end
			if info1 then
				if info1:IsA("TextLabel") then
					info1.Text = txt
				else
					setText(info1.Text, txt)
				end
			end
			setText(find(S, "Foot.Text"), "CANES: " .. packs[1].robux .. " R$ = " .. commas(packs[1].canes) .. ". Bigger packs add a bonus.")
		end
	end
	paintBalanceValues(st)
end

local function clearCol(c)
	for _, ch in ipairs(c:GetChildren()) do
		if not ch:IsA("UIListLayout") then
			ch:Destroy()
		end
	end
end
local function paintOdds(st)
	local rows, info = D.Odds(CRATE)
	if info.loading or info.restricted or info.err or info.epicIn == nil or info.toolIn == nil or not info.pools then
		return
	end
	local sigParts = { info.state }
	for _, r in ipairs(rows) do
		sigParts[#sigParts + 1] = tostring(r.key) .. "=" .. tostring(r.text)
		end
	for _, p in ipairs(info.pools) do
		sigParts[#sigParts + 1] = tostring(p.id) .. "=" .. tostring(p.text)
	end
	local sig = table.concat(sigParts, "|")
	local tpl = gui.Templates
	local sureA, sureB = info.epicIn <= 1, info.toolIn <= 1
	local heading = if info.state == "A" then "ODDS FOR EVERY ITEM" else "THESE ARE YOUR ODDS FOR THE NEXT OPEN. Afterwards they go back to normal."
	for _, l in ipairs(active()) do
		local isC = l == K
		local O = l.Odds
		-- (polish) phone: the counter is coloured like the mockup (purple for epic, gold for the tool); the text itself is the data layer's
		setText(find(O, "PityA.Title"), if isC then numColor(info.epicTitle, "C07CFF") else info.epicTitle)
		setText(find(O, "PityB.Title"), if isC then numColor(info.toolTitle, "FFD84A") else info.toolTitle)
		for n, sure in pairs({ PityA = sureA, PityB = sureB }) do
			local st2 = O[n]:FindFirstChildOfClass("UIStroke")
			if st2 then
				st2.Color = if sure then GOLD else Color3.new(0, 0, 0)
			end
		end
		local cols
		if isC then
			setText(find(O, "Sure.Text"), if info.state == "A" then ("SURE DROP: " .. info.epicText .. " " .. info.toolText) else ("NEXT-OPEN ODDS (then back to normal): " .. (if sureA then info.epicText else info.toolText)))
			setText(O.Foot, info.disclaimer .. " Cane + number = canes back for the same item. " .. (info.sourceLine or "") .. " Scroll for every item.")
			cols = { ColA = O.Scroll.ColA, ColB = O.Scroll.ColB }
		else
			setText(find(O, "PityA.Text"), info.epicText)
			setText(find(O, "PityB.Text"), info.toolText)
			setText(O.Heading, heading)
			-- the rules in words, all from the data layer's lines: one item, gems, the refund, the easy version, where the odds come from
			local how = { info.oneItemLine or "" }
			if info.gemsLine and info.gemsLine ~= "" then
				how[1] = how[1] .. " " .. info.gemsLine
			end
			how[#how + 1] = info.refundLine or ""
			if info.easyLine and info.easyLine ~= "" then
				how[#how + 1] = info.easyLine
			end
			how[#how + 1] = info.sourceLine or ""
			setText(find(O, "How.Text"), table.concat(how, "\n"))
			setText(O.Foot, info.disclaimer)
			cols = { ColA = O.ColA, ColB = O.ColB, ColC = O.ColC }
		end
		if oddsSig[l] == sig then
			continue
		end
		oddsSig[l] = sig
		for _, c in pairs(cols) do
			clearCol(c)
		end
		local sizeOf = { ColA = 0, ColB = 0, ColC = 0 }
		local order = { ColA = 0, ColB = 0, ColC = 0 }
		for _, pool in ipairs(info.pools) do
			local members = {}
			for _, r in ipairs(rows) do
				if r.pool == pool.id then
					members[#members + 1] = r
				end
			end
			local name
			if isC then
				name = if sizeOf.ColA <= sizeOf.ColB then "ColA" else "ColB"
			else
				name = WIDE_COL[pool.id] or "ColA"
			end
			sizeOf[name] += 1 + #members
			local col = cols[name]
			local function add(o)
				order[name] += 1
				o.LayoutOrder = order[name]
				o.Parent = col
			end
			add(X.oddsPool(tpl, pool, isC))
			for _, r in ipairs(members) do
				add(X.oddsRow(tpl, r, isC))
			end
			local gap = Instance.new("Frame")
			gap.Name = "Gap"
			gap.BackgroundTransparency = 1
			gap.Size = UDim2.fromOffset(4, 8)
			add(gap)
		end
	end
end

local currentTab = "tool"
-- the grid cards are cloned after FolkStudUI.live ran: they get the same hover / press feel and the buy call here
local function wire(b)
	local ps = b:FindFirstChild("Pop")
	local function to(s, t)
		if ps and ps:IsA("UIScale") then
			TweenService:Create(ps, TweenInfo.new(t, Enum.EasingStyle.Quad), { Scale = s }):Play()
		end
	end
	b.MouseEnter:Connect(function()
		to(1.04, 0.1)
		Feedback.play("Hover")
	end)
	b.MouseLeave:Connect(function()
		to(1, 0.1)
	end)
	b.Activated:Connect(function()
		Feedback.play("Click")
		-- (review 2026-12-18) a grey card says the same thing as the featured card: doBuyFixed refuses an owned item (OWNED) and an
		-- unaffordable one (YOU NEED n MORE CANES) before any confirm
		task.spawn(function()
			M.buyFixed(b:GetAttribute("Offer"))
		end)
	end)
end
local function paintFixed(st)
	local items = D.FixedShop()
	local total = st.balance.total
	-- (round 5) the grid is rebuilt only when what it shows changed: the items (key, price, owned, featured, tab), the balance (the NEED n MORE text) or the tab
	local parts = { currentTab, tostring(total) }
	for _, it in ipairs(items) do
		parts[#parts + 1] = table.concat({ tostring(it.key), tostring(it.price), tostring(it.owned == true), tostring(it.featured == true), tostring(it.tab) }, ":")
	end
	local sig = table.concat(parts, "|")
	local rebuilt = false
	local dates = D.Config.Dates
	for _, l in ipairs(active()) do
		local isC = l == K
		local F = l.Fixed
		setText(if F.Notice:IsA("TextLabel") then F.Notice else F.Notice:FindFirstChild("Text"),
			if isC then "No crates in your region. Spend the canes you earn here until " .. dates.cratesEndLabel .. "."
			else "Crates are not available in your region. Collect items with the canes you earn in Workshop matches (open until " .. dates.cratesEndLabel .. ").")
		for _, t in ipairs({ "TabTool", "TabWeapon", "TabClass" }) do
			local b = F:FindFirstChild(t)
			if b then
				local on = b:GetAttribute("Offer") == currentTab
				Folk.tabPaint(b, on)
				-- (review 2026-12-18) the dark drop copy under the dark label of the gold tab looked muddy: only the plum tabs keep it
				vis(b:FindFirstChild("LabelDrop"), not on)
			end
		end
		local function paintBuy(buy, it)
			if it.owned then
				X.paintBuy(buy, "grey", "OWNED")
			elseif total < it.price then
				X.paintBuy(buy, "grey", "NEED " .. commas(it.price - total) .. " MORE")
			else
				X.paintBuy(buy, "buy", "BUY")
			end
			buy:SetAttribute("Offer", it.key)
		end
		if fixedSig[l] ~= sig then
			fixedSig[l] = sig
			rebuilt = true
			local feat
			for _, it in ipairs(items) do
				if it.featured then
					feat = it
					break
				end
			end
			local fc = F.Featured
			fc.Visible = feat ~= nil
			if feat then
				X.paintItem(fc, feat, icons)
				fc.Caption.Text = string.upper(feat.name)
				paintBuy(fc.Buy, feat)
				setText(fc:FindFirstChild("Desc"), "Only in the Christmas shop.")
			end
			for _, ch in ipairs(F.Grid:GetChildren()) do
				if ch:IsA("GuiObject") then
					ch:Destroy()
				end
			end
			local n = 0
			for _, it in ipairs(items) do
				if it.tab == currentTab and not it.featured then
					n += 1
					local c = X.fixedCard(gui.Templates, it, isC, icons)
					c.LayoutOrder = it.price
					paintBuy(c.Buy, it)
					c.Parent = F.Grid
					wire(c.Buy)
				end
			end
			F.Grid.CanvasPosition = Vector2.zero
		end
	end
	paintBalanceValues(st)
	-- the cards were rebuilt: a gamepad needs a focus again (only when it lost it)
	local sel = GuiService.SelectedObject
	if rebuilt and Device and Device.input() == "gamepad" and not (sel and sel:IsDescendantOf(gui) and sel.Visible) then
		selectFirst()
	end
end

local function paintConfirm(st)
	local price = confirmPrice or st.prices.crate
	for _, c in ipairs({ OV.Confirm }) do
		setText(c.CostRow.Value, commas(price))
		setText(c.LeftRow.Value, commas(math.max(0, st.balance.total - price)))
	end
end

local function paint()
	local st = D.State()
	if view == "Reveal" then
		paintBalanceValues(st)
		return
	end
	local home = homeView(st)
	if view == "Odds" and home ~= "Shop" then
		-- the account became restricted / unknown / closed while the odds were open: never keep showing them
		viewBefore = home
		setView(home)
	end
	if view == "Shop" or view == "Fixed" or view == "Notice" then
		if view ~= home then
			setView(home)
		end
		if home == "Notice" then
			paintNotice(st)
		elseif home == "Shop" then
			paintShop(st)
		else
			paintFixed(st)
		end
	elseif view == "Odds" then
		paintOdds(st)
		paintBalanceValues(st)
	end
	if confirmUp then
		paintConfirm(st)
		lockBehind(true) -- cards rebuilt under the dim are locked too
	end
end

------------------------------------------------------------------ the confirm, the open, the reveal
local function askConfirm(o)
	local st = D.State()
	o = o or {}
	confirmPrice = o.price
	local cf = OV.Confirm
	setText(cf.Title, o.title or "OPEN A CRATE?")
	setText(cf.TitleDrop, o.title or "OPEN A CRATE?")
	-- with the ODDS button hidden (a fixed-shop buy) the two buttons that remain are centred
	for _, n in ipairs({ "Open", "Cancel" }) do
		local b = cf[n]
		local bx = b:GetAttribute("BaseX")
		if not bx then
			bx = b.Position.X.Offset
			b:SetAttribute("BaseX", bx)
		end
		local shift = if o.noOdds then (if n == "Open" then 97 else -97) else 0
		b.Position = UDim2.new(b.Position.X.Scale, bx + shift, b.Position.Y.Scale, b.Position.Y.Offset)
	end
	setText(cf.Ask, o.ask or "Open 1 Christmas Crate?")
	setText(cf.AskDrop, o.ask or "Open 1 Christmas Crate?")
	setText(cf.Text, o.text or "You get 1 random item. Check the odds first.")
	vis(cf.Odds, not o.noOdds)
	-- (polish) a fixed-shop buy (restricted account) shows the shop bag, never the crate gift box
	local giftR = cf:FindFirstChild("GiftR")
	vis(cf:FindFirstChild("Gift"), not (o.noOdds and giftR))
	vis(giftR, o.noOdds == true)
	setText(cf.Open.Label, o.yes or "OPEN")
	setText(cf.Open:FindFirstChild("LabelDrop"), o.yes or "OPEN")
	paintConfirm(st)
	confirmEvent = Instance.new("BindableEvent")
	confirmUp = true
	lockBehind(true)
	OV.Dim.Visible = true
	OV.Confirm.Visible = true
	clearTopbar() -- (emulator pass) below the phone top bar
	Feedback.play("Open")
	if Device and Device.input() == "gamepad" then
		GuiService.SelectedObject = OV.Confirm.Open
	end
	local yes = confirmEvent.Event:Wait()
	confirmUp = false
	lockBehind(false)
	confirmPrice = nil
	confirmEvent:Destroy()
	confirmEvent = nil
	OV.Dim.Visible = false
	OV.Confirm.Visible = false
	selectFirst()
	return yes
end

local function pop(o)
	if reduced() or not o then
		return
	end
	local s = o:FindFirstChild("RevealScale") or Instance.new("UIScale")
	s.Name = "RevealScale"
	s.Scale = 0.55
	s.Parent = o
	TweenService:Create(s, TweenInfo.new(0.42, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
end
local function paintReveal(res)
	local rw = res.reward
	local r = X.RARITY[rw.rarity] or X.RARITY.common
	for _, l in ipairs({ W, K }) do
		local R = l.Reveal
		R.Glow.BackgroundColor3 = r.main
		R.Rays.ImageColor3 = r.top
		local card = R.Card
		card.Art.UIGradient.Color = ColorSequence.new(r.top, r.main)
		card.Art.Icon.Image = icons[X.POOL_ICON[rw.pool] or "handTool"] or ""
		setText(card.Caption, string.upper(rw.name))
		card.Rarity.UIGradient.Color = ColorSequence.new(r.top, r.main)
		setText(card.Rarity.Label, r.label)
		-- (polish) a currency payout is never "NEW!": the sticker is for items only
		vis(card.NewTag, not rw.dup and rw.gems == nil and rw.pool ~= "gems")
		vis(card.NewLine, not rw.dup)
		setText(card.NewLine, if rw.gems then ("+" .. rw.gems .. " GEMS added") else "Added to your collection")
		vis(card.Dup, rw.dup == true)
		if rw.dup then
			setText(card.Dup.Refund, "+" .. commas(rw.refund or 0) .. " CANES")
		end
		setText(R.Again.Price, commas(D.State().prices.crate))
		pop(card)
		pop(R.Glow)
	end
	Feedback.play(if rw.rarity == "epic" or rw.rarity == "legendary" then "Milestone" elseif rw.gems then "Gem" elseif rw.dup then "Good" else "Success")
end

-- one open: confirm, a fresh token, the server's answer, the reveal
local function doOpen()
	-- (round 4) no new open while one is still out (closeWindow does not clear inFlight) or a result waits to be shown
	if inFlight or pendingRes then
		if session then
			say(errText("BUSY"))
		end
		return
	end
	if busy or not session or confirmUp then
		return
	end
	local st = D.State()
	if not st.loaded or not st.policyKnown then
		say(errText("LOADING"))
		return
	end
	if not st.paidAllowed then
		say(errText("RESTRICTED"))
		return
	end
	if st.eventPhase == "closed" then
		say(errText("CLOSED"))
		return
	end
	if st.balance.total < st.prices.crate then
		say("YOU NEED " .. commas(st.prices.crate - st.balance.total) .. " MORE CANES.")
		return
	end
	busy = true
	local yes = askConfirm()
	if not yes or not session then
		busy = false
		return
	end
	inFlight = true
	local ok, res = pcall(function()
		-- the token is made only now, after YES (the real provider asks the server, which yields); one token, one open
		return D.Open(CRATE, D.NewConfirmToken(CRATE))
	end)
	inFlight = false
	busy = false
	if not session then
		-- the window closed while the server was answering: the server already charged and granted, so the result is kept
		-- and shown as the Reveal the next time the window opens (never dropped silently)
		if ok and type(res) == "table" and res.ok and res.reward then
			pendingRes = res
		end
		return
	end
	if not ok or type(res) ~= "table" then
		say(ERROR_DEFAULT)
		return
	end
	if res.ok and res.reward then
		revealRes = res
		paintReveal(res)
		setView("Reveal")
		paintBalanceValues(D.State())
	else
		say(errText(res.err))
		paint()
	end
end

local function doBuyFixed(key)
	if inFlight or pendingRes then
		if session then
			say(errText("BUSY"))
		end
		return
	end
	if busy or not session or confirmUp or type(key) ~= "string" then
		return
	end
	local st = D.State()
	if not st.loaded or not st.policyKnown then
		say(errText("LOADING"))
		return
	end
	if st.paidAllowed then
		-- the fixed-price shop is only for accounts without crates: refuse here too (the server refuses as well)
		say(errText("NOT_RESTRICTED"))
		return
	end
	local item
	for _, it in ipairs(D.FixedShop()) do
		if it.key == key then
			item = it
			break
		end
	end
	if not item then
		say(errText("BADITEM"))
		return
	end
	if item.owned then
		say(errText("OWNED"))
		return
	end
	if st.balance.total < item.price then
		say("YOU NEED " .. commas(item.price - st.balance.total) .. " MORE CANES.")
		return
	end
	busy = true
	-- a fixed buy can cost up to 97,500 canes: it asks first, like every open
	local yes = askConfirm({ title = "BUY THIS ITEM?", ask = item.name, price = item.price, text = "This item costs canes you earned. Check the price before you buy.", noOdds = true, yes = "BUY" })
	if not yes or not session then
		busy = false
		return
	end
	inFlight = true
	local ok, res = pcall(function()
		return D.BuyFixed(key, D.NewConfirmToken(nil, key))
	end)
	inFlight = false
	busy = false
	if not session then
		-- (round 5) the window closed while the server was answering: a charged success is kept and toasted at the next open (never dropped silently)
		if ok and type(res) == "table" and res.ok then
			pendingNote = "ADDED TO YOUR COLLECTION!"
		end
		return
	end
	if ok and type(res) == "table" and res.ok then
		Feedback.play("Purchase")
		say("ADDED TO YOUR COLLECTION!", true)
	else
		say(errText(ok and type(res) == "table" and res.err or nil))
	end
	paint()
end

M.buyFixed = doBuyFixed
local function showOdds()
	if view == "Odds" then
		return
	end
	viewBefore = view
	setView("Odds")
	paint()
end
local function oddsBack()
	setView(viewBefore)
	paint()
end

------------------------------------------------------------------ open and close
local function closeWindow()
	if not session then
		return
	end
	local s = session
	session = nil
	for _, c in ipairs(s.conns) do
		c:Disconnect()
	end
	if confirmEvent then
		confirmEvent:Fire(false)
	end
	busy = false
	Folk.show(gui, false)
end

local function onClose()
	if confirmUp then
		confirmEvent:Fire(false)
	elseif view == "Odds" then
		oddsBack()
	elseif view == "Reveal" then
		revealRes = nil
		setView("Shop")
		paint()
	else
		closeWindow()
	end
end

local function openWindow()
	if session or not inLobby() or player:GetAttribute("InGame") == true then
		return
	end
	local conns = {}
	session = { conns = conns }
	busy, revealRes, toast.Visible = false, nil, false
	applyLayout()
	setView(homeView(D.State()))
	paint()
	if pendingRes then
		revealRes, pendingRes = pendingRes, nil
		paintReveal(revealRes)
		setView("Reveal")
	end
	Folk.show(gui, true)
	-- (emulator pass) keep the titles and the confirm clear of Roblox's top-bar buttons, once the window has its final size
	clearTopbar()
	task.delay(0.05, clearTopbar)
	task.delay(0.5, clearTopbar)
	if pendingNote then
		local note = pendingNote
		pendingNote = nil
		say(note, true)
	end
	task.delay(0.15, selectFirst) -- (gamepad) Folk.show picks the top-most button at 0.08 s; the shop's OPEN takes the focus after it
	local function watch(signal, fn)
		conns[#conns + 1] = signal:Connect(fn)
	end
	watch(player:GetAttributeChangedSignal("InLobby"), function()
		if not inLobby() then
			closeWindow()
		end
	end)
	watch(player:GetAttributeChangedSignal("PadName"), function()
		if player:GetAttribute("PadName") ~= nil then
			closeWindow()
		end
	end)
	watch(player.CharacterRemoving, closeWindow)
	watch(player.OnTeleport, function(state)
		if state ~= Enum.TeleportState.Failed then
			closeWindow()
		end
	end)
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if hum then
		watch(hum.Died, closeWindow)
	end
	watch(D.Changed, function()
		packPending = false -- (round 4) the canes (or any other change) arrived: the pack buttons are live again
		if session then
			paint()
		end
	end)
	if Device then
		watch(Device.Changed, function()
			if session then
				applyLayout()
				paint()
				selectFirst()
				task.delay(0.05, clearTopbar)
			end
		end)
	end
	watch(GuiService:GetPropertyChangedSignal("TopbarInset"), function()
		if session then
			clearTopbar()
		end
	end)
	local mine = session
	task.spawn(function()
		while session == mine do
			task.wait(1)
			if session == nil or not inLobby() or not player.Character or not hum or hum.Health <= 0 then
				closeWindow()
				break
			end
		end
	end)
end

local function packBuy(key)
	-- the Robux purchase of a cane pack is the server's (a developer product prompted and granted by the server)
	-- (round 4) one call at a time: locked until BuyPack returns, then the buttons stay grey while a Robux prompt is outstanding
	-- (pending), until the next Changed or 15 s
	if packLocked or packPending then
		if session then
			say(errText("BUSY"))
		end
		return
	end
	packLocked = true
	packTurn += 1
	local turn = packTurn
	if session then
		paint()
	end
	task.spawn(function()
		local ok, res = pcall(D.BuyPack, key)
		packLocked = false
		if ok and type(res) == "table" and res.ok and res.pending then
			packPending = true
			task.delay(15, function()
				if packTurn == turn and packPending then
					packPending = false
					if session then
						paint()
					end
				end
			end)
		end
		if session then
			paint()
		end
		if not session then
			return
		end
		if ok and type(res) == "table" and res.ok then
			if not res.pending then
				Feedback.play("Purchase")
				say("CANES ADDED!", true)
			end
			-- pending: only the Robux prompt is up; the canes arrive later through Changed (no success text yet)
		else
			say(errText(ok and type(res) == "table" and res.err or nil))
		end
	end)
end

-- (polish) Wide layout on a tablet (fit under 0.7): fitted labels never draw under 14 screen px; at a bigger fit they keep their own minimum
local function wideMins()
	local f = root and root:FindFirstChild("Fit")
	local tight = f ~= nil and f:IsA("UIScale") and f.Scale < 0.7
	local function apply(c)
		for _, d in ipairs(c:GetDescendants()) do
			if d.Name == "Label" and d.Parent and d.Parent.Name == "Own" then
				-- the "IF OWNED" word cannot be 14 px beside the longer pool names (EPIC EXCLUSIVE, WEAPON SKINS) in a 503 px column: on a tablet only the cane and the number stay
				d.Visible = not tight
			elseif d:IsA("UITextSizeConstraint") then
				local base = d:GetAttribute("BaseMin")
				if base == nil then
					base = d.MinTextSize
					d:SetAttribute("BaseMin", base)
				end
				local want = if tight then math.max(base, math.min(d.MaxTextSize, 14)) else base
				if d.MinTextSize ~= want then
					d.MinTextSize = want
				end
			end
		end
	end
	apply(W)
	for _, n in ipairs({ "OddsRow", "OddsHead", "FixedCard" }) do
		local t = gui.Templates:FindFirstChild(n)
		if t then
			apply(t)
		end
	end
end

function M.start(g)
	gui = g
	local stage = g.Root.Stage
	root = g.Root
	W, K, OV = stage.Wide, stage.Compact, stage.Overlay
	local f = ReplicatedStorage:FindFirstChild("UiIcons")
	if f then
		for k, v in pairs(f:GetAttributes()) do
			if type(v) == "string" then
				icons[k] = v
			end
		end
	end
	g.Enabled = false
	-- the notice plate
	toast = Instance.new("Frame")
	toast.Name = "Toast"
	toast.AnchorPoint = Vector2.new(0.5, 1)
	toast.Position = UDim2.new(0.5, 0, 1, -10)
	toast.Size = UDim2.fromOffset(760, 64)
	toast.BackgroundColor3 = Color3.fromHex("160628")
	toast.ZIndex = 40
	toast.Visible = false
	Instance.new("UICorner", toast).CornerRadius = UDim.new(0, 14)
	local stroke = Instance.new("UIStroke")
	stroke.Name = "Stroke"
	stroke.Thickness = 3
	stroke.Parent = toast
	local label = Instance.new("TextLabel")
	label.Name = "Text"
	label.BackgroundTransparency = 1
	label.Size = UDim2.new(1, -24, 1, 0)
	label.Position = UDim2.fromOffset(12, 0)
	label.Font = Enum.Font.FredokaOne
	label.TextSize = 28
	label.TextScaled = true
	label.TextColor3 = WHITE
	label.ZIndex = 41
	local lim = Instance.new("UITextSizeConstraint")
	lim.MaxTextSize, lim.MinTextSize = 28, 14 -- (round 5) screen px: the longest ERRORS text must fit the plate at the smallest phone fit
	lim.Parent = label
	label.Parent = toast
	toast.Parent = OV
	local actions = {
		close = onClose,
		open = function()
			task.spawn(doOpen)
		end,
		odds = function()
			if confirmUp then
				confirmEvent:Fire(false)
			end
			showOdds()
		end,
		pack = function(key)
			packBuy(key)
		end,
		packnext = function()
			local sc = K.Shop.PacksArea.PackScroll
			local max = math.max(0, sc.AbsoluteCanvasSize.X - sc.AbsoluteSize.X)
			local x = sc.CanvasPosition.X + sc.AbsoluteSize.X * 0.7
			if x > max - 4 then
				x = if sc.CanvasPosition.X >= max - 4 then 0 else max
			end
			TweenService:Create(sc, TweenInfo.new(0.25, Enum.EasingStyle.Quad), { CanvasPosition = Vector2.new(x, 0) }):Play()
		end,
		confirm = function(offer)
			if confirmEvent then
				confirmEvent:Fire(offer == "yes")
			end
		end,
		collect = function()
			revealRes = nil
			setView("Shop")
			paint()
		end,
		again = function()
			task.spawn(doOpen)
		end,
		tab = function(which)
			if type(which) == "string" then
				currentTab = which
				paint()
			end
		end,
		buyfixed = function(key)
			task.spawn(doBuyFixed, key)
		end,
	}
	M.actions = actions -- UI tests call the same functions the buttons call
	Folk.live(g, actions)
	OV.Dim.Activated:Connect(function()
		if confirmEvent then
			confirmEvent:Fire(false)
		end
	end)
	g:GetPropertyChangedSignal("Enabled"):Connect(function()
		if not g.Enabled and session then
			closeWindow()
		end
	end)
	-- (round 4) the phone odds list's gold scroll bar: the thumb is as long as the visible part of the list and sits where it is scrolled to
	local oddsScroll = K.Odds:FindFirstChild("Scroll")
	local track = K.Odds:FindFirstChild("ScrollTrack")
	local thumb = track and track:FindFirstChild("ScrollThumb")
	if oddsScroll and track and thumb then
		local function updateThumb()
			local cs, ws = oddsScroll.AbsoluteCanvasSize.Y, oddsScroll.AbsoluteWindowSize.Y
			if cs <= ws + 1 then
				track.Visible = false
				return
			end
			track.Visible = true
			local frac = math.clamp(ws / cs, 0.18, 1)
			local pos = math.clamp(oddsScroll.CanvasPosition.Y / math.max(1, cs - ws), 0, 1)
			thumb.Size = UDim2.new(1, -6, frac, 0)
			thumb.Position = UDim2.new(0, 3, (1 - frac) * pos, 0)
		end
		for _, prop in ipairs({ "CanvasPosition", "AbsoluteCanvasSize", "AbsoluteWindowSize" }) do
			oddsScroll:GetPropertyChangedSignal(prop):Connect(updateThumb)
		end
		updateThumb()
	end
	local fitScale = root:FindFirstChild("Fit")
	if fitScale then
		fitScale:GetPropertyChangedSignal("Scale"):Connect(wideMins)
	end
	wideMins()
	applyLayout()
	M.gui = g
end

function M.open()
	openWindow()
end
function M.close()
	closeWindow()
end
function M.isOpen()
	return session ~= nil
end

return M
