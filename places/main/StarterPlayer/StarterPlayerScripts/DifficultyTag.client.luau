--!strict
-- DifficultyTag (Agent B, 2026-11-20, record B-2026-11-20-difficulty-maps): the match's difficulty as a small coloured tag by
-- the HUD's objective (user 2026-11-20: "una piccola scritta colorata vicino all'obiettivo": NORMAL green, HARD orange,
-- IMPOSSIBLE red). It builds the frame DifficultyTag inside PlayerGui.HeistHud.Top at run time, under the vault icon, in
-- the kit's style (A's HUD files are not edited), and follows ReplicatedStorage's Difficulty attribute. Hidden until the
-- match is set (DifficultyLocked).
-- (2026-11-20: a heart for the extra life stood left of the tag; the user had it taken off the HUD: "togli la gui dei cuori".
-- The extra life itself stays: Systems/DifficultySystem, LifeSystem.)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DifficultyConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("DifficultyConfig")) :: any

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local FONT = Font.fromEnum(Enum.Font.FredokaOne)
local BLACK = Color3.new(0, 0, 0)

local tag: Frame? = nil
local grad: UIGradient? = nil
local label: TextLabel? = nil

local function refresh()
	local f = tag
	if not f or not label or not grad then
		return
	end
	local d = DifficultyConfig.Current()
	f.Visible = false -- (Agent A, 2026-11-24, user: the difficulty pill goes with the BURN THE VAULT bar; it was DifficultyConfig.IsLocked())
	label.Text = d.Name
	grad.Color = ColorSequence.new(d.Color, d.Dark)
end

local function build(top: Instance)
	local old = top:FindFirstChild("DifficultyTag")
	if old then
		old:Destroy()
	end
	local f = Instance.new("Frame")
	f.Name = "DifficultyTag"
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Position = UDim2.fromOffset(606, 144) -- under the vault icon at the bar's right end
	f.Size = UDim2.fromOffset(136, 30)
	f.BackgroundColor3 = Color3.new(1, 1, 1)
	f.BorderSizePixel = 0
	f.ZIndex = 6
	f.Visible = false
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 9)
	corner.Parent = f
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 3
	stroke.Color = BLACK
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = f
	local g = Instance.new("UIGradient")
	g.Rotation = 90
	g.Parent = f
	local t = Instance.new("TextLabel")
	t.Name = "Label"
	t.BackgroundTransparency = 1
	t.FontFace = FONT
	t.TextColor3 = Color3.new(1, 1, 1)
	t.TextScaled = true
	t.Size = UDim2.new(1, -12, 1, -6)
	t.Position = UDim2.fromOffset(6, 3)
	t.ZIndex = 7
	t.Text = ""
	local limit = Instance.new("UITextSizeConstraint")
	limit.MaxTextSize = 19
	limit.Parent = t
	local ts = Instance.new("UIStroke")
	ts.Thickness = 2.4
	ts.Color = BLACK
	ts.LineJoinMode = Enum.LineJoinMode.Bevel
	ts.Parent = t
	t.Parent = f
	f.Parent = top
	tag, grad, label = f, g, t
	refresh()
end

local function watchHud(hud: Instance)
	if hud.Name ~= "HeistHud" then
		return
	end
	local top = hud:WaitForChild("Top", 10)
	if top then
		build(top)
	end
end

playerGui.ChildAdded:Connect(watchHud)
local hud = playerGui:FindFirstChild("HeistHud")
if hud then
	task.spawn(watchHud, hud)
end
ReplicatedStorage:GetAttributeChangedSignal("Difficulty"):Connect(refresh)
ReplicatedStorage:GetAttributeChangedSignal("DifficultyLocked"):Connect(refresh)
