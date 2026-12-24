--!strict
-- TalentsWindow (Agent B, 2026-11-18, record B-2026-11-18-gem-skill-tree; 2026-11-19, record
-- B-2026-11-19-black-market-skill-tree): binds WH_LobbyTalents, the Black Market's SKILL TREE tab (built in Edit by
-- FolkStudUI.talents), for LobbyHud. It only shows and asks: the server (TalentService) checks and does everything. Reads
-- the player attributes Tal_<Id> (levels), TalEquipped, TalState and Gems; sends Remotes.Talents ("Buy" | "Equip", id) and
-- shows the answer ("Result", ok, text, id).
-- Every state reads from an icon and a word, not only a colour: LOCKED (lock), AVAILABLE (plus), LV n/3 (bars and pips),
-- MAX / OWNED (tick), EQUIPPED (star, with a steady gold glow around the card).
-- The detail panel (2026-11-19, user: "rendi i perk piu comprensibili"): the perk's plain sentence (TalentConfig Desc), its
-- values per level in boxes (Rows: LV 1 / 2 / 3; the player's level reads NOW, the next one NEXT) or, for a final, its three
-- key numbers (Facts); then a note, what it needs and the button. Texts are English since 2026-11-19.
-- VIP (2026-11-21, record B-2026-11-21-robux-shop-prices-perks): a VIP sees a gold button over the note, "VIP: MAX THIS
-- BRANCH FREE" (or "MOVE YOUR FREE BRANCH HERE") on a node of another branch; it sends ("VipBranch", branch id). The
-- free branch's nodes read MAX / OWNED from the server's levels; its Need line says VIP FREE BRANCH.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local GuiService = game:GetService("GuiService")

local TalentConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("TalentConfig"))
-- shared cues (Agent A, 2026-11-22, feedback cues): a purchase or a refusal sounds and moves, not only its text
local Feedback = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Feedback")) :: any
local ShopPrice = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ShopPrice")) -- the VIP pass (B, 2026-11-21)
local N = TalentConfig.Nodes

local TalentsWindow = {}

local hex = Color3.fromHex
local PAL: { [string]: { Color3 } } = {
	ColpoGrosso = { hex("FFE600"), hex("FF8A00"), hex("B85A00") },
	Contrabbando = { hex("8CFF00"), hex("12E600"), hex("00A81A") },
	SangueFreddo = { hex("FF1F2A"), hex("D8000F"), hex("9E0008") },
	Centre = { hex("CC00FF"), hex("8A00F0"), hex("5E00B0") },
	Locked = { hex("6A6A78"), hex("3C3C48"), hex("1E1E26") },
	Buy = { hex("A8FF00"), hex("2BE000"), hex("129E00") },
	Equip = { hex("FFE600"), hex("FF8A00"), hex("B85A00") },
	Off = { hex("8A8A96"), hex("5A5A66"), hex("2E2E36") },
}
local TIER = { [0] = "START", [1] = "TIER 1", [2] = "TIER 2", [3] = "FINAL" }
local GOLD, WHITE, GREY, GREEN, RED = hex("FFE600"), Color3.new(1, 1, 1), hex("B9B2D6"), hex("8CFF00"), hex("FF6A6A")
local BLACK, OWNED_BOX, FACT_BOX = Color3.new(0, 0, 0), hex("FF9A00"), hex("0A9CF0")
local LINK_OFF = hex("5A5A66")
local FINAL_NOTE = "Only one final skill works at a time. Change it here in the lobby."

local BRANCH: { [string]: any } = {}
for _, br in TalentConfig.Branches do
	BRANCH[br.Id] = br
end

local function formatNumber(n: number): string
	local s = tostring(math.floor(n + 0.5))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

local function child(o: Instance?, name: string): any
	return if o then o:FindFirstChild(name) else nil
end

-- the levels as the server published them
local function levelsOf(player: Player): { [string]: number }
	local t = {}
	for _, id in TalentConfig.Order do
		local v = player:GetAttribute("Tal_" .. id)
		t[id] = if typeof(v) == "number" then v else (if N[id].Free then 1 else 0)
	end
	return t
end

