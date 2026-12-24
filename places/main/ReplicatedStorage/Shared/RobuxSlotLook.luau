--!strict
-- (A, 2026-12-22, record A-2026-12-22-phone-hud-layout; user: "gli slot cosi che si vedano meglio e siano piu belli",
-- version A approved) The look of the two Robux hotbar slots (MaxToolClient, PiggyPopClient) while Shared/PhoneHud.On: a dark
-- plate like the other slots with faint rays, the picture bigger and breaking out of the top, a straight price pill on the
-- bottom edge (it was a tilted ribbon on the top) and one gold word over it. Same place and size in the hotbar as before.
--   local look = Look.dress(parts)   -- repaints the slot the client built
--   look.scale(k)                    -- the slot's UIScale: the pill keeps 17 px and its text 13 px on a small screen
--   look.set(text, robux, kind, label)   -- kind: "price" green, "ask" orange (BUY?), "own" orange, "time" red
local TextService = game:GetService("TextService")

local RAYS = "rbxassetid://93979830959052" -- the game's own rays (FolkStudUI.ART.rays)
local COLORS = {
	price = Color3.fromHex("3FD15F"),
	ask = Color3.fromHex("FFA51A"),
	own = Color3.fromHex("FFA51A"),
	time = Color3.fromHex("F0424A"),
}

export type Parts = {
	Stage: Frame, Fill: Frame, Gradient: UIGradient, Icon: GuiObject, IconSize: number, IconAt: Vector2,
	Rib: Frame, Robux: ImageLabel, Text: TextLabel, Sub: TextLabel, Key: TextLabel,
}

local Look = {}

function Look.dress(p: Parts): any
	p.Fill.BackgroundColor3 = Color3.new(1, 1, 1)
	p.Gradient.Color = ColorSequence.new(Color3.fromHex("43207A"), Color3.fromHex("1D0B38"))
	local rays = Instance.new("ImageLabel")
	rays.Name = "Rays"
	rays.BackgroundTransparency = 1
	rays.Image = RAYS
	rays.ImageColor3 = Color3.fromHex("8A5AE0")
	rays.ImageTransparency = 0.55
	rays.AnchorPoint = Vector2.new(0.5, 0.5)
	rays.Position = UDim2.fromScale(0.5, 0.42)
	rays.Size = UDim2.fromScale(1.7, 1.7)
	rays.ZIndex = 4
	rays.Parent = p.Fill

	p.Icon.AnchorPoint = Vector2.new(0.5, 0.5)
	p.Icon.Position = UDim2.new(0.5, p.IconAt.X, 0.5, p.IconAt.Y)
	p.Icon.Size = UDim2.fromOffset(p.IconSize, p.IconSize)

	p.Rib.Rotation = 0
	p.Rib.AnchorPoint = Vector2.new(0.5, 0.5)
	local shade = Instance.new("UIGradient")
	shade.Name = "Shade"
	shade.Rotation = 90
	shade.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(176, 176, 176))
	shade.Parent = p.Rib
	local corner = p.Rib:FindFirstChildOfClass("UICorner")
	p.Robux.AnchorPoint = Vector2.new(0, 0.5)
	p.Text.AnchorPoint = Vector2.new(0, 0.5)
	p.Text.TextXAlignment = Enum.TextXAlignment.Center
	p.Text.TextWrapped = false
	p.Sub.AnchorPoint = Vector2.new(0.5, 0.5)
	p.Sub.TextColor3 = Color3.fromHex("FFE04A")
	p.Sub.TextWrapped = false
	p.Key.Position = UDim2.fromOffset(7, 9)

	local k = 1
	local text, robux, kind, label = "", false, "price", ""
	local widthOf, width = "", 0 -- the last measured text (the slots repaint several times a second)
	local function paint()
		local s = math.max(k, 0.2)
		local h = math.max(34, 17 / s) -- design px of the 104 slot
		local ts = math.max(23, math.ceil(13 / s))
		local key = text .. "|" .. ts
		if key ~= widthOf then
			widthOf, width = key, TextService:GetTextSize(text, ts, Enum.Font.FredokaOne, Vector2.new(1000, 1000)).X
		end
		local tw = width
		local coin = ts * 0.92
		local inner = tw + (if robux then coin + 3 else 0)
		local w = math.max(inner + 16, 62)
		p.Rib.Size = UDim2.fromOffset(w, h)
		p.Rib.Position = UDim2.new(0.5, 0, 0, 100 - 0.12 * h) -- it straddles the plate's bottom edge
		p.Rib.BackgroundColor3 = COLORS[kind] or COLORS.price
		if corner then
			corner.CornerRadius = UDim.new(0, h * 0.38)
		end
		local x = (w - inner) / 2
		p.Robux.Visible = robux
		p.Robux.Size = UDim2.fromOffset(coin, coin)
		p.Robux.Position = UDim2.new(0, x, 0.5, 0)
		p.Text.TextSize = ts
		p.Text.Text = text
		p.Text.Size = UDim2.new(0, tw + 2, 1, 0)
		p.Text.Position = UDim2.new(0, x + (if robux then coin + 3 else 0) - 1, 0.5, 0)
		local ls = math.max(19, math.ceil(11.5 / s))
		p.Sub.Visible = label ~= ""
		p.Sub.Text = label
		p.Sub.TextSize = ls
		p.Sub.Size = UDim2.fromOffset(130, ls)
		p.Sub.Position = UDim2.new(0.5, 0, 0, 100 - 0.62 * h - 0.36 * ls)
	end
	return {
		scale = function(v: number)
			if math.abs(v - k) > 0.001 then
				k = v
				paint()
			end
		end,
		set = function(t: string, withRobux: boolean, how: string, line: string)
			-- always repainted: the client's own paint has just written the old look's text, colour and places
			text, robux, kind, label = t, withRobux, how, line
			paint()
		end,
	}
end

return Look
