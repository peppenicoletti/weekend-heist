--!strict
-- HallOfFameClient (Agent B, 2026-11-29, record B-2026-11-29-hall-of-fame-crew-return): fills the lobby's HALL OF FAME
-- board (Workspace.Lobby.HallOfFame.Board's SurfaceGui, 13.5 x 12.6 studs on the north wall, 729 x 680 px) from
-- ReplicatedStorage.HallOfFame (Systems/HallOfFame, read on the lobby server every 2 min).
-- User 2026-11-29: "il problema è che non si legge niente": one big list at a time, the 5 fastest wins of one difficulty
-- and crew type (NORMAL SOLO, NORMAL CREW, HARD SOLO ...), changing every CYCLE s with a slide; gold / silver / bronze for
-- the top three, a crown on #1, avatars, and this player's own best for the list shown (Best_<Solo|Crew>_<Difficulty>).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")

local player = Players.LocalPlayer
local lobby = workspace:WaitForChild("Lobby")
local model = lobby:WaitForChild("HallOfFame", 60)
if not model then
	return -- no lobby board in this server
end
local part = model:WaitForChild("Board")
local sg = part:WaitForChild("Board") :: SurfaceGui
local Icons = ReplicatedStorage:WaitForChild("UiIcons")
local DifficultyConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("DifficultyConfig"))

local hex = Color3.fromHex
local WHITE, BLACK = Color3.new(1, 1, 1), Color3.new(0, 0, 0)
local FONT = Font.fromEnum(Enum.Font.FredokaOne)
local GOLD, SILVER, BRONZE = hex("FFD21F"), hex("D9E2EC"), hex("E08A3C")
local CYCLE = 7
local TOP = 5 -- (2026-11-29, user: "non si legge niente") the top 5, in big rows
local ROW_H = 84

local function new(class: string, props: { [string]: any }, parent: Instance?): any
	local o = Instance.new(class)
	if o:IsA("GuiObject") then
		(o :: GuiObject).BorderSizePixel = 0
	end
	for k, v in props do
		(o :: any)[k] = v
	end
	o.Parent = parent
	return o
end
local function text(parent: Instance, name: string, str: string, size: number, pos: UDim2, sz: UDim2, col: Color3?, align: Enum.TextXAlignment?): TextLabel
	local l = new("TextLabel", {
		Name = name, BackgroundTransparency = 1, FontFace = FONT, Text = str, TextSize = size, TextColor3 = col or WHITE,
		Position = pos, Size = sz, TextXAlignment = align or Enum.TextXAlignment.Center, TextTruncate = Enum.TextTruncate.AtEnd,
	}, parent)
	new("UIStroke", { Thickness = math.max(2, size / 10), Color = BLACK }, l)
	return l
