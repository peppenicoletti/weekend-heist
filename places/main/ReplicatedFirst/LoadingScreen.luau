--!strict
-- LoadingScreen (Agent B, 2026-11-18): the look of Weekend Heist's loading screen, shared by ReplicatedFirst/WHLoading (the
-- game's opening) and StarterPlayerScripts/MainMenu (the trips menu -> lobby and lobby -> heist).
-- User 2026-11-18: "una schermata di caricamento semplice e pulita"; answers: dark background, gold title, a thin bar
-- and a game tip.
-- LoadingScreen.build(parent) adds a Frame "Content" to a full-screen dark Frame and returns a handle:
--   SetProgress(0..1), SetTip(text?) (nil = a random tip), Fade(transparency, seconds), Content.
-- The content is a plain Frame whose pieces fade one by one, and it is not Visible while hidden. A CanvasGroup was
--   tried first: it stayed drawn on screen with GroupTransparency = 1 (seen in Play 2026-11-18).

local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

export type Handle = { Content: Frame, SetProgress: (number) -> (), SetTip: (string?) -> (), Fade: (number, number) -> () }

local LoadingScreen = {}

LoadingScreen.Tips = {
	"Grab the cash in the vault and burn it for tokens.",
	"Better tools and bigger bags are sold in EQUIPMENT.",
	"Stand on the same pad to start the heist as a crew.",
	"Guards raid the casino: buy a weapon in the ARMORY.",
	"Spend tokens on UPGRADES to work faster.",
	"Gems are rare: keep them for the Black Market.",
}

