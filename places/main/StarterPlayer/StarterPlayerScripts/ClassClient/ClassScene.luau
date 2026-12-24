--!strict
-- ClassScene (Agent B, 2026-12-15, record B-2026-12-15-classes; vault note "Classes - Design", sections 3 and 5): the 3D
-- side of the lobby's CLASSES window, on this client only. ClassWindow (the sibling module) opens and closes it.
--   * The stage: ReplicatedStorage/Assets/ClassStage (Podium = PrimaryPart, Ring (Neon, recoloured per rarity), ActorSpot
--     (where the feet go; its front faces the camera), CameraSpot, Lights, Props), cloned into Workspace at (0, -60, 330),
--     under the lobby, and destroyed on close. Without the template a plain podium, ring and light stand in for it.
--   * The actor: the player's own avatar, built by the server into PlayerGui as the Model "ClassActor" (ClassRequest
--     "Actor"); a copy stands on ActorSpot. Until it comes (or without it) Assets/Intro/Robber1 stands in.
--   * The camera stays Custom: MainMenu's lobby guard puts back any other type every frame, so a render step after the
--     camera scripts frames the stage from CameraSpot instead (the design said Scriptable), with ClassReveal's push-in and
--     shake on top (scene.camOffset = ClassReveal.CameraOffset). Closing puts the view back where it was, behind the
--     character.
--   * With ClassReveal loaded it owns the stage's lights and the Ring's tint (its stage effects); setRarity and the
--     lights in drama are the fallback without it.
--   * Walking and jumping are sunk and Roblox's touch controls hidden while the window is open; all comes back on close.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local ContextActionService = game:GetService("ContextActionService")

local player = Players.LocalPlayer
local STAGE_AT = CFrame.new(0, -60, 330)
local CAM_STEP, SINK = "WH_ClassCamera", "WH_ClassSink"
-- (ButtonA as in MainMenu's sink, review fix: with nothing selected the gamepad's A would make the character jump)
local SINK_KEYS = { Enum.KeyCode.W, Enum.KeyCode.A, Enum.KeyCode.S, Enum.KeyCode.D, Enum.KeyCode.Space, Enum.KeyCode.Up, Enum.KeyCode.Down,
	Enum.KeyCode.Left, Enum.KeyCode.Right, Enum.KeyCode.Thumbstick1, Enum.KeyCode.ButtonA }

local Scene = {}
Scene.__index = Scene

-- a spot's frame: a part's CFrame or an attachment's world CFrame
local function spotOf(o: Instance?): CFrame?
	if o and o:IsA("BasePart") then
		return o.CFrame
	elseif o and o:IsA("Attachment") then
		return o.WorldCFrame
	elseif o and o:IsA("Model") then
		return o:GetPivot()
	end
	return nil
end

local function quiet(p: BasePart)
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
end

