--!strict
-- ResultsPanel (Agent B, 2026-11-18, record B-2026-11-18-lobby-button-results): the end-of-game screen, one look for both
-- endings (user 2026-11-18). Used by EventController (GAME OVER) and EndingCutscene (VICTORY!, a reward row, the CREW block).
--   ResultsPanel.build(parent, { Name, Title, TitleColor, Rows, ZIndex?, Unlock? }) -> handle:
--     Root (the dimmed full-screen frame, hidden), Panel, Pop (UIScale for the pop-in), Rows ({ TextLabel }),
--     Again / AgainText, Lobby / LobbyText, Message (the reason line under the header), Mode, Unlock, Show(), SetCrew(rows).
--   UI pass (Agent A, 2026-11-22, approved mockup round1/08): one kit-style window (header strip: red danger + skull slot for
--   GAME OVER, gold + vault icon for VICTORY; green difficulty pill; dark inset of icon stat rows; CREW inside the same window;
--   lime PLAY AGAIN, blue RETURN TO LOBBY, blue INVITE FRIENDS). The window sits below Roblox's top bar (GuiService.TopbarInset).
--   Rows: handle.Rows[i] are hidden TextLabels the callers keep writing "LABEL   VALUE" into (three spaces); the visible row
--   is rebuilt from it (label left, value right). A row whose value is empty or "-" is hidden. TextColor3 on them is ignored.
--   Icons come from ReplicatedStorage.UiIcons attributes; a missing one (skull, siren, heart, friends, gift) stays hidden.
--   Difficulty (2026-11-20, B): the pill shows the match's map and difficulty, filled by Show(). With { Unlock = true } a gold
--   line says "NEW: HARD UNLOCKED!" when the win opened one (player attribute NewUnlock).
--   Crew (Agent A, 2026-11-22, record A-2026-11-22-ideas-1-3-4-5): handle.SetCrew(rows) shows the CREW column and INVITE FRIENDS
--   (SocialService, only when CanSendGameInviteAsync says yes). Call it before Show().
--   (Agent A, 2026-12-12, record A-2026-12-12-retention-acquisition-prompts; mockup approved) beside INVITE FRIENDS a gold
--   pill "+10% PER FRIEND" (Shared/RetentionConfig FriendBonus), and under it two notes: FRIEND CREW BONUS +X% TOKENS
--   (player attribute FriendBonus, set by ServerScriptService/Systems/Retention while friends share the heist) and, on
--   VICTORY only (o.Again), "HAD FUN? A THUMBS UP ON THE GAME PAGE HELPS" from the player's 2nd won heist (player attribute
--   LikeLine; no reward of any kind).

local TweenService = game:GetService("TweenService")
local Players = game:GetService("Players")
local SocialService = game:GetService("SocialService")
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DifficultyConfig = require(script.Parent:WaitForChild("DifficultyConfig"))

local ResultsPanel = {}

-- (B, 2026-12-19, finish) every results screen up on this client, on every device: the local player attribute ResultsShown
-- (HUD keeps UPGRADES shut under it). ResultsOpen below stays the phone / touch cover flag its readers expect (WeaponController,
-- DeviceControls, MaxToolClient, PiggyPopClient, BossBarClient, RackViewer hide things on it).
local shownRoots: { [Instance]: boolean } = {}
local function markShown(r: Instance, on: boolean)
	shownRoots[r] = if on then true else nil
	local lp = Players.LocalPlayer
	if lp then
		lp:SetAttribute("ResultsShown", if next(shownRoots) ~= nil then true else nil)
	end
end

local FONT = Font.fromEnum(Enum.Font.FredokaOne)
local hex = Color3.fromHex
local WHITE, BLACK = Color3.new(1, 1, 1), Color3.new(0, 0, 0)
ResultsPanel.Colors = {
	Red = hex("FF3040"), -- GAME OVER (also tells the panel to use the danger header)
	Gold = hex("FFE600"), -- VICTORY!
	Tokens = hex("FFD84A"),
	Gems = hex("7FE6FF"),
	Bonus = hex("A6F25A"),
}
local LAVENDER = hex("E3D3FF")
local PAL_LIME = { hex("A6F25A"), hex("58C21F") }
local PAL_BLUE = { hex("6FD0FF"), hex("2193EA") }
local LIP_LIME, LIP_BLUE = hex("2B7410"), hex("0D4C8A")
local HEAD_GOLD = { hex("FFE56B"), hex("FFBF1F"), hex("FF9D12") }
local HEAD_DANGER = { hex("FF8A6A"), hex("F0412F"), hex("C81F1F") }
-- the stat rows' icon (and fallback) and value colour, by position
local ROW_SPEC: { { Icon: string, Alt: string?, Color: Color3 } } = {
	{ Icon = "clock", Color = WHITE },
	{ Icon = "fire", Color = WHITE },
	{ Icon = "siren", Color = WHITE },
	{ Icon = "token", Color = hex("FFD84A") },
	{ Icon = "gem", Color = hex("7FE6FF") },
	{ Icon = "gift", Alt = "gem", Color = hex("A6F25A") },
}

local function fmt(n: any): string
	local s = tostring(math.floor((tonumber(n) or 0) + 0.5))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

local function new(class: string, props: { [string]: any }, parent: Instance?): any
	local o = Instance.new(class)
	for k, v in props do
		(o :: any)[k] = v
	end
	if o:IsA("GuiObject") then
		o.BorderSizePixel = 0
	end
	o.Parent = parent
	return o
end

