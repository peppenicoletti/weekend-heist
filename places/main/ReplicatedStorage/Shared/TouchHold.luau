--!strict
-- TouchHold (Agent B, 2026-12-05, record B-2026-12-05-five-item-list; user: "tenendo premuto continua a prendere, anche da
-- telefono bisogna riuscire a toccare e prendere dove mira il cross air"; chose "a finger down = the crosshair"): on a
-- touch screen, a finger down on the world (not on a button or other UI, not on the move stick) is the Use input held
-- at the crosshair, for as long as it stays down, also while it drags to turn the view. The tapped point no longer aims.
--   * MountainGrab (the Hand) grabs at the crosshair while it is down, as a held click does.
--   * ToolController (the tools, but not the vacuums, whose tap still toggles them) uses the tool at the crosshair while it
--     is down, but only while that use would take something: a finger turning the view off the pile swings nothing.
-- Touches that UI or ContextActionService took (buttons, Roblox's move stick and jump button) are processed and ignored;
-- one that starts where the move stick lives (the lower 2/3 of the left 40% of the screen) is ignored too.

local UserInputService = game:GetService("UserInputService")

local TouchHold = {}

local held: { [InputObject]: boolean } = {}
local count = 0
local changed = Instance.new("BindableEvent")
-- fires (down: boolean) when the first finger lands on the world and when the last one lifts
TouchHold.Changed = changed.Event

local function stickZone(at: Vector3): boolean
	local cam = workspace.CurrentCamera
	local size = if cam then cam.ViewportSize else Vector2.new(1, 1)
	return at.X < size.X * 0.4 and at.Y > size.Y / 3
end

local function lift(input: InputObject)
	if held[input] then
		held[input] = nil
		count -= 1
		if count == 0 then
			changed:Fire(false)
		end
	end
end

UserInputService.InputBegan:Connect(function(input, processed)
	if processed or input.UserInputType ~= Enum.UserInputType.Touch or held[input] or stickZone(input.Position) then
		return
	end
	held[input] = true
	count += 1
	if count == 1 then
		changed:Fire(true)
	end
end)
UserInputService.InputEnded:Connect(lift)
UserInputService.TouchEnded:Connect(function(input)
	lift(input)
end)
-- the app sent to the background: every finger counts as lifted
UserInputService.WindowFocusReleased:Connect(function()
	for input in held do
		lift(input)
	end
end)

-- Studio test: the LocalPlayer attribute DevTouchHold (true / false, set on the client) stands for one finger down on
-- the world
if game:GetService("RunService"):IsStudio() then
	local lp = game:GetService("Players").LocalPlayer
	if lp then
		local dev = false
		lp:GetAttributeChangedSignal("DevTouchHold"):Connect(function()
			local on = lp:GetAttribute("DevTouchHold") == true
			if on ~= dev then
				dev = on
				count += if on then 1 else -1
				if count == (if on then 1 else 0) then
					changed:Fire(on)
				end
			end
		end)
	end
end

-- true while a finger is down on the world
function TouchHold.down(): boolean
	return count > 0
end

return TouchHold