-- the stand-in stage when the template is missing: a podium, a Neon ring, a light, the two spots
local function fallbackStage(): Model
	local m = Instance.new("Model")
	local function part(name: string, shape: Enum.PartType, size: Vector3, cf: CFrame, col: Color3, mat: Enum.Material): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Shape = shape
		p.Size = size
		p.CFrame = cf
		p.Color = col
		p.Material = mat
		p.CastShadow = false
		quiet(p)
		p.Parent = m
		return p
	end
	local up = CFrame.Angles(0, 0, math.rad(90))
	local podium = part("Podium", Enum.PartType.Cylinder, Vector3.new(1.2, 9, 9), STAGE_AT * up, Color3.fromHex("2A0F48"), Enum.Material.SmoothPlastic)
	part("Ring", Enum.PartType.Cylinder, Vector3.new(0.35, 9.8, 9.8), STAGE_AT * CFrame.new(0, 0.45, 0) * up, Color3.fromHex("B4B9C2"), Enum.Material.Neon)
	local floor = part("Floor", Enum.PartType.Block, Vector3.new(60, 1, 60), STAGE_AT * CFrame.new(0, -1.2, 0), Color3.fromHex("160628"), Enum.Material.SmoothPlastic)
	floor.CastShadow = false
	local spot = part("ActorSpot", Enum.PartType.Block, Vector3.new(1, 0.2, 1), STAGE_AT * CFrame.new(0, 0.6, 0), Color3.new(1, 1, 1), Enum.Material.SmoothPlastic)
	spot.Transparency = 1
	local camAt = (STAGE_AT * CFrame.new(0, 4.6, -13)).Position
	local cam = part("CameraSpot", Enum.PartType.Block, Vector3.new(1, 1, 1), CFrame.lookAt(camAt, (STAGE_AT * CFrame.new(0, 3.4, 0)).Position), Color3.new(1, 1, 1), Enum.Material.SmoothPlastic)
	cam.Transparency = 1
	-- the actor faces the camera
	spot.CFrame = CFrame.lookAt(spot.Position, Vector3.new(camAt.X, spot.Position.Y, camAt.Z))
	local lights = Instance.new("Folder")
	lights.Name = "Lights"
	lights.Parent = m
	local holder = part("Key", Enum.PartType.Block, Vector3.new(1, 1, 1), STAGE_AT * CFrame.new(0, 12, -6), Color3.new(1, 1, 1), Enum.Material.SmoothPlastic)
	holder.Transparency = 1
	holder.Parent = lights
	local key = Instance.new("PointLight")
	key.Name = "Key"
	key.Brightness = 3
	key.Range = 26
	key.Parent = holder
	local rimPart = part("Rim", Enum.PartType.Block, Vector3.new(1, 1, 1), STAGE_AT * CFrame.new(0, 6, 5), Color3.new(1, 1, 1), Enum.Material.SmoothPlastic)
	rimPart.Transparency = 1
	rimPart.Parent = lights
	local rim = Instance.new("PointLight")
	rim.Name = "Rim"
	rim.Brightness = 2
	rim.Range = 14
	rim.Parent = rimPart
	m.PrimaryPart = podium
	return m
end

local function buildStage(): (Model, boolean)
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local tpl = assets and assets:FindFirstChild("ClassStage")
	local m: Model
	local real = false
	if tpl and tpl:IsA("Model") then
		m = tpl:Clone()
		m:PivotTo(STAGE_AT * tpl:GetPivot().Rotation)
		real = true
	else
		m = fallbackStage()
	end
	m.Name = "WH_ClassStage"
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanTouch = false
		end
	end
	m.Parent = workspace
	return m, real
end

-- an actor ready to stand on the stage: no scripts, nothing that collides, the root anchored, an Animator for the reveal
local function tidy(model: Model)
	for _, d in model:GetDescendants() do
		if d:IsA("BaseScript") then
			d:Destroy()
		elseif d:IsA("BasePart") then
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
		end
	end
	local hum = model:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
		hum.BreakJointsOnDeath = false
		if not hum:FindFirstChildOfClass("Animator") then
			Instance.new("Animator").Parent = hum
		end
	end
	local root = model:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		root.Anchored = true
		if not model.PrimaryPart then
			model.PrimaryPart = root
		end
	end
end

-- the feet on the spot, facing where the spot faces
local function place(model: Model, spot: CFrame)
	local root = model:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		local low = math.huge
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") and (d.Name:find("Foot") or d.Name:find("Leg")) then
				low = math.min(low, d.Position.Y - d.Size.Y / 2)
			end
		end
		local lift: number
		if low < math.huge then
			lift = root.Position.Y - low
		else
			local hum = model:FindFirstChildOfClass("Humanoid")
			lift = root.Size.Y / 2 + (if hum and hum.RigType == Enum.HumanoidRigType.R15 then hum.HipHeight else 2)
		end
		local target = CFrame.new(spot.Position + Vector3.new(0, lift, 0)) * spot.Rotation
		model:PivotTo(target * root.CFrame:ToObjectSpace(model:GetPivot()))
	else
		local cf, size = model:GetBoundingBox()
		local bottom = CFrame.new(cf.Position - Vector3.new(0, size.Y / 2, 0))
		model:PivotTo(spot * bottom:ToObjectSpace(model:GetPivot()))
	end
end

local function standIn(): Model?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local intro = assets and assets:FindFirstChild("Intro")
	local rig = intro and intro:FindFirstChild("Robber1")
	if rig and rig:IsA("Model") then
		return rig:Clone()
	end
	return nil
end