-- kit text: FredokaOne, black bevel stroke about size*0.1
local function label(parent: Instance, name: string, text: string, size: number, color: Color3, props: { [string]: any }): TextLabel
	local l = new("TextLabel", {
		Name = name, BackgroundTransparency = 1, FontFace = FONT, Text = text, TextSize = size, TextColor3 = color,
		Size = UDim2.new(1, 0, 0, math.ceil(size * 1.25)), TextXAlignment = Enum.TextXAlignment.Center,
	}, parent)
	new("UIStroke", { Thickness = math.clamp(size * 0.1, 1.5, 3.7), Color = BLACK, LineJoinMode = Enum.LineJoinMode.Bevel }, l)
	for k, v in props do
		(l :: any)[k] = v
	end
	return l
end

local function gradient(o: GuiObject, pal: { Color3 })
	o.BackgroundColor3 = WHITE
	local keys: { ColorSequenceKeypoint } = {}
	for i, c in pal do
		table.insert(keys, ColorSequenceKeypoint.new((i - 1) / (#pal - 1), c))
	end
	new("UIGradient", { Rotation = 90, Color = ColorSequence.new(keys) }, o)
end

local function button(parent: Instance, name: string, text: string, size: number, pal: { Color3 }, lipColor: Color3): (TextButton, TextLabel, Frame)
	local lip = new("Frame", { Name = name .. "Lip", BackgroundColor3 = lipColor, ZIndex = 1 }, parent)
	new("UICorner", { CornerRadius = UDim.new(0, 11) }, lip)
	new("UIStroke", { Thickness = 4, Color = BLACK, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, lip)
	local b = new("TextButton", { Name = name, Text = "", AutoButtonColor = true, ZIndex = 2 }, parent)
	new("UICorner", { CornerRadius = UDim.new(0, 11) }, b)
	new("UIStroke", { Thickness = 4, Color = BLACK, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, b)
	gradient(b, pal)
	local t = label(b, "T", text, size, WHITE, { Size = UDim2.fromScale(1, 1), ZIndex = 3, TextScaled = true })
	new("UITextSizeConstraint", { MaxTextSize = size, MinTextSize = 14 }, t)
	new("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10), PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8) }, t)
	b:GetPropertyChangedSignal("Visible"):Connect(function()
		lip.Visible = b.Visible
	end)
	-- (Agent A, 2026-11-22) hover lifts, a press squeezes, a release clicks
	local sc = new("UIScale", { Name = "Press" }, b)
	local TS = game:GetService("TweenService")
	local function to(v: number, info: TweenInfo?)
		TS:Create(sc, info or TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = v }):Play()
	end
	b.MouseEnter:Connect(function() to(1.05) end)
	b.MouseLeave:Connect(function() to(1) end)
	b.MouseButton1Down:Connect(function() to(0.93, TweenInfo.new(0.07, Enum.EasingStyle.Quad)) end)
	b.MouseButton1Up:Connect(function() to(1.05) end)
	b.Activated:Connect(function()
		if game:GetService("RunService"):IsClient() then
			local ok, fb = pcall(function()
				return require(script.Parent:WaitForChild("Feedback")) :: any
			end)
			if ok and fb then
				fb.play("Click")
			end
		end
	end)
	return b, t, lip
end

local function placeButton(b: TextButton, x: number, y: number, w: number, h: number)
	b.Position = UDim2.fromOffset(x, y)
	b.Size = UDim2.fromOffset(w, h)
	local lip = b.Parent and b.Parent:FindFirstChild(b.Name .. "Lip")
	if lip and lip:IsA("Frame") then
		lip.Position = UDim2.fromOffset(x, y + 5)
		lip.Size = UDim2.fromOffset(w, h)
	end
end

export type Handle = {
	Root: Frame,
	Panel: Frame,
	Pop: UIScale,
	Rows: { TextLabel },
	Again: TextButton,
	AgainText: TextLabel,
	Lobby: TextButton,
	LobbyText: TextLabel,
	Message: TextLabel,
	Mode: TextLabel,
	Unlock: TextLabel?,
	Show: () -> (),
	SetCrew: (rows: any) -> (),
}

type Slot = { Img: ImageLabel, Key: string, Alt: string?, Lbl: TextLabel?, With: string?, Without: string? }

function ResultsPanel.build(parent: Instance, o: { Name: string, Title: string, TitleColor: Color3, Rows: number, ZIndex: number?, Unlock: boolean?, Again: boolean? }): Handle
	local z = o.ZIndex or 40
	local rows = math.max(1, o.Rows)
	local danger = o.TitleColor == ResultsPanel.Colors.Red
	local hasCrew = false
	local compact = false
	-- (B, 2026-12-01, mobile UI audit E1 / E2) tight = a phone under 400 px of screen: spacing shrinks instead of the panel clipping;
	-- btnH = the button height (design px) that makes the buttons 44 px once the panel is scaled down
	local tight = false
	local btnH = 0

	-- icons from ReplicatedStorage.UiIcons; a missing one stays hidden (re-read at every Show)
	local slots: { Slot } = {}
	local function iconId(key: string): string?
		local f = ReplicatedStorage:FindFirstChild("UiIcons")
		local v = if f then f:GetAttribute(key) else nil
		if typeof(v) == "string" and v ~= "" then
			return v
		end
		return nil
	end
	local function refreshIcons()
		for i = #slots, 1, -1 do
			local s = slots[i]
			if not s.Img.Parent then
				table.remove(slots, i)
			else
				local id = iconId(s.Key) or (if s.Alt then iconId(s.Alt) else nil)
				s.Img.Image = id or ""
				s.Img.Visible = id ~= nil
				if s.Lbl then
					s.Lbl.Text = (if id then s.With else s.Without) or ""
				end
			end
		end
	end
	local function addIcon(p: Instance, key: string, size: number, props: { [string]: any }, alt: string?): ImageLabel
		local img = new("ImageLabel", { Name = "Icon_" .. key, BackgroundTransparency = 1, Image = "", Visible = false, ScaleType = Enum.ScaleType.Fit, Size = UDim2.fromOffset(size, size) }, p)
		for k, v in props do
			(img :: any)[k] = v
		end
		table.insert(slots, { Img = img, Key = key, Alt = alt })
		return img
	end

	local root = new("Frame", { Name = o.Name, BackgroundColor3 = BLACK, BackgroundTransparency = 0.4, Size = UDim2.fromScale(1, 1), Visible = false, ZIndex = z }, parent)
	-- a visible Modal button frees the mouse (the game locks it in first person)
	new("TextButton", { Name = "FreeMouse", BackgroundTransparency = 1, Text = "", Size = UDim2.fromOffset(0, 0), Modal = true, ZIndex = z }, root)
	local holder = new("Frame", { Name = "Holder", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(520, 400), ZIndex = z }, root)
	local fit = new("UIScale", { Name = "Fit" }, holder)
	local win = new("Frame", { Name = "Window", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = z }, holder)
	local pop = new("UIScale", { Name = "Pop", Scale = 1 }, win)
	-- the lip behind the window
	local winLip = new("Frame", { Name = "Lip", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, 9), Size = UDim2.fromScale(1, 1), BackgroundColor3 = hex("110320"), ZIndex = z }, win)
	new("UICorner", { CornerRadius = UDim.new(0, 18) }, winLip)
	new("UIStroke", { Thickness = 5, Color = BLACK, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, winLip)
	local panel = new("Frame", { Name = "Panel", Size = UDim2.fromScale(1, 1), ZIndex = z + 1 }, win)
	new("UICorner", { CornerRadius = UDim.new(0, 18) }, panel)
	new("UIStroke", { Thickness = 5, Color = BLACK, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, panel)
	gradient(panel, { hex("3D1670"), hex("260A42") })

	-- header strip (gold, or red for GAME OVER), a black line under it, the title and the icon
	local pal = if danger then HEAD_DANGER else HEAD_GOLD
	local header = new("Frame", { Name = "Header", Size = UDim2.new(1, 0, 0, 66) }, panel)
	new("UICorner", { CornerRadius = UDim.new(0, 18) }, header)
	gradient(header, pal)
	local headFill = new("Frame", { Name = "HeaderFill", Position = UDim2.fromOffset(0, 33), Size = UDim2.new(1, 0, 0, 33) }, panel) -- squares the header's bottom corners
	gradient(headFill, { pal[2], pal[3] })
	local headLine = new("Frame", { Name = "HeaderLine", BackgroundColor3 = BLACK, Position = UDim2.fromOffset(0, 66), Size = UDim2.new(1, 0, 0, 5) }, panel)
	local titleShadow = new("TextLabel", { Name = "TitleShadow", BackgroundTransparency = 1, FontFace = FONT, Text = o.Title, TextSize = 40, TextColor3 = BLACK, TextTransparency = 0.25, Size = UDim2.new(1, 0, 0, 50), Position = UDim2.fromOffset(4, 6) }, panel)
	local title = label(panel, "Title", o.Title, 40, WHITE, { Size = UDim2.new(1, 0, 0, 50), Position = UDim2.fromOffset(0, 2), ZIndex = 3 })
	local headIcon = addIcon(panel, if danger then "skull" else "vault", 64, { Name = "HeaderIcon", Position = UDim2.fromOffset(14, -14), ZIndex = 4 })

	-- the difficulty pill (filled by Show)
	local pill = new("Frame", { Name = "ModePill", AnchorPoint = Vector2.new(0.5, 0), AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 30), BackgroundColor3 = hex("3FA81C") }, panel)
	new("UICorner", { CornerRadius = UDim.new(0, 15) }, pill)
	new("UIStroke", { Thickness = 3, Color = BLACK, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, pill)
	new("UIPadding", { PaddingLeft = UDim.new(0, 16), PaddingRight = UDim.new(0, 16) }, pill)
	local mode = label(pill, "Mode", "", 17, WHITE, { AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 30) })

	-- the reason / status line under the header
	local message = label(panel, "Message", "", 20, hex("FFD0D0"), { Size = UDim2.new(1, -36, 0, 26), Position = UDim2.fromOffset(18, 80), TextWrapped = true })

	-- the stat rows: dark inset; handle.Rows[i] are the hidden proxies the callers write "LABEL   VALUE" into
	local inset = new("Frame", { Name = "Stats", BackgroundColor3 = BLACK, BackgroundTransparency = 0.55 }, panel)
	new("UICorner", { CornerRadius = UDim.new(0, 12) }, inset)
	new("UIStroke", { Thickness = 3, Color = BLACK, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, inset)
	local list: { TextLabel } = {}
	local rowViews: { { Frame: Frame, Label: TextLabel, Value: TextLabel, Shown: boolean } } = {}
	local layout: () -> () = function() end
	for i = 1, rows do
		local spec = ROW_SPEC[math.min(i, #ROW_SPEC)]
		local proxy = new("TextLabel", { Name = "Stat" .. i, BackgroundTransparency = 1, Text = "", Visible = false, Size = UDim2.fromOffset(0, 0), FontFace = FONT }, panel)
		local rf = new("Frame", { Name = "Row" .. i, BackgroundTransparency = 1, Visible = false }, inset)
		addIcon(rf, spec.Icon, 30, { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 10, 0.5, 0) }, spec.Alt)
		local l = label(rf, "Label", "", 20, LAVENDER, { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 50, 0.5, 0), Size = UDim2.new(0.62, -50, 0, 28), TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd })
		local v = label(rf, "Value", "", 26, spec.Color, { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -12, 0.5, 0), Size = UDim2.new(0.4, 0, 0, 32), TextXAlignment = Enum.TextXAlignment.Right })
		if i > 1 then
			new("Frame", { Name = "Divider", BackgroundColor3 = BLACK, BackgroundTransparency = 0.7, Position = UDim2.new(0, 8, 0, 0), Size = UDim2.new(1, -16, 0, 2) }, rf)
		end
		local view = { Frame = rf, Label = l, Value = v, Shown = false }
		rowViews[i] = view
		local function update()
			local lt, vt = proxy.Text:match("^(.-)%s%s%s+(.-)%s*$")
			if not lt then
				lt, vt = proxy.Text, ""
			end
			l.Text = lt :: string
			v.Text = vt :: string
			local show = (vt :: string) ~= "" and (vt :: string) ~= "-"
			if show ~= view.Shown then
				view.Shown = show
				layout()
			end
		end
		proxy:GetPropertyChangedSignal("Text"):Connect(update)
		table.insert(list, proxy)
	end
	local unlock: TextLabel? = nil
	if o.Unlock then
		unlock = label(panel, "Unlock", "", 22, hex("FFD84A"), { Size = UDim2.fromOffset(300, 28), TextWrapped = true })
	end

	-- the CREW column (shown by SetCrew)
	local crewCol = new("Frame", { Name = "Crew", BackgroundTransparency = 1, Visible = false }, panel)
	local crewTitle = label(crewCol, "Title", "CREW", 30, WHITE, { Size = UDim2.new(1, 0, 0, 36), TextXAlignment = Enum.TextXAlignment.Left })
	local crewList = new("Frame", { Name = "List", BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 40), Size = UDim2.new(1, 0, 0, 10) }, crewCol)
	new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, crewList)
	local extra = label(crewCol, "Extra", "", 18, ResultsPanel.Colors.Bonus, { Size = UDim2.new(1, 0, 0, 44), TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left })

	local again, againText = button(panel, "PlayAgain", "PLAY AGAIN", 34, PAL_LIME, LIP_LIME)
	-- (A-match, 2026-11-25, record A-2026-11-25-match-flow; user: "non mettere un'opzione gioca ancora") no PLAY AGAIN: the
	-- button is still made (callers keep their handles) but never shown; RETURN TO LOBBY takes the whole row.
	-- (B, 2026-11-29, record B-2026-11-29-hall-of-fame-crew-return; user: "aggiungi anche un tasto play again per quando si
	-- vince") shown again when the caller asks (o.Again: the VICTORY screen), beside LOBBY
	again.Visible = o.Again == true
	local lobby, lobbyText = button(panel, "ReturnToLobby", if o.Again == true then "LOBBY" else "RETURN TO LOBBY", 24, PAL_BLUE, LIP_BLUE)
	local invite, inviteText = button(crewCol, "Invite", "INVITE FRIENDS", 20, PAL_BLUE, LIP_BLUE)
	inviteText.Size = UDim2.new(1, -30, 1, 0)
	inviteText.Position = UDim2.fromOffset(30, 0)
	addIcon(invite, "friends", 26, { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 8, 0.5, 0), ZIndex = 4 })
	invite.Visible = false
	-- (A, 2026-12-12) the friend bonus pill beside INVITE FRIENDS and the notes under it (see the header)
	local okRC, RetentionConfig = pcall(function()
		return require(script.Parent:WaitForChild("RetentionConfig", 5) :: ModuleScript) :: any
	end)
	local perFriend = if okRC and type(RetentionConfig) == "table" then RetentionConfig.FriendBonus.PerFriend else 0.1
	local tagFits = true
	local inviteTag = new("Frame", { Name = "InviteTag", Visible = false, ZIndex = 3 }, crewCol)
	new("UICorner", { CornerRadius = UDim.new(0, 10) }, inviteTag)
	new("UIStroke", { Thickness = 3, Color = BLACK, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, inviteTag)
	gradient(inviteTag, { hex("FFF07A"), hex("FFB41F") })
	local tagText = new("TextLabel", {
		Name = "T", BackgroundTransparency = 1, FontFace = FONT, Text = string.format("+%d%% PER FRIEND", math.floor(perFriend * 100 + 0.5)),
		TextColor3 = hex("3A1360"), TextScaled = true, Size = UDim2.fromScale(1, 1), ZIndex = 4,
	}, inviteTag)
	new("UITextSizeConstraint", { MaxTextSize = 17, MinTextSize = 10 }, tagText)
	new("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 4) }, tagText)
	invite:GetPropertyChangedSignal("Visible"):Connect(function()
		inviteTag.Visible = invite.Visible and tagFits
	end)
	local function note(name: string, icon: string, size: number, color: Color3): (Frame, TextLabel)
		local f = new("Frame", { Name = name, BackgroundTransparency = 1, Visible = false }, crewCol)
		addIcon(f, icon, 24, { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 0, 0.5, 0), ZIndex = 3 })
		local t = label(f, "T", "", size, color, {
			Position = UDim2.fromOffset(32, 0), Size = UDim2.new(1, -32, 1, 0), TextXAlignment = Enum.TextXAlignment.Left, TextScaled = true,
		})
		new("UITextSizeConstraint", { MaxTextSize = size, MinTextSize = 10 }, t)
		return f, t
	end
	local noteFriend, noteFriendText = note("NoteFriends", "friends", 17, ResultsPanel.Colors.Bonus)
	local noteLike, noteLikeText = note("NoteLike", "heart", 15, LAVENDER)
	local function notesNow(): (string, string)
		local lp = Players.LocalPlayer
		local fb = lp and lp:GetAttribute("FriendBonus")
		local friendText = if typeof(fb) == "number" and fb > 0
			then string.format("FRIEND CREW BONUS +%d%% TOKENS", math.floor(fb * 100 + 0.5))
			else ""
		local likeText = if o.Again == true and lp and lp:GetAttribute("LikeLine") == true
			then "HAD FUN? A THUMBS UP ON THE GAME PAGE HELPS"
			else ""
		return friendText, likeText
	end
	-- (A, review 2026-12-12) InvitePromptOpen on the local player while Roblox's invite prompt is open: SocialPromptClient's
	-- automatic Win ask (RSVP / opt-in) waits, so two system prompts never stack
	local invitesOpen = 0
	invite.Activated:Connect(function()
		local lp = Players.LocalPlayer
		if not lp then
			return
		end
		task.spawn(function()
			local closed = false
			local conn = SocialService.GameInvitePromptClosed:Connect(function(sender: Player)
				if sender == lp then
					closed = true
				end
			end)
			invitesOpen += 1
			lp:SetAttribute("InvitePromptOpen", true)
			local ok = pcall(function()
				local opts = Instance.new("ExperienceInviteOptions")
				opts.PromptMessage = "Help us burn the vault before Monday!"
				SocialService:PromptGameInvite(lp, opts)
			end)
			if not ok then
				message.Text = "Invites are not available right now"
			else
				local stop = os.clock() + 60
				while not closed and os.clock() < stop do
					task.wait(0.2)
				end
			end
			conn:Disconnect()
			invitesOpen -= 1
			if invitesOpen <= 0 then
				lp:SetAttribute("InvitePromptOpen", nil)
			end
		end)
	end)

	local function crewEntry(r: any, i: number, mine: boolean)
		local e = new("Frame", { Name = "P" .. i, LayoutOrder = i, Size = UDim2.new(1, 0, 0, 74) }, crewList)
		gradient(e, { hex("4C2180"), hex("3A1867") })
		new("UICorner", { CornerRadius = UDim.new(0, 13) }, e)
		new("UIStroke", { Thickness = 3, Color = if mine then hex("FFD84A") else BLACK, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, e)
		-- (Agent A, 2026-11-22, UI quality pass round 3, approved mockup) the player's headshot at the row's left
		local face = new("ImageLabel", { Name = "Avatar", BackgroundColor3 = hex("1B0732"), Position = UDim2.fromOffset(9, 9), Size = UDim2.fromOffset(56, 56), Image = "" }, e)
		new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, face)
		new("UIStroke", { Thickness = 3, Color = BLACK, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, face)
		local uid = tonumber(r.Id)
		if uid and uid > 0 then
			task.spawn(function()
				local ok, img = pcall(Players.GetUserThumbnailAsync, Players, uid, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
				if ok and face.Parent then
					face.Image = img
				end
			end)
		end
		label(e, "Name", tostring(r.Name or "?"), 22, WHITE, { Position = UDim2.fromOffset(76, 4), Size = UDim2.new(0.6, -76, 0, 28), TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd })
		local awards = if typeof(r.Awards) == "table" then table.concat(r.Awards, "  ") else ""
		local aw = label(e, "Awards", awards, 16, hex("FFD84A"), { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 6), Size = UDim2.new(0.4, 0, 0, 22), TextXAlignment = Enum.TextXAlignment.Right, TextScaled = true })
		new("UITextSizeConstraint", { MaxTextSize = 16, MinTextSize = 12 }, aw)
		local pills = new("Frame", { Name = "Pills", BackgroundTransparency = 1, Position = UDim2.new(0, 76, 1, -36), Size = UDim2.new(1, -86, 0, 28) }, e)
		new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, VerticalAlignment = Enum.VerticalAlignment.Center }, pills)
		local revives = tonumber(r.Revives) or 0
		local function stat(order: number, key: string, with: string, without: string)
			local p = new("Frame", { Name = "Pill" .. order, LayoutOrder = order, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 28), BackgroundColor3 = BLACK, BackgroundTransparency = 0.55 }, pills)
			new("UICorner", { CornerRadius = UDim.new(0, 14) }, p)
			new("UIStroke", { Thickness = 2, Color = BLACK, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, p)
			new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder, VerticalAlignment = Enum.VerticalAlignment.Center }, p)
			new("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 10) }, p)
			local img = addIcon(p, key, 20, { LayoutOrder = 1 })
			local lbl = label(p, "V", without, 16, WHITE, { LayoutOrder = 2, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 28) })
			local s = slots[#slots]
			s.Lbl, s.With, s.Without = lbl, with, without
			local _ = img
		end
		local burned, grabbed, kos = fmt(tonumber(r.Carried) or 0), fmt(tonumber(r.Grabbed) or 0), tostring(tonumber(r.KOs) or 0)
		stat(1, "cash2", burned, "$" .. burned .. " BURNED")
		stat(2, "handTool", grabbed, grabbed .. " GRABBED")
		stat(3, "skull", kos, kos .. " KO")
		stat(4, "heart", tostring(revives), revives .. (if revives == 1 then " REVIVE" else " REVIVES"))
	end

	-- layout: everything is placed from the visible rows, whether the CREW column is there, and a compact phone mode
	local W, H = 520, 400
	local PAD = 18
	layout = function()
		local c = compact
		local head = if tight then 48 elseif c then 56 else 66 -- (B, 2026-12-01, audit E1) tight: 48
		W = if hasCrew then 880 else 520
		header.Size = UDim2.new(1, 0, 0, head)
		headFill.Position = UDim2.fromOffset(0, head / 2)
		headFill.Size = UDim2.new(1, 0, 0, head / 2)
		headLine.Position = UDim2.fromOffset(0, head)
		local tsize = if tight then 32 elseif c then 36 else 40
		title.TextSize, titleShadow.TextSize = tsize, tsize
		title.Position = UDim2.fromOffset(0, (head - 50) / 2 - 2)
		titleShadow.Position = UDim2.fromOffset(4, (head - 50) / 2 + 2)
		local isz = if tight then 44 elseif c then 52 else 64
		headIcon.Size = UDim2.fromOffset(isz, isz)
		headIcon.Position = UDim2.fromOffset(14, if c then -10 else -14)
		local y = head + 5
		if message.Text ~= "" then
			y += if tight then 5 else 10 -- (B, 2026-12-01, audit E1)
			message.Visible = true
			message.Position = UDim2.fromOffset(PAD, y)
			y += 26
		else
			message.Visible = false
		end
		y += if tight then 5 else 10 -- (B, 2026-12-01, audit E1)
		pill.Position = UDim2.new(0.5, 0, 0, y)
		y += 30 + (if tight then 7 else 12) -- (B, 2026-12-01, audit E1)
		-- left column: the stat rows
		local colL = if hasCrew then 400 else W - 2 * PAD
		local rowH = if tight then 34 elseif c then 38 else 44 -- (B, 2026-12-01, audit E1) tight: 34
		local n = 0
		for _, v in rowViews do
			v.Frame.Visible = v.Shown
			if v.Shown then
				v.Frame.Position = UDim2.fromOffset(0, 8 + n * rowH)
				v.Frame.Size = UDim2.new(1, 0, 0, rowH)
				local d = v.Frame:FindFirstChild("Divider")
				if d then
					(d :: Frame).Visible = n > 0
				end
				n += 1
			end
		end
		local insetH = n * rowH + 16
		inset.Position = UDim2.fromOffset(PAD, y)
		inset.Size = UDim2.fromOffset(colL, insetH)
		local leftH = insetH
		if unlock and unlock.Text ~= "" then
			unlock.Visible = true
			unlock.Position = UDim2.fromOffset(PAD, y + insetH + 6)
			unlock.Size = UDim2.fromOffset(colL, 28)
			leftH += 34
		elseif unlock then
			unlock.Visible = false
		end
		local rightH = 0
		crewCol.Visible = hasCrew
		if hasCrew then
			local cx = PAD + colL + 16
			local cw = W - PAD - cx
			local eh = if c then 66 else 74
			local ne = 0
			for _, e in crewList:GetChildren() do
				if e:IsA("Frame") then
					(e :: Frame).Size = UDim2.new(1, 0, 0, eh)
					ne += 1
				end
			end
			local listH = ne * (eh + 6)
			crewList.Size = UDim2.new(1, 0, 0, listH)
			local ey = 40 + listH
			local extraH = if extra.Text ~= "" then 44 else 0
			extra.Position = UDim2.fromOffset(0, ey)
			extra.Visible = extraH > 0
			ey += extraH + 4
			-- (B, 2026-12-01, audit E2) INVITE FRIENDS: 44+ px once scaled on a phone (design 56 or more)
			-- (B, 2026-12-01, mobile UI round 2 R2-E1) floor was 56 but the fit loop stops at 60 (PLAY AGAIN uses 60): at scale 0.73-0.75 INVITE rendered 41-43 px; same 60 floor now, so 44+ px
			local invH = if c then math.max(60, btnH) else 44
			placeButton(invite, 0, ey, 240, invH)
			-- (A, 2026-12-12) the gold pill beside the button, the notes under it
			local tagW = math.min(190, cw - 252)
			tagFits = tagW >= 120
			inviteTag.Position = UDim2.fromOffset(252, ey + math.floor((invH - 32) / 2))
			inviteTag.Size = UDim2.fromOffset(math.max(0, tagW), 32)
			inviteTag.Visible = invite.Visible and tagFits
			local ny = ey + invH + 12
			local friendText, likeText = notesNow()
			-- (review 2026-12-12) compact (a phone): no lines under the button, they pushed the panel off the screen. The
			-- crew bonus goes in the pill instead; the like line is left out.
			local pct = friendText:match("%+(%d+)%%")
			tagText.Text = if c and pct then "CREW BONUS +" .. pct .. "%"
				else string.format("+%d%% PER FRIEND", math.floor(perFriend * 100 + 0.5))
			if c then
				friendText, likeText = "", ""
			end
			noteFriendText.Text = friendText
			noteFriend.Visible = friendText ~= ""
			if friendText ~= "" then
				noteFriend.Position = UDim2.fromOffset(0, ny)
				noteFriend.Size = UDim2.fromOffset(cw, 28)
				ny += 32
			end
			noteLikeText.Text = likeText
			noteLike.Visible = likeText ~= ""
			if likeText ~= "" then
				noteLike.Position = UDim2.fromOffset(0, ny)
				noteLike.Size = UDim2.fromOffset(cw, 26)
				ny += 30
			end
			rightH = (if friendText ~= "" or likeText ~= "" then ny - 4 else ey + invH) + 5
			crewCol.Position = UDim2.fromOffset(cx, y)
			crewCol.Size = UDim2.fromOffset(cw, rightH)
			crewTitle.Size = UDim2.new(1, 0, 0, 36)
		end
		y += math.max(leftH, rightH) + (if tight then 8 else 16) -- (B, 2026-12-01, audit E1)
		-- (B, 2026-12-01, audit E2) compact: PLAY AGAIN / LOBBY at least 60 design px (was 56), more when the scale is low (btnH), so 44+ px
		local playH, lobbyH = if c then math.max(60, btnH) else 66, if c then 46 else 52
		local total = W - 2 * PAD - 14
		local pw = math.floor(total * 0.56)
		placeButton(again, PAD, y, pw, playH)
		if again.Visible then
			placeButton(lobby, PAD + pw + 14, y, total - pw, playH) -- (B, 2026-11-29) beside PLAY AGAIN
		else
			placeButton(lobby, PAD, y, total + 14, playH) -- (A-match) alone on the row (was beside PLAY AGAIN, lobbyH tall)
		end
		local _ = lobbyH
		y += playH + 5 + (if tight then 10 else PAD) -- (B, 2026-12-01, audit E1)
		H = y
		holder.Size = UDim2.fromOffset(W, H)
	end

	local function fitNow()
		local cam = workspace.CurrentCamera
		local vp = root.AbsoluteSize
		if (vp.X <= 0 or vp.Y <= 0) and cam then
			vp = cam.ViewportSize
		end
		local top = math.max(0, GuiService.TopbarInset.Max.Y)
		compact = vp.Y < 600
		tight = vp.Y < 400 -- (B, 2026-12-01, audit E1)
		-- (B, 2026-12-01, audit E1) a screen that already starts below the top bar (IgnoreGuiInset off) must not take the bar off twice:
		-- the panel was centred 58 px too low and its bottom ran off the screen
		if compact then
			local sg = root:FindFirstAncestorOfClass("ScreenGui")
			if sg and not sg.IgnoreGuiInset and root.AbsoluteSize.Y > 0 then
				top = 0
			end
		end
		local availH = math.max(100, vp.Y - top)
		-- below the Roblox top-left buttons; the scale never drops under 0.75 so text stays >= 12 px (design min 16)
		-- (B, 2026-12-01, audit E1) on a compact screen the floor is 0.62 (text 20 -> 12 px, 16 -> 10 px) and the panel always fits whole
		local floorScale = if compact then 0.62 else 0.75
		local function calc(): number
			layout()
			return math.clamp(math.min((vp.X - 24) / W, (availH - (if tight then 6 else 20)) / (H + 9)), floorScale, 1)
		end
		btnH = 0
		local s = calc()
		if compact then
			for _ = 1, 3 do
				local need = math.ceil(44 / s)
				if need <= 60 or need <= btnH then
					break
				end
				btnH = need
				s = calc()
			end
		end
		fit.Scale = s
		holder.AnchorPoint = Vector2.new(0.5, 0.5)
		holder.Position = UDim2.new(0.5, 0, 0, top + availH / 2)
	end
	message:GetPropertyChangedSignal("Text"):Connect(fitNow)
	if unlock then
		unlock:GetPropertyChangedSignal("Text"):Connect(fitNow)
	end
	invite:GetPropertyChangedSignal("Visible"):Connect(fitNow)
	root:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitNow)
	GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(fitNow)
	fitNow()
	local cam = workspace.CurrentCamera
	if cam then
		cam:GetPropertyChangedSignal("ViewportSize"):Connect(fitNow)
	end
	refreshIcons()

	-- (B, 2026-11-29, record B-2026-11-29-hall-of-fame-crew-return) the crew's votes (ReplicatedStorage CrewVote, from
	-- Systems/CrewReturn): counts on the buttons and who is still choosing; nobody leaves alone any more
	local HttpService = game:GetService("HttpService")
	-- (A, 2026-11-29 sound pass) sounds: a count-up when the panel shows, NEW BEST sting, a soft Good when another crew vote arrives
	local function fbCue(fn: (any) -> ())
		if not game:GetService("RunService"):IsClient() then
			return
		end
		local ok, fb = pcall(function()
			return require(script.Parent:WaitForChild("Feedback", 5)) :: any
		end)
		if ok and fb then
			pcall(fn, fb)
		end
	end
	-- (B, 2026-12-01, mobile UI audit E3) while this screen is up on a phone / touch screen, the HUD under it goes: a hidden stand-in
	-- ScreenGui (FolkStud "lobby", Enabled with the screen) arms FolkStudUI's window cover (rails, quest strip, crew pill, HeistHud
	-- regions) and DeviceControls' pad check, and the local player attribute ResultsOpen tells WeaponController to hide its hotbar
	local covering = false
	local coverGui: ScreenGui? = nil
	local function setCover(on: boolean)
		local lp = Players.LocalPlayer
		local pg = if lp then lp:FindFirstChildOfClass("PlayerGui") else nil
		if not lp or not pg then
			return
		end
		if on then
			local okD, Dev = pcall(function()
				return require(script.Parent:WaitForChild("Device", 5)) :: any
			 end)
			if not (okD and Dev and (Dev.compact() or Dev.input() == "touch")) then
				return
			end
		elseif not covering then
			return
		end
		covering = on
		lp:SetAttribute("ResultsOpen", if on then true else nil)
		local g = coverGui
		if not g then
			g = Instance.new("ScreenGui")
			g.Name = "WH_ResultsCover_" .. o.Name
			g.ResetOnSpawn = false
			g.Enabled = false
			g:SetAttribute("FolkStud", "lobby")
			g.Parent = pg
			coverGui = g
			local okF, Folk = pcall(function()
				return require(ReplicatedStorage:WaitForChild("FolkStudUI", 5)) :: any
			 end)
			if okF and Folk and Folk.coverWatch then
				pcall(Folk.coverWatch, g)
			end
		end
		(g :: ScreenGui).Enabled = on
	end
	root:GetPropertyChangedSignal("Visible"):Connect(function()
		setCover(root.Visible)
		markShown(root, root.Visible) -- (B, 2026-12-19, finish)
	end)
	root.Destroying:Connect(function()
		setCover(false)
		markShown(root, false) -- (B, 2026-12-19, finish)
	end)

	local lastReady = 0
	local wasGoing = false -- (A, 2026-12-16, LOBBY-1) the crew was leaving at the last update
	local function showVote()
		local raw = ReplicatedStorage:GetAttribute("CrewVote")
		if typeof(raw) ~= "string" or not root.Visible then
			return
		end
		local ok, v = pcall(function()
			return HttpService:JSONDecode(raw)
		end)
		if not ok or type(v) ~= "table" then
			return
		end
		local a, l, n = tonumber(v.a) or 0, tonumber(v.l) or 0, math.max(1, tonumber(v.n) or 1)
		if a + l > lastReady then
			fbCue(function(fb)
				fb.play("Good", { volume = 0.7 })
			end)
		end
		lastReady = a + l
		local lobbyWord = if again.Visible then "LOBBY" else "RETURN TO LOBBY"
		-- (A, 2026-12-16, record A-2026-12-16-fix-mechanics, LOBBY-1) the trip failed and the vote is open again (Systems/CrewReturn):
		-- the buttons read as before and the line says why
		if wasGoing and not v.go then
			againText.Text = "PLAY AGAIN"
			lobbyText.Text = lobbyWord
			message.Text = "COULD NOT LEAVE: CHOOSE AGAIN"
		end
		wasGoing = v.go == true
		if n > 1 then
			againText.Text = if a > 0 then string.format("PLAY AGAIN %d/%d", a, n) else "PLAY AGAIN"
			lobbyText.Text = if l > 0 then string.format("%s %d/%d", lobbyWord, l, n) else lobbyWord
			if v.go then
				message.Text = "LEAVING TOGETHER..."
			elseif a + l > 0 then
				message.Text = string.format("WAITING FOR YOUR CREW: %d/%d READY", a + l, n)
			end
		elseif v.go then
			message.Text = "LEAVING..."
		end
	end
	ReplicatedStorage:GetAttributeChangedSignal("CrewVote"):Connect(showVote)
	root:GetPropertyChangedSignal("Visible"):Connect(showVote)
	-- (B, 2026-12-19, readiness 5 / UI-S13) the gamepad focus goes with the screen
	root:GetPropertyChangedSignal("Visible"):Connect(function()
		local sel = GuiService.SelectedObject
		if not root.Visible and sel and sel:IsDescendantOf(root) then
			GuiService.SelectedObject = nil
		end
	end)

	local handle: Handle = {
		Root = root, Panel = panel, Pop = pop, Rows = list, Again = again, AgainText = againText, Lobby = lobby, LobbyText = lobbyText,
		Message = message, Mode = mode, Unlock = unlock, Show = function() end, SetCrew = function(_rows: any) end,
	}
	handle.Show = function()
		-- the match's map and difficulty, and what the win opened
		local d = DifficultyConfig.Current()
		mode.Text = string.upper(DifficultyConfig.CurrentMap().Name .. " - " .. d.Name)
		pill.BackgroundColor3 = d.Color:Lerp(BLACK, 0.3)
		if unlock then
			local lp = Players.LocalPlayer
			local opened = if lp then lp:GetAttribute("NewUnlock") else nil
			unlock.Text = if typeof(opened) == "string" and opened ~= "" then "NEW: " .. opened .. " UNLOCKED!" else ""
			-- (B, 2026-11-29, hall of fame) a new best time for this difficulty and crew type (CrewStats, NewBestTime s)
			local best = if lp then lp:GetAttribute("NewBestTime") else nil
			if typeof(best) == "number" and best > 0 then
				local t = string.format("NEW BEST TIME %d:%02d!", best // 60, best % 60)
				unlock.Text = if unlock.Text ~= "" then string.gsub(unlock.Text, "^NEW: ", "") .. "  " .. t else t
			end
		end
		refreshIcons()
		fitNow()
		root.Visible = true
		lastReady = 0
		-- one count-up for the stats as they appear (the rows do not animate one by one)
		task.delay(0.4, function()
			fbCue(function(fb)
				fb.countUp(6)
			end)
		end)
		if unlock and unlock.Text:find("NEW BEST TIME", 1, true) then
			task.delay(2.2, function()
				fbCue(function(fb)
					fb.play("NewBest")
				end)
			end)
		end
		pop.Scale = 0.5
		TweenService:Create(pop, TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		-- (B, 2026-12-19, readiness 5 / UI-S13) a gamepad starts on the main button: PLAY AGAIN when it shows (VICTORY), else
		-- RETURN TO LOBBY (nothing on this screen costs Robux)
		task.delay(0.08, function()
			local okD, Dev = pcall(function()
				return require(script.Parent:WaitForChild("Device", 5)) :: any
			end)
			if root.Visible and okD and Dev and Dev.input() == "gamepad" then
				GuiService.SelectedObject = if again.Visible then again else lobby
			end
		end)
	end
	handle.SetCrew = function(rowsIn: any)
		for _, c in crewList:GetChildren() do
			if c:IsA("Frame") then
				c:Destroy()
			end
		end
		local lp = Players.LocalPlayer
		local me = if lp then lp.UserId else 0
		local parts: { string } = {}
		if typeof(rowsIn) == "table" then
			for i, r in rowsIn do
				if i > 4 then
					break
				end
				if typeof(r) == "table" then
					local mine = r.Id == me
					crewEntry(r, i, mine)
					if mine then
						if (tonumber(r.Daily) or 0) > 0 then
							table.insert(parts, "DAILY FIRST WIN +" .. fmt(r.Daily) .. " GEMS")
						end
						if (tonumber(r.AwardGems) or 0) > 0 then
							table.insert(parts, "AWARDS +" .. fmt(r.AwardGems) .. " GEMS")
						end
					end
				end
			end
		end
		extra.Text = table.concat(parts, "\n")
		hasCrew = true
		refreshIcons()
		fitNow()
		task.spawn(function()
			local ok, can = pcall(function()
				return SocialService:CanSendGameInviteAsync(lp)
			end)
			invite.Visible = ok and can == true -- hidden when this player cannot invite (vault: Friend Invites)
		end)
	end
	-- (Agent A, 2026-11-22) every part draws above the panel, whatever its screen's ZIndexBehavior (the ending's screen is
	-- Global: parts at ZIndex 1-4 drew under the panel and the victory window looked empty)
	local function lift(d: Instance)
		if d:IsA("GuiObject") and d.ZIndex <= panel.ZIndex then
			d.ZIndex += panel.ZIndex
		end
	end
	for _, d in panel:GetDescendants() do
		lift(d)
	end
	panel.DescendantAdded:Connect(lift)
	return handle
end

return ResultsPanel
