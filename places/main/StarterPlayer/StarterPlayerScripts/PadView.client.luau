--!strict
-- PadView (Agent A, 2026-12-18, record A-2026-12-18-pad-camera-blur; vault "Weekend Heist - Lobby", ## Pad view). The
-- user approved a before/after mockup ("Sì, trasparenti 18%"; camera: "Lo segue piano"). For the lobby pad's Create Game
-- window (PlayerGui.WH_LobbyHeist), on this client only:
--   * Camera: while the window is open the view swings round the character (0.7 s) to a shot from the pad's front side
--     (its FrontAxis, the lobby's path) looking in over the pad (A, 2026-12-22, user: "flippare la view del tween di 180
--     gradi ... da fuori a dentro"; it was from the back, looking out): the character in the middle behind the window, the feet just under it. The angle stays
--     fixed; the camera glides after the character while they walk on the pad. Closing swings back (0.5 s) to the
--     normal camera, looking the way the player looked before. CameraType stays Custom (MainMenu's lobby guard puts it
--     back every frame): a render step after the camera scripts sets the CFrame, as ClassClient/ClassScene does.
--     (A, 2026-12-22, user: the view "deve rimanere tweennata" after PLAY) PLAY or AUTO START shuts the window, but the
--     shot stays while the server still holds the player on that pad (attribute PadHold), up to the departure; EXIT ends
--     the hold and swings back. The blur, the see-through sheets and the hidden labels end with the window.
--   * Blur: Lighting.WH_PadViewBlur (made here), Size 0 -> 12 with the swing, off at Size 0. A BlurEffect because a
--     DepthOfFieldEffect is not drawn at low graphics quality (measured 2026-12-18 at QualityLevel 1).
--   * The window's sheets are 18% see-through while the shot is on (set here, so a FolkStudUI rebuild keeps it); the
--     pads' labels fade out meanwhile (player attribute PadViewOn, read by LobbyPadFade), else they show through.
--   * The pad's edge: while the server holds the player (attribute PadHold, LobbyService), invisible walls made on this
--     client keep the character on the pad: walking and jumping work, walking off does not. A character a little past
--     a wall (a push, or the hold starting on the very edge) is slid back inside first, so a wall never starts inside
--     it; a big jump (a server teleport: the X, the departure) is left alone. LobbyService puts back anyone off the pad.
--   Everything is checked every frame and let go the moment a condition fails: the window shut by any path with no
--   hold left (X, EXIT, a trip called off), the departure, death, a respawn, leaving the lobby, a cutscene, another camera owner (the CLASSES
--   window, Freecam), the camera no longer Custom. Reduce effects or the OS reduced motion: cuts instead of swings.
--   Live for everybody since 2026-12-20 (user: "Tutto il pad", at the next publish); it was behind ReleaseFlags.Update1.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GuiService = game:GetService("GuiService")

local PAD_VIEW_LIVE = true -- (A, 2026-12-20) false = off everywhere (the old pad window: no camera, blur or walls)
if not PAD_VIEW_LIVE then
	return
end

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local OPEN_TIME, CLOSE_TIME = 0.7, 0.5 -- s: the swing in and back
local BLUR = 12 -- BlurEffect size at the shot (the kit's other windows use 18)
local SHEET_SEE, SHADOW_SEE = 0.18, 0.5 -- the window's sheets and their drop shadows (else a dark band shows through)
local CAM_BACK, CAM_UP, CAM_WALL, CAM_MIN = 14, 7.5, 2.5, 6 -- studs: from the feet, over the pad's top, off a wall, nearest
local FEET_AT = 0.915 -- the feet's height on screen (0 top, 1 bottom): under the window and its AUTO START pill
local FOLLOW = 6 -- 1/s: how fast the shot catches up with a walking character
local JUMP = 6 -- studs: further than this at once is a server teleport (EXIT and the X put the player off the front edge,
-- towards the camera): the shot jumps along, else the character fills the screen for a moment
local WALL_FACE, WALL_T, WALL_H = 0.2, 1, 40 -- the walls' inner face (inside the pad's edge), thickness, height
local ROOT_IN = 1.2 -- studs inside a wall's face where a slid-back character's root goes
local SLIDE_MAX = 1.5 -- studs past a wall's face: further than this it is a server teleport, left alone
local STEP = "WH_PadView"

local function padsFolder(): Instance?
	local lobby = workspace:FindFirstChild("Lobby")
	local gate = lobby and lobby:FindFirstChild("HeistGate")
	return gate and gate:FindFirstChild("Pads")
end

local function padPart(model: Instance?): BasePart?
	local p = model and model:FindFirstChild("Pad")
	return if p and p:IsA("BasePart") then p else nil
end

-- the pad under a point (its outline 1 stud wider, up to a jump over it)
local function padUnder(pos: Vector3): BasePart?
	local pads = padsFolder()
	if not pads then
		return nil
	end
	for _, m in pads:GetChildren() do
		local p = padPart(m)
		if p then
			local rel = p.CFrame:PointToObjectSpace(pos)
			if math.abs(rel.X) <= p.Size.X / 2 + 1 and math.abs(rel.Z) <= p.Size.Z / 2 + 1 and rel.Y > -2 and rel.Y < 24 then
				return p
			end
		end
	end
	return nil
end

-- the pad's front (the side facing the lobby's path), flat, in world space
local function frontOf(p: BasePart): Vector3
	local fa = p:GetAttribute("FrontAxis")
	local v = p.CFrame:VectorToWorldSpace(if typeof(fa) == "Vector3" and fa.Magnitude > 0 then fa else Vector3.zAxis)
	v = Vector3.new(v.X, 0, v.Z)
	return if v.Magnitude > 1e-3 then v.Unit else Vector3.zAxis
end

local function body(): (Model?, BasePart?)
	local c = player.Character
	local h = c and c:FindFirstChildOfClass("Humanoid")
	local r = c and c:FindFirstChild("HumanoidRootPart")
	if c and h and h.Health > 0 and r and r:IsA("BasePart") then
		return c, r
	end
	return nil, nil
end

----------------------------------------------------------------------------------------------------- the pad's edge
local walls: Folder? = nil
local wallsPad: BasePart? = nil
local filterDirty = true

local function dropWalls()
	if walls then
		walls:Destroy()
		walls = nil
		filterDirty = true
	end
	wallsPad = nil
end

local function buildWalls(p: BasePart)
	dropWalls()
	local f = Instance.new("Folder")
	f.Name = "WH_PadWalls"
	local fx, fz = p.Size.X / 2 - WALL_FACE, p.Size.Z / 2 - WALL_FACE
	local y = p.Size.Y / 2 - 1 + WALL_H / 2 -- from 1 stud under the pad's top
	local function slab(cx: number, cz: number, sx: number, sz: number)
		local w = Instance.new("Part")
		w.Name = "Wall"
		w.Anchored = true
		w.CanCollide = true
		w.CanTouch = false
		w.CastShadow = false
		w.Locked = true
		w.Transparency = 1
		w.Material = Enum.Material.SmoothPlastic
		w.Size = Vector3.new(sx, WALL_H, sz)
		w.CFrame = p.CFrame * CFrame.new(cx, y, cz)
		w.Parent = f
	end
	slab(fx + WALL_T / 2, 0, WALL_T, 2 * (fz + WALL_T))
	slab(-fx - WALL_T / 2, 0, WALL_T, 2 * (fz + WALL_T))
	slab(0, fz + WALL_T / 2, 2 * (fx + WALL_T), WALL_T)
	slab(0, -fz - WALL_T / 2, 2 * (fx + WALL_T), WALL_T)
	f.Parent = workspace
	walls = f
	wallsPad = p
	filterDirty = true
end

-- slides a character that is a little past a wall's face back inside (strict: also one near enough to touch a wall
-- that is about to go up). Further out than SLIDE_MAX it is a server teleport (the X, a put-back, the departure).
local function keepIn(p: BasePart, c: Model, r: BasePart, strict: boolean): boolean
	local rel = p.CFrame:PointToObjectSpace(r.Position)
	local fx, fz = p.Size.X / 2 - WALL_FACE, p.Size.Z / 2 - WALL_FACE
	local lx, lz = fx - ROOT_IN, fz - ROOT_IN
	local over = math.max(math.abs(rel.X) - fx, math.abs(rel.Z) - fz)
	if over > SLIDE_MAX then
		return false
	end
	local tx, tz = if strict then lx else fx + 0.1, if strict then lz else fz + 0.1
	if math.abs(rel.X) > tx or math.abs(rel.Z) > tz then
		local inside = Vector3.new(math.clamp(rel.X, -lx, lx), rel.Y, math.clamp(rel.Z, -lz, lz))
		local d = p.CFrame:PointToWorldSpace(inside) - r.Position
		c:PivotTo(c:GetPivot() + Vector3.new(d.X, 0, d.Z))
	end
	return true