-- opens the scene; request(action, args) asks the server (ClassWindow's wrapper)
function Scene.open(request: (string, any) -> any): any
	local self = setmetatable({}, Scene) :: any
	self.closed = false
	self.busy = false
	self.push = 0
	self.onActor = nil :: ((any) -> ())? -- called when an actor replaces another, before the old one goes
	self.camOffset = nil :: (() -> CFrame)?
	local cam = workspace.CurrentCamera
	self.savedCF = cam and cam.CFrame or nil
	self.savedFov = cam and cam.FieldOfView or 70
	self.stage, self.real = buildStage()
	local st = self.stage
	self.actorSpot = spotOf(st:FindFirstChild("ActorSpot", true)) or (st:GetPivot() * CFrame.new(0, 0.6, 0))
	local camSpotObj = st:FindFirstChild("CameraSpot", true)
	local camSpot = spotOf(camSpotObj)
	local look = (self.actorSpot :: CFrame).Position + Vector3.new(0, 3, 0)
	if not camSpot then
		local front = (self.actorSpot :: CFrame).LookVector
		camSpot = CFrame.lookAt(look + front * 12 + Vector3.new(0, 1.2, 0), look)
	end
	self.camCF = camSpot :: CFrame
	self.look = look
	-- a CameraSpot may carry its own field of view (attribute FieldOfView)
	local fov = camSpotObj and camSpotObj:GetAttribute("FieldOfView")
	self.fov = if typeof(fov) == "number" then math.clamp(fov, 20, 90) else self.savedFov

	-- the light and ring that take the rarity colour, and every light's brightness (for the lights-down)
	self.rings = {} :: { BasePart }
	self.rims = {} :: { Light }
	self.lights = {} :: { [Light]: number }
	self.baseColor = {} :: { [Instance]: Color3 } -- the ring's and rims' own colours (setRarity(nil) puts them back)
	for _, d in st:GetDescendants() do
		if d:IsA("BasePart") and (d.Name == "Ring" or d:GetAttribute("RarityTint") == true) then
			table.insert(self.rings, d)
			self.baseColor[d] = d.Color
		elseif d:IsA("Light") then
			local base = d:GetAttribute("BaseBrightness")
			self.lights[d] = if typeof(base) == "number" then base else d.Brightness
			if d.Name:find("Rim") or d:GetAttribute("RarityTint") == true then
				table.insert(self.rims, d)
				self.baseColor[d] = d.Color
			end
		end
	end

	-- the camera: after the camera scripts, every frame
	RunService:UnbindFromRenderStep(CAM_STEP)
	RunService:BindToRenderStep(CAM_STEP, Enum.RenderPriority.Camera.Value + 2, function()
		local c = workspace.CurrentCamera
		if not c or self.closed then
			return
		end
		local base = self.camCF :: CFrame
		local k = self.push
		if k > 0 then
			local toward = (self.look - base.Position) * 0.22 * k
			base = base + toward
		end
		local off = self.camOffset
		if off then
			local ok, o = pcall(off)
			if ok and typeof(o) == "CFrame" then
				base = base * o
			end
		end
		c.CFrame = base
		c.Focus = CFrame.new(self.look)
		if math.abs(c.FieldOfView - self.fov) > 0.01 then
			c.FieldOfView = self.fov
		end
	end)
	-- no walking or jumping behind the window
	ContextActionService:BindActionAtPriority(SINK, function()
		return Enum.ContextActionResult.Sink
	end, false, Enum.ContextActionPriority.High.Value + 10, table.unpack(SINK_KEYS))
	-- Roblox's touch controls go while the window is open
	self.touch = {} :: { [ScreenGui]: boolean }
	local pg = player:FindFirstChildOfClass("PlayerGui")
	local function hideTouch(g: Instance)
		if g.Name == "TouchGui" and g:IsA("ScreenGui") and g.Enabled and not self.closed then
			self.touch[g] = true
			g.Enabled = false
		end
	end
	if pg then
		local tg = pg:FindFirstChild("TouchGui")
		if tg then
			hideTouch(tg)
		end
		self.touchConn = pg.ChildAdded:Connect(hideTouch)
	end

	-- the actor: the stand-in at once, the player's own avatar when the server has built it
	local stand = standIn()
	if stand then
		self:setActor(stand, false)
	end
	task.spawn(function()
		local src: Instance? = pg and pg:FindFirstChild("ClassActor")
		if not (src and src:IsA("Model")) then
			local reply = request("Actor", {})
			if type(reply) == "table" and reply.ok == false then
				warn("ClassScene: no avatar for the stage (" .. tostring(reply.err) .. ")")
			end
			-- the model replicates a moment after the reply
			local t0 = os.clock()
			while not self.closed and os.clock() - t0 < 6 do
				src = pg and pg:FindFirstChild("ClassActor")
				if src and src:IsA("Model") then
					break
				end
				task.wait(0.1)
			end
		end
		if src and src:IsA("Model") and not self.closed then
			local ok, copy = pcall(function()
				return (src :: Model):Clone()
			end)
			if ok and copy then
				if self.busy then
					self.pending = copy -- swapped in when the reveal ends (ClassWindow calls takePending)
				else
					self:setActor(copy, true)
				end
			end
		end
	end)
	return self
end

function Scene:setActor(model: Model, real: boolean)
	if self.closed then
		model:Destroy()
		return
	end
	model.Name = "Actor"
	tidy(model)
	place(model, self.actorSpot)
	model.Parent = self.stage
	local old = self.actor
	self.actor = model
	self.realActor = real
	-- the window stops the old actor's show and starts the new one's before the old model goes
	if self.onActor then
		local ok, err = pcall(self.onActor, model)
		if not ok then
			warn("ClassScene: onActor failed: " .. tostring(err))
		end
	end
	if old and old ~= model then
		old:Destroy()
	end
end

-- the player's avatar that arrived during a reveal; true when it stepped in (onActor has run)
function Scene:takePending(): boolean
	local p = self.pending
	self.pending = nil
	if p and not self.closed then
		self:setActor(p, true)
		return true
	end
	return false
end

function Scene:alive(): boolean
	return not self.closed and self.stage ~= nil and self.stage.Parent ~= nil
end

-- the ring and the rim light take the rarity colour (nil: their own colours again, for an empty slot)
function Scene:setRarity(col: Color3?)
	for _, r in self.rings do
		local c = col or self.baseColor[r]
		if r.Parent and c then
			TweenService:Create(r, TweenInfo.new(0.25), { Color = c }):Play()
		end
	end
	for _, l in self.rims do
		local c = col or self.baseColor[l]
		if l.Parent and c then
			l.Color = c
		end
	end
end

-- MYTHIC and SECRET: the camera pushes in for a moment (and the lights go down, when ClassReveal does not own them)
function Scene:drama(seconds: number, lights: boolean)
	if self.closed then
		return
	end
	if lights then
		for l, b in self.lights do
			if l.Parent then
				TweenService:Create(l, TweenInfo.new(0.25), { Brightness = b * 0.3 }):Play()
			end
		end
	end
	local holder = Instance.new("NumberValue")
	holder.Value = self.push
	holder.Changed:Connect(function(v: number)
		self.push = v
	end)
	TweenService:Create(holder, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Value = 1 }):Play()
	task.delay(seconds, function()
		if lights then
			for l, b in self.lights do
				if l.Parent then
					TweenService:Create(l, TweenInfo.new(0.5), { Brightness = b }):Play()
				end
			end
		end
		local back = TweenService:Create(holder, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut), { Value = 0 })
		back.Completed:Once(function()
			holder:Destroy()
		end)
		back:Play()
	end)
end

function Scene:close()
	if self.closed then
		return
	end
	self.closed = true
	RunService:UnbindFromRenderStep(CAM_STEP)
	ContextActionService:UnbindAction(SINK)
	if self.touchConn then
		self.touchConn:Disconnect()
		self.touchConn = nil
	end
	for g in self.touch do
		if g.Parent then
			g.Enabled = true
		end
	end
	table.clear(self.touch)
	if self.pending then
		self.pending:Destroy()
		self.pending = nil
	end
	if self.stage then
		self.stage:Destroy()
	end
	self.actor = nil
	-- the view goes back where it was, behind the character (the camera scripts start again from it)
	local cam = workspace.CurrentCamera
	if cam then
		cam.FieldOfView = self.savedFov
		local character = player.Character
		local hum = character and character:FindFirstChildOfClass("Humanoid")
		if hum then
			cam.CameraSubject = hum
		end
		if cam.CameraType ~= Enum.CameraType.Custom then
			cam.CameraType = Enum.CameraType.Custom
		end
		if self.savedCF then
			cam.CFrame = self.savedCF
		end
	end
end

return Scene