-- free | locked | available | level | max | owned (a final not equipped) | equipped
local function stateOf(id: string, lv: { [string]: number }, equipped: string): string
	local node = N[id]
	if node.Free then
		return "free"
	end
	local level = lv[id] or 0
	if node.Final and level >= 1 then
		return if equipped == id then "equipped" else "owned"
	end
	if level >= node.Max then
		return "max"
	end
	if level >= 1 then
		return "level"
	end
	if TalentConfig.Blocked(id, lv) then
		return "locked"
	end
	return "available"
end

local CHIP = {
	free = { "IconCheck", "FREE" },
	locked = { "IconLock", "LOCKED" },
	available = { "IconPlus", "READY" }, -- (2026-11-22) "AVAILABLE" was cut on phones
	level = { "IconLevel", "LV %d/%d" },
	max = { "IconCheck", "MAX" },
	owned = { "IconCheck", "OWNED" },
	equipped = { "IconStar", "EQUIPPED" },
}
local function setChip(chip: any, state: string, level: number, max: number, long: boolean)
	if not chip then
		return
	end
	local c = CHIP[state]
	for _, name in { "IconLock", "IconPlus", "IconLevel", "IconCheck", "IconStar" } do
		local o = chip:FindFirstChild(name)
		if o then
			o.Visible = name == c[1]
		end
	end
	local label = chip:FindFirstChild("Label")
	if label then
		local text = if state == "level" then string.format(c[2], level, max) else c[2]
		if long and state == "level" then
			text = string.format("LEVEL %d/%d", level, max)
		end
		label.Text = text
	end
end

local function paint(b: any, pal: { Color3 })
	if not b then
		return
	end
	b.BackgroundColor3 = pal[3]
	local face = b:FindFirstChild("Face")
	local g = face and face:FindFirstChildOfClass("UIGradient")
	if g then
		g.Color = ColorSequence.new(pal[1], pal[2])
	end
end

local function setIcon(holder: any, image: string?)
	if not holder or not image then
		return
	end
	for _, im in holder:GetChildren() do
		if im:IsA("ImageLabel") then
			im.Image = image
		end
	end
end

-- the value boxes: a levelled perk's values (LV 1 / 2 / 3; NOW = the player's level, NEXT = the one to buy), or a final's
-- three key numbers. Returns whether a second row shows (the note then gives way).
local function paintRows(detail: any, node: any, level: number, st: string): boolean
	local rows, facts = node.Rows, node.Facts
	local second = false
	for r = 1, 2 do
		local row = detail:FindFirstChild("Row" .. r)
		if row then
			local data = if rows then rows[r] else nil
			local isFacts = r == 1 and data == nil and facts ~= nil
			row.Visible = data ~= nil or isFacts
			if r == 2 then
				second = row.Visible
			end
			if row.Visible then
				local label = row:FindFirstChild("Label")
				if label then
					label.Text = if isFacts then "At a glance" else data.Label
				end
				for i = 1, 3 do
					local box = row:FindFirstChild("Box" .. i)
					local arrow = row:FindFirstChild("Arrow" .. i)
					if arrow then
						arrow.Visible = not isFacts
					end
					if box then
						local value, tag, outline = box:FindFirstChild("Value"), box:FindFirstChild("Tag"), box:FindFirstChild("Outline")
						if isFacts then
							local f = facts[i]
							box.Visible = f ~= nil
							if f then
								box.BackgroundColor3, box.BackgroundTransparency = FACT_BOX, 0
								if outline then
									outline.Color, outline.Thickness = BLACK, 2
								end
								if value then
									value.Text, value.TextColor3 = f.Value, WHITE
								end
								if tag then
									tag.Text, tag.TextColor3 = f.Label, WHITE
								end
							end
						else
							local v = data.Values[i]
							box.Visible = v ~= nil
							if v then
								local have = i <= level
								local nextUp = i == level + 1 and (st == "available" or st == "level")
								box.BackgroundColor3 = if have then OWNED_BOX else BLACK
								box.BackgroundTransparency = if have then 0 else 0.45
								if outline then
									outline.Color = if nextUp then GREEN else BLACK
									outline.Thickness = if nextUp then 3 else 2
								end
								if value then
									value.Text = v
									value.TextColor3 = if have or nextUp then WHITE else GREY
								end
								if tag then
									tag.Text = if have and i == level then "NOW" elseif nextUp then "NEXT" else "LV " .. i
									tag.TextColor3 = if have then WHITE elseif nextUp then GREEN else GREY
								end
							end
						end
					end
				end
			end
		end
	end
	return second