end

RunService.PreSimulation:Connect(function()
	local hold = player:GetAttribute("PadHold")
	local c, r = body()
	local p: BasePart? = nil
	if typeof(hold) == "string" and c and r and player:GetAttribute("InLobby") == true then
		local pads = padsFolder()
		p = padPart(pads and pads:FindFirstChild(hold))
	end
	if not p or not c or not r then
		dropWalls()
		return
	end
	if wallsPad ~= p or not walls or walls.Parent == nil then
		if keepIn(p, c, r, true) then
			buildWalls(p)
		else
			dropWalls() -- far off the pad: the server puts them back, the walls go up then
		end
	elseif not keepIn(p, c, r, false) then
		dropWalls()
	end
end)

-------------------------------------------------------------------------------------------------- blur and sheets
local blur: BlurEffect? = nil
local function setBlur(size: number)
	if size <= 0.01 then
		if blur then
			blur.Size = 0
			blur.Enabled = false
		end
		return
	end
	local b = blur
	if not b or b.Parent == nil then
		b = Instance.new("BlurEffect")
		b.Name = "WH_PadViewBlur"
		b.Size = 0
		b.Parent = Lighting
		blur = b
	end
	local e = b :: BlurEffect
	e.Size = size
	e.Enabled = true
end

local sheets: { [GuiObject]: number } = {}
local function seeThrough(gui: Instance?)
	local root = gui and gui:FindFirstChild("Root")
	local stage = root and root:FindFirstChild("Stage")
	if not stage then
		return
	end
	for _, h in stage:GetChildren() do
		for name, t in { Window = SHEET_SEE, WindowShadow = SHADOW_SEE } do
			local f = h:FindFirstChild(name)
			if f and f:IsA("GuiObject") and sheets[f] == nil then
				sheets[f] = f.BackgroundTransparency
				f.BackgroundTransparency = math.max(f.BackgroundTransparency, t)
			end
		end
	end