local FONT = Font.fromEnum(Enum.Font.FredokaOne)
local FONT_BOLD = Font.fromEnum(Enum.Font.FredokaOne)
-- UI pass 2026-11-22 (approved mockup 10): chunky two-line logo, thick progress bar with a stroked %, TIP in a dark pill
local GOLD = Color3.fromHex("FFD84A")
local LOGO = "rbxassetid://118505521275111" -- the logo image (uploaded 2026-11-23)
local BLACK = Color3.new(0, 0, 0)
local WHITE = Color3.new(1, 1, 1)
-- (A, 2026-12-20, record A-2026-12-20-loading-music) the background's images: the argyle / $ tile (game repo
-- assets/ui/loading/WH_LoadingPattern_tile.png), the HUD's cash, token and gem icons (assets/ui/icons/WH_Cash2, WH_Token2,
-- WH_Gem; uploaded 2026-12-20) and FolkStudUI's light rays and star
local PATTERN = "rbxassetid://85285402197533"
local CASH_IMG = "rbxassetid://127823361876500"
local TOKEN_IMG = "rbxassetid://122443798745844"
local GEM_IMG = "rbxassetid://130678927418520"
local RAYS = "rbxassetid://93979830959052"
local STAR_IMG = "rbxassetid://140461427372196"
local preloaded = false
-- (A, 2026-12-20, record A-2026-12-20-loading-music) the gate of this background and of the music that starts with the
-- opening screen (WHLoading; MainMenu adopts it): off on live servers and clients until LOADING_V2_LIVE = true (one line,
-- after the user's go and the Play tests), so a publish meanwhile ships today's loading screen. Studio: on; the attribute
-- DevLoadingV2Off = true on this ModuleScript, set in Edit before Play, gives the live view (an attribute of the
-- ReplicatedFirst service itself never reaches the client: tried 2026-12-20). Read once, here.
local LOADING_V2_LIVE = true -- (A, 2026-12-20) LIVE from the next publish: the user's go, "Sì, accendilo"
LoadingScreen.V2 = LOADING_V2_LIVE
	or (RunService:IsStudio() and script:GetAttribute("DevLoadingV2Off") ~= true)

local function new(class: string, props: { [string]: any }, parent: Instance?): any
	local o = Instance.new(class)
	for k, v in props do
		(o :: any)[k] = v
	end
	o.Parent = parent
	return o
end

local rng = Random.new()

type Piece = { Inst: Instance, Prop: string, Base: number }
type Faller = { Img: ImageLabel, X: number, Y0: number, Size: number, Speed: number, Rot: number, Spin: number, Sway: number,
	Phase: number, Flip: number, Base: number, Coin: boolean }
type Spark = { Img: ImageLabel, Per: number, Phase: number, Size: number }

function LoadingScreen.build(parent: Instance): Handle
	local pieces: { Piece } = {}
	local function reg(inst: Instance, prop: string, base: number?)
		table.insert(pieces, { Inst = inst, Prop = prop, Base = base or 0 })
	end
	local function stroke(owner: Instance, thickness: number, isText: boolean)
		local s = new("UIStroke", { Thickness = thickness, Color = BLACK, LineJoinMode = Enum.LineJoinMode.Round,
			ApplyStrokeMode = if isText then Enum.ApplyStrokeMode.Contextual else Enum.ApplyStrokeMode.Border }, owner)
		reg(s, "Transparency")
		return s
	end
	-- stroked text with a hard black drop copy behind it (big titles)
	local function bigText(holder: Instance, name: string, text: string, color: Color3, pos: UDim2, size: UDim2, maxSize: number): TextLabel
		local drop = new("TextLabel", { Name = name .. "Drop", BackgroundTransparency = 1, Text = text, FontFace = FONT, TextColor3 = BLACK, TextScaled = true,
			Position = pos + UDim2.fromOffset(0, 7), Size = size, ZIndex = 2 }, holder)
		new("UITextSizeConstraint", { MaxTextSize = maxSize, MinTextSize = 18 }, drop)
		stroke(drop, 6, true)
		reg(drop, "TextTransparency")
		local l = new("TextLabel", { Name = name, BackgroundTransparency = 1, Text = text, FontFace = FONT, TextColor3 = color, TextScaled = true,
			Position = pos, Size = size, ZIndex = 3 }, holder)
		new("UITextSizeConstraint", { MaxTextSize = maxSize, MinTextSize = 18 }, l)
		stroke(l, 5, true)
		reg(l, "TextTransparency")
		return l
	end

	local content = new("Frame", { Name = "Content", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Visible = false, ZIndex = 2 }, parent)
	-- (A, 2026-12-20, record A-2026-12-20-loading-music; user: "fai un design di caricamento bello a tema non complicato per
	-- niente, con magari banconote che cadono in sfondo", then "un po piu texture e cose che accadono nello sfondo ... uno
	-- sfondo a pattern"; mockup approved: "Sì, fallo così") the screen's own background under the title: a purple gradient, an
	-- argyle / $ pattern that drifts, slow light rays, and cash, tokens and gems falling on two layers among twinkling
	-- sparkles. It fades with the title (Fade), so a cover behaves as before: the blurred, tinted 3D view shows only while the
	-- screen comes and goes. Everything moves on os.clock() from one fixed seed, so the opening screen (WHLoading) and
	-- MainMenu's cover that takes it over draw the same frame and the handover cannot be seen. ZIndex <= 0: under the title.
	if LoadingScreen.V2 then
		if not preloaded then
			preloaded = true
			task.spawn(function()
				pcall(function()
					game:GetService("ContentProvider"):PreloadAsync({ PATTERN, CASH_IMG, TOKEN_IMG, GEM_IMG, RAYS, STAR_IMG })
				end)
			end)
		end
		local backdrop = new("Frame", { Name = "Backdrop", BackgroundColor3 = WHITE, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), ZIndex = -8 }, content)
		new("UIGradient", { Rotation = 90, Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, Color3.fromHex("401670")),
			ColorSequenceKeypoint.new(0.55, Color3.fromHex("240B46")), ColorSequenceKeypoint.new(1, Color3.fromHex("0E0520")) }) }, backdrop)
		reg(backdrop, "BackgroundTransparency")
		local pattern = new("ImageLabel", { Name = "Pattern", BackgroundTransparency = 1, Image = PATTERN, ScaleType = Enum.ScaleType.Tile,
			ZIndex = -7 }, backdrop)
		reg(pattern, "ImageTransparency", 0.925)
		local rays = new("ImageLabel", { Name = "Rays", BackgroundTransparency = 1, Image = RAYS, AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.32), SizeConstraint = Enum.SizeConstraint.RelativeYY, Size = UDim2.fromScale(1.6, 1.6), ZIndex = -6 }, backdrop)
		reg(rays, "ImageTransparency", 0.88)
		-- the falling things take this value as their own fade (1 = hidden, like a transparency)
		local fall = new("NumberValue", { Name = "FallFade", Value = 1 }, backdrop)
		reg(fall, "Value")
		local fallers: { Faller } = {}
		local frng = Random.new(20261220) -- fixed: see above
		local BACK_TINT = Color3.fromRGB(180, 168, 194) -- the back layer: a little purple and see-through
		-- { image, how many, back layer, size min / max and speed min / max as fractions of the screen's height (speed per second) }
		for _, k in { { CASH_IMG, 16, true, 0.056, 0.085, 0.074, 0.111 }, { TOKEN_IMG, 5, true, 0.041, 0.059, 0.093, 0.13 },
			{ GEM_IMG, 3, true, 0.037, 0.052, 0.083, 0.111 }, { CASH_IMG, 9, false, 0.104, 0.148, 0.157, 0.222 },
			{ TOKEN_IMG, 3, false, 0.067, 0.089, 0.176, 0.231 } } :: { { any } } do
			local back = k[3] :: boolean
			for _ = 1, k[2] :: number do
				local img = new("ImageLabel", { BackgroundTransparency = 1, Image = k[1], AnchorPoint = Vector2.new(0.5, 0.5),
					ImageColor3 = if back then BACK_TINT else WHITE, ImageTransparency = 1, ZIndex = if back then -5 else -3 }, backdrop)
				table.insert(fallers, { Img = img, X = frng:NextNumber(), Y0 = frng:NextNumber(0, 1.4), Size = frng:NextNumber(k[4], k[5]),
					Speed = frng:NextNumber(k[6], k[7]), Rot = frng:NextNumber(0, 360), Spin = frng:NextNumber(-60, 60), Sway = frng:NextNumber(0.011, 0.037),
					Phase = frng:NextNumber(0, 6.28), Flip = frng:NextNumber(1.2, 2.4), Base = if back then 0.5 else 0.1, Coin = k[1] == TOKEN_IMG })
			end
		end
		local sparks: { Spark } = {}
		for _ = 1, 18 do
			local img = new("ImageLabel", { BackgroundTransparency = 1, Image = STAR_IMG, ImageColor3 = Color3.fromRGB(255, 236, 160),
				AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(frng:NextNumber(0.02, 0.98), frng:NextNumber(0.04, 0.96)),
				ImageTransparency = 1, ZIndex = -4 }, backdrop)
			table.insert(sparks, { Img = img, Per = frng:NextNumber(1.4, 2.6), Phase = frng:NextNumber(0, 3), Size = frng:NextNumber(0.03, 0.06) })
		end
		-- one frame of the background at os.clock(); it runs only while the screen is shown
		local function drawBackdrop()
			local t = os.clock()
			local h = math.max(1, backdrop.AbsoluteSize.Y)
			local tile = math.max(8, math.floor(h * 0.237 + 0.5))
			local off = (t * h * 0.026) % tile
			pattern.TileSize = UDim2.fromOffset(tile, tile)
			pattern.Size = UDim2.new(1, tile * 2, 1, tile * 2)
			pattern.Position = UDim2.fromOffset(off - tile, off - tile)
			rays.Rotation = (t * 6) % 360
			local a = fall.Value
			for _, f in fallers do
				local y = (f.Y0 + f.Speed * t) % 1.4 - 0.2
				local px = f.Size * h
				f.Img.Position = UDim2.new(f.X, math.sin(t * 1.3 + f.Phase) * f.Sway * h, y, 0)
				if f.Coin then -- a coin flips: its width breathes
					f.Img.Size = UDim2.fromOffset(px * (0.15 + 0.85 * math.abs(math.cos(t * f.Flip + f.Phase))), px)
				else
					f.Img.Size = UDim2.fromOffset(px, px)
					f.Img.Rotation = f.Rot + f.Spin * t
				end
				f.Img.ImageTransparency = 1 - (1 - f.Base) * (1 - a)
			end
			for _, sp in sparks do
				local k = math.max(0, math.sin((t + sp.Phase) / sp.Per * math.pi * 2))
				sp.Img.Size = UDim2.fromOffset(sp.Size * h * k, sp.Size * h * k)
				sp.Img.ImageTransparency = 1 - 0.9 * k * (1 - a)
			end
		end
		local drawConn: RBXScriptConnection? = nil
		local function watch()
			if content.Visible and not drawConn then
				drawBackdrop()
				drawConn = RunService.RenderStepped:Connect(drawBackdrop)
			elseif not content.Visible and drawConn then
				drawConn:Disconnect()
				drawConn = nil
			end
		end
		content:GetPropertyChangedSignal("Visible"):Connect(watch)
		content.Destroying:Connect(function()
			if drawConn then
				drawConn:Disconnect()
				drawConn = nil
			end
		end)
	end
	-- the logo (Agent A, 2026-11-23, approved by the user: "Yes, use it"): one image, gold WEEKEND over white HEIST with a
	-- black outline and depth, already tilted (source and generator: the game repo's assets/ui/logo/). Until the image has
	-- loaded (it is the first screen of the game), the stroked text logo it replaced shows in its place.
	local title = new("Frame", { Name = "Title", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.32),
		Size = UDim2.fromScale(0.62, 0.36) }, content)
	-- (Agent A, 2026-11-25, user: "logo storto al caricamento a schermo intero") centred in Title: the size cap below only
	-- bites on big screens (Title is wider than 900 px from about 1450 px up), and with the old top-left anchor the capped
	-- logo hugged Title's left edge, about 145 px left of the middle at 1920 x 1080
	local logo = new("ImageLabel", { Name = "Logo", BackgroundTransparency = 1, Image = LOGO, ScaleType = Enum.ScaleType.Fit,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 1), ZIndex = 3 }, title)
	new("UISizeConstraint", { MaxSize = Vector2.new(900, 420) }, logo)
	reg(logo, "ImageTransparency")
	local fallback = new("Frame", { Name = "Fallback", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 0.84), Rotation = -3 }, title)
	bigText(fallback, "Weekend", "WEEKEND", GOLD, UDim2.fromScale(0, 0), UDim2.fromScale(1, 0.5), 120)
	bigText(fallback, "Heist", "HEIST", WHITE, UDim2.fromScale(0, 0.5), UDim2.fromScale(1, 0.5), 140)
	-- (IsLoaded fires no change signal, seen in Play: the text stayed over the loaded image; so it is checked a few times
	-- a second until the image is in, and the preload's own answer counts too)
	local ready = false
	local function swap()
		ready = ready or logo.IsLoaded
		fallback.Visible = not ready
	end
	swap()
	task.spawn(function()
		pcall(function()
			game:GetService("ContentProvider"):PreloadAsync({ LOGO }, function(_id: string, status: Enum.AssetFetchStatus)
				if status == Enum.AssetFetchStatus.Success then
					ready = true
				end
			end)
		end)
	end)
	-- an image that is not drawn reads IsLoaded false (the trip screens are built hidden), so the check runs until the
	-- image has been seen once; while the screen is hidden it costs nothing to look
	task.spawn(function()
		while logo.Parent and not ready do
			swap()
			task.wait(0.1)
		end
		swap()
	end)

	-- the progress bar: about 600 x 40 at 1080p, black stroke 4, corner 14, gold fill, stroked % value
	local bar = new("Frame", { Name = "Bar", BackgroundColor3 = Color3.fromHex("1B0A38"), BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.6), Size = UDim2.new(0.5, 0, 0, 40) }, content)
	new("UICorner", { CornerRadius = UDim.new(0, 14) }, bar)
	new("UISizeConstraint", { MinSize = Vector2.new(240, 28), MaxSize = Vector2.new(600, 40) }, bar)
	reg(bar, "BackgroundTransparency")
	stroke(bar, 4, false)
	local fill = new("Frame", { Name = "Fill", BackgroundColor3 = WHITE, BorderSizePixel = 0, Size = UDim2.fromScale(0, 1), ZIndex = 2 }, bar)
	new("UICorner", { CornerRadius = UDim.new(0, 14) }, fill)
	new("UIGradient", { Color = ColorSequence.new(Color3.fromHex("FFE56B"), Color3.fromHex("FFBF1F")), Rotation = 90 }, fill)
	reg(fill, "BackgroundTransparency")
	local pct = new("TextLabel", { Name = "Percent", BackgroundTransparency = 1, Text = "0%", FontFace = FONT_BOLD, TextColor3 = WHITE, TextScaled = true,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.4, 0.62), ZIndex = 4 }, bar)
	new("UITextSizeConstraint", { MaxTextSize = 24, MinTextSize = 12 }, pct)
	stroke(pct, 3, true)
	reg(pct, "TextTransparency")

	-- the tip: dark pill, a small gold TIP tag, white stroked caps
	local pill = new("Frame", { Name = "TipPill", BackgroundColor3 = Color3.fromHex("160628"), BackgroundTransparency = 0.16, BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.fromScale(0.5, 0.93), Size = UDim2.new(0.72, 0, 0, 46) }, content)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, pill)
	new("UISizeConstraint", { MinSize = Vector2.new(260, 40), MaxSize = Vector2.new(760, 46) }, pill)
	reg(pill, "BackgroundTransparency", 0.16)
	stroke(pill, 3, false)
	local tag = new("Frame", { Name = "TipTag", BackgroundColor3 = GOLD, BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 9, 0.5, 0), Size = UDim2.new(0, 48, 0.62, 0) }, pill)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, tag)
	reg(tag, "BackgroundTransparency")
	stroke(tag, 2.5, false)
	local tagText = new("TextLabel", { Name = "Text", BackgroundTransparency = 1, Text = "TIP", FontFace = FONT_BOLD, TextColor3 = WHITE, TextScaled = true,
		Size = UDim2.fromScale(1, 0.8), Position = UDim2.fromScale(0, 0.1) }, tag)
	new("UITextSizeConstraint", { MaxTextSize = 18, MinTextSize = 10 }, tagText)
	stroke(tagText, 2, true)
	reg(tagText, "TextTransparency")
	local tip = new("TextLabel", { Name = "Tip", BackgroundTransparency = 1, Text = "", FontFace = FONT_BOLD, TextColor3 = WHITE, TextScaled = true, TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 66, 0.5, 0), Size = UDim2.new(1, -78, 0.66, 0) }, pill)
	new("UITextSizeConstraint", { MaxTextSize = 22, MinTextSize = 12 }, tip)
	stroke(tip, 2.5, true)
	reg(tip, "TextTransparency")

	local handle = {} :: Handle
	handle.Content = content
	local shown = 0
	function handle.SetProgress(value: number)
		shown = math.clamp(value, 0, 1)
		fill.Size = UDim2.fromScale(shown, 1)
	pct.Text = string.format("%d%%", math.floor(shown * 100 + 0.5))
	end
	local lastTip = ""
	function handle.SetTip(text: string?)
		local t = text
		if not t then
			local tips = LoadingScreen.Tips
			repeat
				t = tips[rng:NextInteger(1, #tips)]
			until t ~= lastTip or #tips < 2
		end
		lastTip = t :: string
		tip.Text = string.upper(t :: string)
	end
	-- every visible piece (registered above) fades from 1 to its own base transparency
	for _, p in pieces do
		(p.Inst :: any)[p.Prop] = 1
	end
	local fadeToken = 0
	function handle.Fade(transparency: number, seconds: number)
		fadeToken += 1
		local my = fadeToken
		if transparency < 1 then
			content.Visible = true
		end
		for _, p in pieces do
			local target = p.Base + (1 - p.Base) * transparency
			if seconds <= 0 then
				(p.Inst :: any)[p.Prop] = target
			else
				TweenService:Create(p.Inst, TweenInfo.new(seconds), { [p.Prop] = target }):Play()
			end
		end
		if transparency >= 1 then
			if seconds <= 0 then
				content.Visible = false
			else
				task.delay(seconds + 0.05, function()
					if fadeToken == my then
						content.Visible = false
					end
				end)
			end
		end
	end
	handle.SetTip(nil)
	return handle
end

return LoadingScreen
