--!strict
-- ViewOutline (Agent A, 2026-11-27, record A-2026-11-27-tools-bags-quality; user: "Sì, contorno") a thin dark outline
-- around the first-person collection tool and hands (ToolController's WH_ToolView and HandRig's WH_HandView* models in
-- the camera), so they read on the pale-yellow vault floor and the green pile. One Highlight per model, no fill.
-- WH_ToolView2 (the second die / chip of DOUBLE DIE / DOUBLE CHIP) is outlined too.
-- Off while a gun is out (WeaponOut): WeaponController's hand uses the same rig, and the guns are left as they are.
local Players = game:GetService("Players")

local player = Players.LocalPlayer
local OUTLINE = Color3.fromHex("1A0A2E")
local outlines: { Highlight } = {}

local function wanted(): boolean
	return player:GetAttribute("WeaponOut") ~= true
end

local function outline(m: Instance)
	if not m:IsA("Model") or not (m.Name:sub(1, 11) == "WH_ToolView" or m.Name:sub(1, 11) == "WH_HandView") then
		return
	end
	if m:FindFirstChild("WH_ViewOutline") then
		return
	end
	local h = Instance.new("Highlight")
	h.Name = "WH_ViewOutline"
	h.FillTransparency = 1
	h.OutlineColor = OUTLINE
	h.OutlineTransparency = 0
	h.DepthMode = Enum.HighlightDepthMode.Occluded
	h.Enabled = wanted()
	h.Adornee = m
	h.Parent = m
	table.insert(outlines, h)
	h.Destroying:Connect(function()
		local i = table.find(outlines, h)
		if i then
			table.remove(outlines, i)
		end
	end)
end

local watching: RBXScriptConnection? = nil
local function watch()
	if watching then
		watching:Disconnect()
		watching = nil
	end
	local cam = workspace.CurrentCamera
	if not cam then
		return
	end
	for _, c in cam:GetChildren() do
		outline(c)
	end
	watching = cam.ChildAdded:Connect(outline)
end

player:GetAttributeChangedSignal("WeaponOut"):Connect(function()
	local on = wanted()
	for _, h in outlines do
		h.Enabled = on
	end
end)
workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(watch)
watch()