end
local function solid()
	for f, t in sheets do
		if f.Parent then
			f.BackgroundTransparency = t
		end
	end
	table.clear(sheets)
end

------------------------------------------------------------------------------------------------------------ camera
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.RespectCanCollide = true
local filterAt = 0

-- the shot for feet standing at `feet` on pad p: from the pad's front side looking in, the angle fixed, kept off a wall
local function shotFor(p: BasePart, feet: Vector3, cam: Camera): CFrame
	local now = os.clock()
	if filterDirty or now - filterAt > 0.5 then
		filterDirty = false
		filterAt = now
		local list: { Instance } = {}
		for _, pl in Players:GetPlayers() do
			if pl.Character then
				table.insert(list, pl.Character)
			end
		end
		if walls then
			table.insert(list, walls)
		end
		local pads = padsFolder()
		if pads then
			table.insert(list, pads)
		end
		rayParams.FilterDescendantsInstances = list
	end
	local look = -frontOf(p)
	local eye = feet + Vector3.new(0, CAM_UP, 0)
	local dist = CAM_BACK
	local hit = workspace:Raycast(eye, -look * (CAM_BACK + CAM_WALL), rayParams)
	if hit then
		dist = math.clamp((hit.Position - eye).Magnitude - CAM_WALL, CAM_MIN, CAM_BACK)
	end
	local pos = eye - look * dist
	local tanHalf = math.tan(math.rad(cam.FieldOfView / 2))
	local pitch = math.atan2(CAM_UP, dist) - math.atan((FEET_AT - 0.5) * 2 * tanHalf)
	return CFrame.lookAt(pos, pos + look) * CFrame.Angles(-pitch, 0, 0)
end

-- from `a` to `b` round `pivot` (yaw, flat distance and height blended), looking at what both look at near the pivot
local function swing(a: CFrame, b: CFrame, pivot: Vector3, k: number): CFrame
	if k <= 0 then
		return a
	elseif k >= 1 then
		return b
	end
	local oa, ob = a.Position - pivot, b.Position - pivot
	local ya, yb = math.atan2(oa.X, oa.Z), math.atan2(ob.X, ob.Z)
	local dy = (yb - ya + math.pi) % (2 * math.pi) - math.pi
	local ha, hb = Vector2.new(oa.X, oa.Z).Magnitude, Vector2.new(ob.X, ob.Z).Magnitude
	local yaw = ya + dy * k
	local flat = ha + (hb - ha) * k
	local pos = pivot + Vector3.new(math.sin(yaw) * flat, oa.Y + (ob.Y - oa.Y) * k, math.cos(yaw) * flat)
	local la = a.Position + a.LookVector * oa.Magnitude
	local lb = b.Position + b.LookVector * ob.Magnitude
	local look = la:Lerp(lb, k)
	if (look - pos).Magnitude < 0.05 then
		return b
	end
	return CFrame.lookAt(pos, look)
end

local function ease(t: number): number -- cubic in-out
	if t < 0.5 then
		return 4 * t * t * t
	end
	local u = -2 * t + 2
	return 1 - u * u * u / 2