end
local function clock(sec: number): string
	sec = math.max(0, math.floor(sec))
	if sec >= 3600 then
		return string.format("%d:%02d:%02d", sec // 3600, (sec % 3600) // 60, sec % 60)
	end
	return string.format("%d:%02d", sec // 60, sec % 60)
end

-- the lists shown in turn: every difficulty, SOLO then CREW
type Board = { Diff: any, Kind: string }
local boards: { Board } = {}
for _, d in DifficultyConfig.Difficulties do
	table.insert(boards, { Diff = d, Kind = "Solo" })
	table.insert(boards, { Diff = d, Kind = "Crew" })
end

-- ===== layout =====
sg:ClearAllChildren()
local root = new("Frame", { Name = "Root", Size = UDim2.fromScale(1, 1), BackgroundColor3 = WHITE }, sg)
new("UIGradient", { Color = ColorSequence.new(hex("3B1478"), hex("12042A")), Rotation = 90 }, root)
local header = new("Frame", { Name = "Header", Size = UDim2.new(1, 0, 0, 96), BackgroundColor3 = WHITE }, root)
new("UIGradient", { Color = ColorSequence.new(hex("FFE600"), hex("FF8A00")), Rotation = 90 }, header)
new("ImageLabel", { Name = "Crown", BackgroundTransparency = 1, Image = Icons:GetAttribute("crown") or "", Position = UDim2.fromOffset(16, 8), Size = UDim2.fromOffset(80, 80), ScaleType = Enum.ScaleType.Fit }, header)
new("ImageLabel", { Name = "Crown2", BackgroundTransparency = 1, Image = Icons:GetAttribute("crown") or "", Position = UDim2.new(1, -96, 0, 8), Size = UDim2.fromOffset(80, 80), ScaleType = Enum.ScaleType.Fit }, header)
text(header, "Title", "HALL OF FAME", 66, UDim2.fromOffset(0, 0), UDim2.new(1, 0, 0, 70))
text(header, "Sub", "FASTEST HEISTS", 26, UDim2.fromOffset(0, 64), UDim2.new(1, 0, 0, 30), hex("5E00B0"))

-- the list's name: a big coloured pill, with dots for the lists in turn
local pill = new("Frame", { Name = "Category", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 104), Size = UDim2.fromOffset(420, 50), BackgroundColor3 = WHITE }, root)
new("UICorner", { CornerRadius = UDim.new(0, 25) }, pill)
new("UIStroke", { Thickness = 4, Color = BLACK, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, pill)
local pillText = text(pill, "Name", "", 36, UDim2.fromScale(0, 0), UDim2.fromScale(1, 1))
local dots = new("Frame", { Name = "Dots", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 158), Size = UDim2.fromOffset(#boards * 22, 12) }, root)
new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Center, Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder }, dots)
local dotList: { Frame } = {}
for i = 1, #boards do
	local d = new("Frame", { Name = "Dot" .. i, Size = UDim2.fromOffset(12, 12), BackgroundColor3 = WHITE, LayoutOrder = i }, dots)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, d)
	dotList[i] = d
end

-- the list
local clip = new("Frame", { Name = "Clip", BackgroundTransparency = 1, Position = UDim2.fromOffset(14, 178), Size = UDim2.new(1, -28, 0, TOP * ROW_H + 4), ClipsDescendants = true }, root)
local slide = new("Frame", { Name = "Slide", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, clip)
type Row = { Frame: Frame, Avatar: ImageLabel, Name: TextLabel, Time: TextLabel }
local rows: { Row } = {}
for i = 1, TOP do
	local f = new("Frame", { Name = "Row" .. i, BackgroundColor3 = WHITE, BackgroundTransparency = if i % 2 == 0 then 0.92 else 0.97, Position = UDim2.fromOffset(0, (i - 1) * ROW_H), Size = UDim2.new(1, 0, 0, ROW_H - 4) }, slide)
	new("UICorner", { CornerRadius = UDim.new(0, 12) }, f)
	local medal = new("Frame", { Name = "Medal", BackgroundColor3 = if i == 1 then GOLD elseif i == 2 then SILVER else BRONZE, Position = UDim2.fromOffset(6, 8), Size = UDim2.fromOffset(64, 64), Visible = i <= 3 }, f)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, medal)
	new("UIStroke", { Thickness = 3, Color = BLACK, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, medal)
	text(f, "Rank", tostring(i), 46, UDim2.fromOffset(6, 0), UDim2.fromOffset(64, ROW_H - 4), if i <= 3 then WHITE else hex("C9B8F0"))
	local avatar = new("ImageLabel", { Name = "Avatar", BackgroundColor3 = hex("2A0E55"), Position = UDim2.fromOffset(82, 8), Size = UDim2.fromOffset(64, 64) }, f)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, avatar)
	new("ImageLabel", { Name = "Crown", BackgroundTransparency = 1, Image = Icons:GetAttribute("crown") or "", Position = UDim2.fromOffset(92, -14), Size = UDim2.fromOffset(44, 44), Rotation = -15, Visible = i == 1, ZIndex = 3 }, f)
	local name = text(f, "Name", "", 50, UDim2.fromOffset(160, 0), UDim2.new(1, -380, 1, 0), WHITE, Enum.TextXAlignment.Left)
	local time = text(f, "Time", "", 54, UDim2.new(1, -222, 0, 0), UDim2.fromOffset(214, ROW_H - 4), GOLD, Enum.TextXAlignment.Right)
	rows[i] = { Frame = f, Avatar = avatar, Name = name, Time = time }
end
local empty = text(slide, "Empty", "NO WINS YET: BE THE FIRST!", 44, UDim2.fromOffset(0, 170), UDim2.new(1, 0, 0, 60), hex("B9A6E8"))
local yours = text(root, "Yours", "", 36, UDim2.fromOffset(14, 600), UDim2.new(1, -28, 0, 40), hex("CFFFA0"))

-- ===== filling =====
local thumbs: { [number]: string } = {}
local function avatarOf(img: ImageLabel, uid: number)
	local cached = thumbs[uid]
	if cached then
		img.Image = cached
		return
	end
	img.Image = ""
	task.spawn(function()
		local ok, url = pcall(function()
			return Players:GetUserThumbnailAsync(uid, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size48x48)
		end)
		if ok and typeof(url) == "string" then
			thumbs[uid] = url
			img.Image = url
		end
	end)
end

local data = ReplicatedStorage:WaitForChild("HallOfFame", 30)
local current = 1

local function fill()
	local b = boards[current]
	local d = b.Diff
	pill.BackgroundColor3 = d.Color
	pillText.Text = string.upper(d.Name) .. "  -  " .. (if b.Kind == "Solo" then "SOLO" else "CREW")
	for i, dot in dotList do
		dot.BackgroundTransparency = if i == current then 0 else 0.65
	end
	local raw = if data then data:GetAttribute(d.Id .. "_" .. b.Kind) else nil
	local list = {}
	if typeof(raw) == "string" then
		local ok, v = pcall(function()
			return HttpService:JSONDecode(raw)
		end)
		if ok and type(v) == "table" then
			list = v
		end
	end
	for i, r in rows do
		local e = list[i]
		r.Frame.Visible = e ~= nil
		if e then
			r.Name.Text = tostring(e.n or "?")
			r.Name.TextColor3 = if tonumber(e.u) == player.UserId then hex("8CFF00") else WHITE
			r.Time.Text = clock(tonumber(e.t) or 0)
			avatarOf(r.Avatar, tonumber(e.u) or 0)
		end
	end
	empty.Visible = #list == 0
	local mine = player:GetAttribute("Best_" .. b.Kind .. "_" .. d.Id)
	yours.Text = "YOUR BEST: " .. (if typeof(mine) == "number" then clock(mine) else "NOT YET")
end

fill()
if data then
	data.AttributeChanged:Connect(fill)
end
player.AttributeChanged:Connect(function(name: string)
	if string.sub(name, 1, 5) == "Best_" then
		fill()
	end
end)

task.spawn(function()
	while true do
		task.wait(CYCLE)
		local out = TweenService:Create(slide, TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Position = UDim2.fromScale(-1, 0) })
		out:Play()
		out.Completed:Wait()
		current = current % #boards + 1
		fill()
		slide.Position = UDim2.fromScale(1, 0)
		TweenService:Create(slide, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Position = UDim2.fromScale(0, 0) }):Play()
	end
end)