end

-- gui: the WH_LobbyTalents ScreenGui; Folk: the FolkStudUI module; conns: LobbyHud's connections (cut on Close);
-- extra: more button actions for this screen (LobbyHud's "tab")
function TalentsWindow.bind(gui: ScreenGui, Folk: any, conns: { RBXScriptConnection }, isClosed: () -> boolean, extra: { [string]: any }?)
	local player = Players.LocalPlayer
	local stage = (gui :: any).Root.Stage
	local detail = stage:FindFirstChild("Detail")
	local remote = ReplicatedStorage:WaitForChild("Remotes", math.huge):WaitForChild("Talents", 15) :: RemoteEvent?
	local icons: { [string]: string } = {}
	local ui = ReplicatedStorage:FindFirstChild("UiIcons")
	if ui then
		for k, v in ui:GetAttributes() do
			if typeof(v) == "string" then
				icons[k] = v
			end
		end
	end
	local STAR = "rbxassetid://140461427372196"
	local function iconOf(name: string): string?
		return if name == "star" then STAR else icons[name]
	end

	local selected = "Banda"
	local message: { Text: string, Ok: boolean, Id: string? } = { Text = "", Ok = true, Id = nil }
	-- the VIP button (B, 2026-11-21): a copy of the detail's Action button over the note, made before Folk.live binds it
	local vipButton: any = nil
	do
		local act = detail and detail:FindFirstChild("Action")
		if act and not detail:FindFirstChild("VipAct") then
			local b = act:Clone()
			b.Name = "VipAct"
			b:SetAttribute("Action", "vip")
			b.Size = UDim2.fromOffset(act.Size.X.Offset, 40)
			b.Position = UDim2.new(act.Position.X.Scale, act.Position.X.Offset, 0, 270)
			for _, n in { "Gem", "Price" } do
				local o = b:FindFirstChild(n)
				if o then
					o:Destroy()
				end
			end
			local l = b:FindFirstChild("Label")
			if l then
				l.Position = UDim2.fromOffset(144, 17)
				l.Size = UDim2.fromOffset(270, 22)
			end
			b.Visible = false
			b.Parent = detail
			vipButton = b
		elseif detail then
			vipButton = detail:FindFirstChild("VipAct")
		end
	end
	-- (B, 2026-12-01, mobile UI audit K9) on a phone the detail panel gets room between its lines: the description, the value
	-- rows, the note, "Needs" and the button no longer touch, and the button is 60 high (was 56; FolkStudUI's tap pass adds
	-- the rest of the hit area). Values are design px inside Detail (y of the top; the button is centre anchored); the
	-- desktop values come back when the screen is not a small one.
	do
		local Dev = Folk.Device
		if detail and Dev then
			-- (B, 2026-12-01, mobile UI round 2 R2-K2 R2-K3) the layout now follows the window's real scale (FolkStudUI's Fit UIScale):
			-- the description box is as tall as the longest description needs at 10 px or more, the rows, the note, "Needs" and the
			-- button move down by what it grew, and the detail panel starts 18 higher. The node captions and the FINAL tags get room
			-- for 11 px text. Everything the desktop had comes back when the screen is not a small one. The UNLOCK button only
			-- changes its Position here (its Size is 60 on a phone, 56 on a desktop, set only when the screen kind changes), so the
			-- kit's hit pass (sizeLink) restarts from the new size at once.
			local TextService = game:GetService("TextService")
			local fitS = (gui :: any).Root:FindFirstChild("Fit")
			local function scaleNow(): number
				return if fitS and fitS:IsA("UIScale") and fitS.Scale > 0.05 then fitS.Scale else 1
			end
			local function textW(str: string, size: number): number
				local ok, v = pcall(function()
					return TextService:GetTextSize(str, size, Enum.Font.FredokaOne, Vector2.new(100000, 100000)).X
				end)
				return (if ok then v else #str * size * 0.62) + 4
			end
			local function textH(str: string, size: number, w: number): number
				local ok, v = pcall(function()
					return TextService:GetTextSize(str, size, Enum.Font.FredokaOne, Vector2.new(w, 100000)).Y
				end)
				return if ok then v else size * 1.3 * math.ceil(#str * size * 0.55 / w)
			end
			-- what the desktop had, remembered before anything changes it (this runs before the kit's first pass)
			local orig: { [any]: { [string]: any } } = {}
			local function remember(o: any, ...: string)
				if not o then
					return
				end
				local t = orig[o]
				if not t then
					t = {}
					orig[o] = t
				end
				for _, p in { ... } do
					if t[p] == nil then
						t[p] = o[p]
					end
				end
			end
			local function recall(o: any)
				local t = o and orig[o]
				if t then
					for p, v in t do
						o[p] = v
					end
				end
			end
			local nodeParts: { { cap: any, con: any, tag: any, tagText: any } } = {}
			for _, id in TalentConfig.Order do
				local node = stage:FindFirstChild("Node" .. id)
				local cap = node and node:FindFirstChild("Caption")
				local con = cap and cap:FindFirstChildOfClass("UITextSizeConstraint")
				local tag = node and node:FindFirstChild("Tag")
				local tagText = tag and tag:FindFirstChild("Text")
				remember(cap, "Size")
				remember(con, "MaxTextSize")
				remember(tag, "Size", "Position")
				remember(tagText, "Size", "Position", "TextSize")
				table.insert(nodeParts, { cap = cap, con = con, tag = tag, tagText = tagText })
			end
			local descLabel = detail:FindFirstChild("Desc")
			local descCon = descLabel and descLabel:FindFirstChildOfClass("UITextSizeConstraint")
			remember(descCon, "MaxTextSize")
			remember(detail, "Position")
			local function arrangeDetail()
				local compact = Dev.compact()
				local s = scaleNow()
				local function put(name: string, y: number, h: number?)
					local o = detail:FindFirstChild(name)
					if o and o:IsA("GuiObject") then
						o.Position = UDim2.new(o.Position.X.Scale, o.Position.X.Offset, 0, y)
						if h and o.Size.Y.Offset ~= h then
							o.Size = UDim2.new(o.Size.X.Scale, o.Size.X.Offset, 0, h)
						end
					end
				end
				-- the description box: the tallest description at the smallest size that reads (10 px) in the box's width
				local descH = 72
				if compact then
					local need = 0
					for _, id in TalentConfig.Order do
						need = math.max(need, textH(N[id].Desc or "", math.ceil(10 / s), 282))
					end
					descH = math.clamp(math.ceil(need) + 2, 60, 124)
				end
				local row1 = if compact then 106 + descH else 180 -- (compact: Desc top 100, 6 below it)
				put("Desc", if compact then 100 else 106, descH)
				put("Row1", row1)
				put("Row2", row1 + 60)
				put("Note", row1 + (if compact then 64 else 66))
				put("Need", if compact then row1 + 132 else 314)
				put("Action", if compact then row1 + 180 else 358, if compact then 60 else 56) -- (centre anchored)
				put("Message", if compact then row1 + 222 else 398)
				local vip = detail:FindFirstChild("VipAct") -- (B, 2026-12-01, mobile UI round 2 R2-K3) the VIP button covers the note (270 on a desktop)
				if vip then
					put("VipAct", if compact then row1 + 64 + 24 else 270)
				end
				local act = detail:FindFirstChild("Action")
				if act then
					for _, n in { "Label", "Gem", "Price" } do
						local o = act:FindFirstChild(n)
						if o and o:IsA("GuiObject") then
							o.Position = UDim2.new(o.Position.X.Scale, o.Position.X.Offset, 0, if compact then 27 else 25)
						end
					end
				end
				detail.Size = UDim2.new(detail.Size.X.Scale, detail.Size.X.Offset, 0, if compact then row1 + 236 else 412)
				local dp = orig[detail] and orig[detail].Position
				if dp then
					detail.Position = UDim2.new(dp.X.Scale, dp.X.Offset, 0, if compact then dp.Y.Offset - 18 else dp.Y.Offset)
				end
				if descCon then
					descCon.MaxTextSize = if compact then math.max(orig[descCon].MaxTextSize, math.ceil(11.5 / s)) else orig[descCon].MaxTextSize
				end
				-- the node captions (room for 11 px, one line; a wider box only for a long name) and the FINAL tags (room for 11 px)
				local size = math.ceil(11.2 / s)
				for _, p in nodeParts do
					if p.cap then
						if compact then
							local o = orig[p.cap]
							if p.con then
								p.con.MaxTextSize = math.max(orig[p.con].MaxTextSize, size)
							end
							local w = math.clamp(textW(p.cap.Text, size) + 4, o.Size.X.Offset, 184)
							p.cap.Size = UDim2.fromOffset(w, math.ceil(size * 1.3))
						else
							recall(p.cap)
							if p.con then
								recall(p.con)
							end
						end
					end
					if p.tag and p.tagText then
						if compact then
							local o, ot = orig[p.tag], orig[p.tagText]
							local w = math.max(o.Size.X.Offset, math.ceil(textW(p.tagText.Text, size)) + 22)
							local h = math.max(o.Size.Y.Offset, math.ceil(size * 1.3) + 6)
							local right, bottom = o.Position.X.Offset + o.Size.X.Offset, o.Position.Y.Offset + o.Size.Y.Offset
							p.tag.Size = UDim2.fromOffset(w, h)
							p.tag.Position = UDim2.fromOffset(right - w, bottom - h)
							p.tagText.TextSize = size
							p.tagText.Position = UDim2.fromOffset(w / 2, h / 2)
							p.tagText.Size = UDim2.fromOffset(ot.Size.X.Offset, math.ceil(size * 1.3))
						else
							recall(p.tag)
							recall(p.tagText)
						end
					end
				end
			end
			arrangeDetail()
			table.insert(conns, Dev.Changed:Connect(arrangeDetail))
			if fitS and fitS:IsA("UIScale") then
				table.insert(conns, fitS:GetPropertyChangedSignal("Scale"):Connect(arrangeDetail))
			end
		end
	end
	local glows: { [string]: string } = {} -- id -> "pulse" | "select" | "equip"

	local function refresh()
		local lv = levelsOf(player)
		local eqAttr = player:GetAttribute("TalEquipped")
		local equipped = if typeof(eqAttr) == "string" then eqAttr else ""
		local gemsAttr = player:GetAttribute("Gems")
		local gems = if typeof(gemsAttr) == "number" then gemsAttr else 0
		local bal = child(stage, "Balance")
		local g = child(bal, "Gems")
		if g then
			g.Text = formatNumber(gems)
		end
		-- nodes
		table.clear(glows)
		for _, id in TalentConfig.Order do
			local node = N[id]
			local st = stateOf(id, lv, equipped)
			local b = stage:FindFirstChild("Node" .. id)
			local pal = if st == "locked" then PAL.Locked elseif node.Branch then PAL[node.Branch] else PAL.Centre
			paint(b, pal)
			if b then
				setChip(b:FindFirstChild("Chip"), st, lv[id] or 0, node.Max, false)
				-- (Agent A, 2026-11-22, UI quality pass round 3) a node that can be bought shows the "+" badge on its corner
				-- instead of a READY chip
				local badge, chip = b:FindFirstChild("Badge"), b:FindFirstChild("Chip")
				if badge and chip then
					badge.Visible = st == "available"
					chip.Visible = st ~= "available"
				end
				local art = child(b:FindFirstChild("Icon"), "Art")
				if art then
					art.ImageTransparency = if st == "locked" then 0.45 else 0
				end
				for i = 1, 3 do
					local pip = b:FindFirstChild("Pip" .. i)
					if pip then
						local on = i <= (lv[id] or 0)
						pip.BackgroundColor3 = if on then GOLD else Color3.new(0, 0, 0)
						pip.BackgroundTransparency = if on then 0 else 0.35
					end
				end
			end
			local link = stage:FindFirstChild("Link_" .. id)
			if link then
				local br = node.Branch and BRANCH[node.Branch]
				link.BackgroundColor3 = if (lv[id] or 0) >= 1 and br then hex(br.Color) else LINK_OFF
			end
			if id == selected then
				glows[id] = "select"
			elseif st == "equipped" then
				glows[id] = "equip"
			elseif st == "available" then
				glows[id] = "pulse"
			end
		end
		for _, name in { "LinkCentre", "LinkTrunk" } do
			local l = stage:FindFirstChild(name)
			if l then
				l.BackgroundColor3 = GOLD
			end
		end
		for _, id in TalentConfig.Order do
			local glow = stage:FindFirstChild("Glow" .. id)
			if glow then
				glow.BackgroundColor3 = if glows[id] == "select" then WHITE else GOLD
				glow.BackgroundTransparency = if glows[id] == "select" then 0.15 elseif glows[id] == "equip" then 0.1 elseif glows[id] then 0.5 else 1
			end
		end
		-- status line
		local state = player:GetAttribute("TalState")
		local status = child(stage, "Status")
		if status then
			status.Text = if state == "Loading" or state == nil then "Loading your data..."
				elseif state == "Memory" then "Studio: gems and skills only last for this test (API services are off)"
				elseif state == "Error" then "Saving is not available: you can't buy skills on this server"
				else "Pick a skill to see what it does. Only one final skill works at a time."
			status.TextColor3 = if state == "Error" then RED else GOLD
		end
		-- detail
		if not detail then
			return
		end
		local id = selected
		local node = N[id]
		local st = stateOf(id, lv, equipped)
		local level = lv[id] or 0
		local br = node.Branch and BRANCH[node.Branch]
		setIcon(detail:FindFirstChild("Icon"), iconOf((Folk.TALENT_ICON or {})[id] or node.Icon))
		local cap = detail:FindFirstChild("Caption")
		if cap then
			cap.Text = node.Name
		end
		local bl = detail:FindFirstChild("Branch")
		if bl then
			bl.Text = (if br then string.upper(br.Name) .. " - " else "") .. TIER[node.Tier]
			bl.TextColor3 = if br then hex(br.Color) else GOLD
		end
		setChip(detail:FindFirstChild("Chip"), st, level, node.Max, true)
		local desc = detail:FindFirstChild("Desc")
		if desc then
			desc.Text = node.Desc or ""
		end
		local second = paintRows(detail, node, level, st)
		local note = detail:FindFirstChild("Note")
		if note then
			note.Visible = not second
			note.Text = if node.Note then node.Note elseif node.Final then FINAL_NOTE else ""
		end
		-- VIP (B, 2026-11-21)
		local vip = ShopPrice.HasPass(player, "VIP")
		local vipAttr = player:GetAttribute("VipBranch")
		local vipBranch = if vip and typeof(vipAttr) == "string" and vipAttr ~= "" then vipAttr else nil
		local inVip = vipBranch ~= nil and node.Branch == vipBranch
		if vipButton then
			vipButton.Visible = vip and node.Branch ~= nil and not inVip
			local l = vipButton:FindFirstChild("Label")
			if l then
				l.Text = if vipBranch then "VIP: MOVE YOUR FREE BRANCH HERE" else "VIP: MAX THIS BRANCH FREE"
			end
			paint(vipButton, PAL.Equip)
			if vipButton.Visible and note then
				note.Visible = false
			end
		end
		local need = detail:FindFirstChild("Need")
		if need and inVip then
			need.Text = "VIP FREE BRANCH"
			need.TextColor3 = GOLD
		elseif need then
			local req = node.Needs
			if node.Free then
				need.Text = "Always yours"
				need.TextColor3 = GREEN
			elseif req then
				local ok = (lv[req.Id] or 0) >= req.Level
				need.Text = string.format("Needs: %s level %d", N[req.Id].Name, req.Level)
				need.TextColor3 = if ok then GREEN else RED
			else
				need.Text = "Needs: " .. N.Banda.Name
				need.TextColor3 = GREEN
			end
		end
		local act = detail:FindFirstChild("Action")
		if act then
			local cost = TalentConfig.NextCost(id, level)
			local label, pal, showCost = "", PAL.Off, false
			if st == "free" then
				label = "FREE"
			elseif st == "locked" then
				label, showCost = "LOCKED", cost ~= nil
			elseif st == "available" or st == "level" then
				label = if level == 0 then "UNLOCK" else "UPGRADE"
				showCost = cost ~= nil
				pal = if cost and gems >= cost then PAL.Buy else PAL.Off
			elseif st == "max" then
				label = "MAXED"
			elseif st == "owned" then
				label, pal = "EQUIP", PAL.Equip
			elseif st == "equipped" then
				label = "EQUIPPED"
			end
			paint(act, pal)
			local l = act:FindFirstChild("Label")
			if l then
				l.Text = label
				l.Position = UDim2.fromOffset(if showCost then 100 else 144, l.Position.Y.Offset)
			end
			local gem, price = act:FindFirstChild("Gem"), act:FindFirstChild("Price")
			if gem then
				gem.Visible = showCost
			end
			if price then
				price.Visible = showCost
				price.Text = if cost then formatNumber(cost) else ""
			end
		end
		local msg = detail:FindFirstChild("Message")
		if msg then
			msg.Text = if message.Id == nil or message.Id == id then message.Text else ""
			msg.TextColor3 = if message.Ok then GREEN else RED
		end
	end

	local function say(text: string, ok: boolean, id: string?)
		message = { Text = text, Ok = ok, Id = id }
		refresh()
		if not ok then
			Feedback.refuse()
			local act = detail and detail:FindFirstChild("Action")
			if act and act:IsA("GuiObject") then
				Feedback.shake(act, 7)
			end
		end
	end

	local actions: { [string]: any } = {
		node = function(id: any)
			if typeof(id) == "string" and N[id] then
				selected = id
				message = { Text = "", Ok = true, Id = nil }
				refresh()
			end
		end,
		act = function()
			if isClosed() then
				return
			end
			local r = remote
			local id = selected
			local lv = levelsOf(player)
			local eq = player:GetAttribute("TalEquipped")
			local st = stateOf(id, lv, if typeof(eq) == "string" then eq else "")
			if st == "locked" then
				say(TalentConfig.Blocked(id, lv) or "Locked", false, id)
			elseif not r then
				say("Not available right now", false, id)
			elseif st == "available" or st == "level" then
				r:FireServer("Buy", id)
			elseif st == "owned" then
				r:FireServer("Equip", id)
			end
		end,
		-- VIP: this node's branch becomes the free one (B, 2026-11-21)
		vip = function()
			local node = N[selected]
			if not isClosed() and remote and node and node.Branch then
				(remote :: RemoteEvent):FireServer("VipBranch", node.Branch)
			end
		end,
	}
	for k, fn in extra or {} do
		actions[k] = fn
	end
	Folk.live(gui, actions)

	if remote then
		table.insert(conns, (remote :: RemoteEvent).OnClientEvent:Connect(function(kind: unknown, ok: unknown, text: unknown, id: unknown)
			if kind == "Result" and typeof(text) == "string" then
				say(text, ok == true, if typeof(id) == "string" then id else nil)
				if ok == true then
					Feedback.play("Good")
				end
				if ok == true and detail then
					local act = detail:FindFirstChild("Action")
					local pop = act and act:FindFirstChild("Pop")
					if pop then
						pop.Scale = 1.15
						game:GetService("TweenService"):Create(pop, TweenInfo.new(0.25, Enum.EasingStyle.Back), { Scale = 1 }):Play()
					end
				end
			end
		end))
	end
	table.insert(conns, player.AttributeChanged:Connect(function(name: string)
		if name == "Gems" or name == "TalEquipped" or name == "TalState" or name:sub(1, 4) == "Tal_" or name == "VipBranch" or name == "Pass_VIP" then
			refresh()
		end
	end))
	-- the first node to buy is selected at the start
	do
		local lv = levelsOf(player)
		for _, id in TalentConfig.Order do
			if stateOf(id, lv, "") == "available" then
				selected = id
				break
			end
		end
	end
	refresh()

	-- the available nodes breathe (gold glow), only while the window is open
	if not GuiService.ReducedMotionEnabled then
		table.insert(conns, RunService.RenderStepped:Connect(function()
			if not gui.Enabled then
				return
			end
			local t = os.clock()
			for id, kind in glows do
				if kind == "pulse" then
					local glow = stage:FindFirstChild("Glow" .. id)
					if glow then
						glow.BackgroundTransparency = 0.45 + 0.3 * math.sin(t * 4)
					end
				end
			end
		end))
	end
end

return TalentsWindow