end

local function reduced(): boolean
	return player:GetAttribute("ReduceEffects") == true or GuiService.ReducedMotionEnabled
end

-- another script owns the camera now
local function otherOwner(): boolean
	local classes = playerGui:FindFirstChild("WH_LobbyClasses")
	if classes and classes:IsA("ScreenGui") and classes.Enabled then
		return true
	end
	local freecam = playerGui:FindFirstChild("Freecam")
	return freecam ~= nil and freecam:IsA("ScreenGui") and freecam.Enabled
end

local active = false -- the shot is on, or swinging in or back
local prog = 0 -- 0 = the normal camera, 1 = the shot
local haze = 0 -- 0 = clear, 1 = the window's blur: it goes with the window, the shot may stay
local shotHold: string? = nil -- the hold (PadHold: the pad's name) whose window was open: the shot lasts as long as it
local savedLook: Vector3? = nil -- where the player looked before the window opened
local feetAt: Vector3? = nil -- the feet point the shot follows (on the pad's top)
local shotPad: BasePart? = nil

-- what belongs to the window and not to the shot: the blur, the see-through sheets, the pads' hidden labels
local function undress()
	haze = 0
	setBlur(0)
	solid()
	if player:GetAttribute("PadViewOn") ~= nil then
		player:SetAttribute("PadViewOn", nil)
	end
end

local function letGo()
	active = false
	prog = 0
	savedLook = nil
	feetAt = nil
	shotPad = nil
	undress()
end

-- the normal camera's view: what the camera scripts give this frame, turned back to the look before the window
local function normalView(cam: Camera): CFrame
	local look = savedLook
	local focus = cam.Focus.Position
	local zoom = (cam.CFrame.Position - focus).Magnitude
	if not look or zoom < 0.5 then
		return cam.CFrame
	end
	return CFrame.lookAt(focus - look * zoom, focus)
end

RunService:BindToRenderStep(STEP, Enum.RenderPriority.Camera.Value + 2, function(dt: number)
	local cam = workspace.CurrentCamera
	local gui = playerGui:FindFirstChild("WH_LobbyHeist")
	local open = gui ~= nil and gui:IsA("ScreenGui") and gui.Enabled
	local hold = player:GetAttribute("PadHold")
	if hold ~= shotHold then
		shotHold = nil
	end
	if open and typeof(hold) == "string" then
		shotHold = hold
	end
	if not active and not open and not shotHold then
		return
	end
	local c, r = body()
	local camOk = cam ~= nil and cam.CameraType == Enum.CameraType.Custom
	local free = camOk and c ~= nil and player:GetAttribute("InLobby") == true and player:GetAttribute("InCutscene") ~= true
		and not otherOwner()
	local p = if r and free then padUnder(r.Position) else nil
	local want = (open or shotHold ~= nil) and free and p ~= nil
	if not want and (not free or not r or not shotPad) then
		if active then
			letGo() -- nothing to swing back to (dead, gone, a cutscene, another camera): let go at once
		end
		return
	end
	local root = r :: BasePart
	if want then
		if not active then
			active = true
			savedLook = cam.CFrame.LookVector
		end
		shotPad = p
		prog = if reduced() then 1 else math.min(1, prog + dt / OPEN_TIME)
	else
		prog = if reduced() then 0 else math.max(0, prog - dt / CLOSE_TIME)
	end
	if want and open then
		if player:GetAttribute("PadViewOn") ~= true then
			player:SetAttribute("PadViewOn", true)
		end
		seeThrough(gui)
		haze = if reduced() then 1 else math.min(1, haze + dt / OPEN_TIME)
	elseif haze > 0 then
		haze = if reduced() then 0 else math.max(0, haze - dt / CLOSE_TIME)
		if haze <= 0 then
			undress()
		end
	end
	local pad = shotPad :: BasePart
	local top = (pad.CFrame * CFrame.new(0, pad.Size.Y / 2, 0)).Position.Y
	local feet = Vector3.new(root.Position.X, top, root.Position.Z)
	local f = feetAt
	feetAt = if f and (feet - f).Magnitude < JUMP then f:Lerp(feet, 1 - math.exp(-FOLLOW * dt)) else feet
	local base = normalView(cam)
	if prog <= 0 then
		cam.CFrame = base -- handed back where the camera scripts go on from
		letGo()
		return
	end
	local k = ease(prog)
	cam.CFrame = swing(base, shotFor(pad, feetAt :: Vector3, cam), root.Position + Vector3.new(0, 1, 0), k)
	cam.Focus = CFrame.new(root.Position)
	setBlur(BLUR * ease(haze))
end)
