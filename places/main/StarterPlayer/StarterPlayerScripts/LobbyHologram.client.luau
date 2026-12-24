--!strict
-- LobbyHologram (Agent A, 2026-12-13, record A-2026-12-13-lobby-hologram-longer-hall; vault notes "Weekend Heist - Lobby"
-- and "Weekend Heist - Social Prompts"; user: "metti un ologramma in lobby con prompt ui di mettere like al gioco e
-- attivare promemoria prossimo evento ... deve essere abbastanza animato magari che fa su e giu").
-- Animates Workspace.Lobby.Hologram (where the van was) and keeps its two panels in step with what SocialPromptClient
-- found. Looks only: what the two ProximityPrompts do is in SocialPromptClient.
--   * The server's model is the rest pose: the thumb still, the LIKE panel in the middle, the event panel off.
--   * On this client only: the thumb bobs and sways from side to side, a bright band climbs its slices, it flickers now and then, the two
--     rings wobble around it, the panels hover and a scan bar runs down them.
--   * Player attributes written by SocialPromptClient (client-side): HoloEventId, HoloEventName, HoloEventStart (unix s,
--     0 = unknown), HoloEventGoing, HoloHint ("Like|TEXT|clock" or "Remind|TEXT|clock": TEXT shows for HINT_TIME s).
-- Nothing moves while the camera is farther than RANGE, so the heist pays nothing for it.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer
local lobby = workspace:WaitForChild("Lobby", math.huge)

local BOB, BOB_TIME = 0.55, 2.6 -- studs up and down, s per cycle
local SWAY, SWAY_TIME = math.rad(26), 4.2 -- the thumb turns this far to each side, s per cycle (a full turn showed its thin edge)
local SCAN_TIME = 2.2 -- s for the bright band to climb the thumb
local RANGE = 140 -- studs from the camera
local HINT_TIME = 3
local SLAB_BASE, SLAB_BAND, SEG_BASE, FLICKER = 0.3, 0.3, 0.35, 0.35
local GOLD = Color3.fromRGB(255, 205, 70)
local GREEN = Color3.fromRGB(110, 240, 150)
local WHITE = Color3.new(1, 1, 1)
local BELL, CHECK = utf8.char(128276), utf8.char(9989)

local bound: any = nil
local hintUntil: { [string]: number } = { Like = 0, Remind = 0 }

local function faces(panel: Instance): { SurfaceGui }
	local list = {}
	for _, g in panel:GetChildren() do
		if g:IsA("SurfaceGui") then
			table.insert(list, g)
		end
	end
	return list
end

local function setText(panel: Instance, name: string, text: string)
	for _, g in faces(panel) do
		local plate = g:FindFirstChild("Plate")
		local l = plate and plate:FindFirstChild(name)
		if l and l:IsA("TextLabel") then
			l.Text = text
		end
	end
end

local function setColour(panel: Instance, colour: Color3)
	for _, g in faces(panel) do
		local plate = g:FindFirstChild("Plate")
		if plate and plate:IsA("Frame") then
			plate.BackgroundColor3 = colour
			local rim = plate:FindFirstChild("Rim")
			if rim and rim:IsA("UIStroke") then
				rim.Color = colour
			end
			local l1 = plate:FindFirstChild("Line1")
			if l1 and l1:IsA("TextLabel") then
				l1.TextColor3 = colour:Lerp(WHITE, 0.25)
			end
		end
	end
end

local function countdown(start: number): string
	local left = math.floor(start - DateTime.now().UnixTimestamp)
	if left <= 0 then
		return "STARTING NOW"
	end
	local d, h, m = left // 86400, (left % 86400) // 3600, (left % 3600) // 60
	if d >= 1 then
		return string.format("IN %dD %dH", d, h)
	elseif h >= 1 then
		return string.format("IN %dH %dM", h, m)
	end
	return string.format("IN %d MIN", math.max(m, 1))
end

-- the event panel: on only while an event that has not started exists; gold "NEXT EVENT", green once the reminder is on
local function applyEvent()
	local b = bound
	if not b then
		return
	end
	local id = player:GetAttribute("HoloEventId")
	local has = type(id) == "string" and id ~= ""
	local going = has and player:GetAttribute("HoloEventGoing") == true
	b.likeTarget = b.model:GetAttribute(if has then "SlotLeft" else "SlotMid") or b.likeRest
	for _, g in faces(b.event) do
		g.Enabled = has
	end
	if b.eventPrompt then
		b.eventPrompt.Enabled = has and not going
	end
	if not has then
		return
	end
	local name = player:GetAttribute("HoloEventName")
	setColour(b.event, if going then GREEN else GOLD)
	setText(b.event, "Icon", if going then CHECK else BELL)
	setText(b.event, "Title", if going then "REMINDER ON" else "NEXT EVENT")
	setText(b.event, "Line1", if type(name) == "string" and name ~= "" then string.upper(name) else "NEW UPDATE")
	if os.clock() >= hintUntil.Remind then
		local start = player:GetAttribute("HoloEventStart")
		setText(b.event, "Line2", if type(start) == "number" and start > 0 then countdown(start) else "COMING SOON")
	end
end

-- a short answer on a panel's last line ("ONLY IN THE LIVE GAME", "TRY AGAIN LATER"...), then the usual text again
local function applyHint()
	local b = bound
	local raw = player:GetAttribute("HoloHint")
	if not b or type(raw) ~= "string" then
		return
	end
	local which, text = string.match(raw, "^(%a+)|([^|]*)|")
	if which ~= "Like" and which ~= "Remind" then
		return
	end
	hintUntil[which] = os.clock() + HINT_TIME
	setText(if which == "Like" then b.like else b.event, "Line2", text or "")
	task.delay(HINT_TIME + 0.05, function()
		if bound == b and os.clock() >= hintUntil[which] then
			if which == "Like" then
				setText(b.like, "Line2", b.likeLine2)
			else
				applyEvent()
			end
		end
	end)
end

local function bind(model: Instance)
	local thumb, ringA, ringB = model:FindFirstChild("Thumb"), model:FindFirstChild("RingA"), model:FindFirstChild("RingB")
	local like, event = model:FindFirstChild("LikePanel"), model:FindFirstChild("EventPanel")
	local tr = thumb and thumb:FindFirstChild("Root")
	local ar = ringA and ringA:FindFirstChild("Root")
	local br = ringB and ringB:FindFirstChild("Root")
	if not (thumb and ringA and ringB and tr and ar and br and like and event and tr:IsA("BasePart") and ar:IsA("BasePart")
		and br:IsA("BasePart") and like:IsA("BasePart") and event:IsA("BasePart")) then
		warn("LobbyHologram: Workspace.Lobby.Hologram is missing a piece; it stays still")
		return
	end
	local b: any = {
		model = model,
		thumb = tr, thumbRest = tr.CFrame,
		ringA = ar, ringAPos = ar.Position, ringARot = ar.CFrame.Rotation,
		ringB = br, ringBPos = br.Position, ringBRot = br.CFrame.Rotation,
		like = like, likeRest = like.CFrame, likeAt = like.CFrame, likeTarget = like.CFrame,
		event = event, eventRest = event.CFrame,
		slabs = {}, segs = {}, scans = {}, likeLine2 = "", eventPrompt = nil, flick = false,
	}
	for _, d in thumb:GetChildren() do
		if d:IsA("BasePart") and d.Name == "Slab" then
			local row = d:GetAttribute("Row")
			table.insert(b.slabs, { part = d, row = if type(row) == "number" then row else 0 })
		end
	end
	for _, r in { ringA, ringB } do
		for _, d in r:GetChildren() do
			if d:IsA("BasePart") and d.Name == "Seg" then
				table.insert(b.segs, d)
			end
		end
	end
	for _, p in { like, event } do
		for _, g in faces(p) do
			local plate = g:FindFirstChild("Plate")
			local scan = plate and plate:FindFirstChild("Scan")
			if scan and scan:IsA("Frame") then
				table.insert(b.scans, scan)
			end
			local l2 = plate and plate:FindFirstChild("Line2")
			if p == like and l2 and l2:IsA("TextLabel") and b.likeLine2 == "" then
				b.likeLine2 = l2.Text
			end
		end
	end
	local at = event:FindFirstChild("PromptAt")
	b.eventPrompt = at and at:FindFirstChildOfClass("ProximityPrompt")
	bound = b
	applyEvent()
end

local lastSlabs, flickerAt, flickerEnd = 0, os.clock() + 4, 0
RunService.RenderStepped:Connect(function(dt: number)
	local b = bound
	if not b then
		return
	end
	local cam = workspace.CurrentCamera
	if not cam or (cam.CFrame.Position - b.thumbRest.Position).Magnitude > RANGE then
		return
	end
	local t = os.clock()
	local lift = Vector3.new(0, BOB * math.sin(t * 2 * math.pi / BOB_TIME), 0)
	b.thumb.CFrame = (b.thumbRest + lift) * CFrame.Angles(0, SWAY * math.sin(t * 2 * math.pi / SWAY_TIME), math.rad(4) * math.sin(t * 1.3))
	b.ringA.CFrame = CFrame.new(b.ringAPos + lift) * CFrame.Angles(0, t * 0.9, 0) * b.ringARot
	b.ringB.CFrame = CFrame.new(b.ringBPos + lift) * CFrame.Angles(0, -t * 0.7, 0) * b.ringBRot
	b.likeAt = b.likeAt:Lerp(b.likeTarget, math.min(1, dt * 6))
	b.like.CFrame = b.likeAt * CFrame.new(0, 0.09 * math.sin(t * 1.7), 0)
	b.event.CFrame = b.eventRest * CFrame.new(0, 0.09 * math.sin(t * 1.7 + 1.6), 0)
	local s = (t / 3) % 1 * 1.2 - 0.1
	for _, f in b.scans do
		f.Position = UDim2.fromScale(0, s)
	end
	if t - lastSlabs >= 1 / 15 then
		lastSlabs = t
		if t >= flickerAt then
			flickerEnd = t + 0.12
			flickerAt = t + 3 + math.random() * 5
		end
		local flick = t < flickerEnd
		local extra = if flick then FLICKER else 0
		local band = (t / SCAN_TIME) % 1 * 16 - 2
		for _, sl in b.slabs do
			local near = math.max(0, 1 - math.abs(sl.row - band) / 1.6)
			sl.part.Transparency = math.clamp(SLAB_BASE - SLAB_BAND * near + extra, 0, 0.95)
		end
		if flick ~= b.flick then
			b.flick = flick
			for _, p in b.segs do
				p.Transparency = SEG_BASE + extra
			end
		end
	end
end)

for _, n in { "HoloEventId", "HoloEventName", "HoloEventStart", "HoloEventGoing" } do
	player:GetAttributeChangedSignal(n):Connect(applyEvent)
end
player:GetAttributeChangedSignal("HoloHint"):Connect(applyHint)
task.spawn(function()
	while true do
		task.wait(20)
		applyEvent() -- the countdown
	end
end)

-- the model is Atomic: it comes and goes whole with streaming
lobby.ChildAdded:Connect(function(c: Instance)
	if c.Name == "Hologram" then
		task.defer(bind, c)
	end
end)
lobby.ChildRemoved:Connect(function(c: Instance)
	if bound and bound.model == c then
		bound = nil
	end
end)
local there = lobby:FindFirstChild("Hologram")
if there then
	bind(there)
end
