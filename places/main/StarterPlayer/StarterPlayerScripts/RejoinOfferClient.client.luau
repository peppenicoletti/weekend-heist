--!strict
-- RejoinOfferClient (Agent B, 2026-12-20, record B-2026-12-20-rejoin-match-popup; user: "nel pop devi mettere rientra e se
-- preme una x non la fara mai piu rientrare nella stessa partita"): the REJOIN card. A player who left a heist by closing the
-- game, a crash or a disconnect finds it when the lobby shows: the heist (map, difficulty, % looted, minutes, the crew), a
-- big lime REJOIN button and the window's X. REJOIN = back into it (the crew's running match, or the heist goes on from
-- the player's saved copy); X = never back into that heist. It stays until answered (no timer, no expiry).
--   * Server: ServerScriptService/RejoinOfferService, Remotes.RejoinOffer ("Ask" / "Yes" / "No"). The card exists only where
--     that remote is made (ReleaseFlags.RejoinPopup on, a lobby server).
--   * One of the game's windows (FolkStudUI kit, FolkStud = "lobby"): the pop, the blur, the HUD around hides, PLAY hides,
--     PromptGate holds the other popups while it is up (GateWindow), the phone fit and its text / tap floors. DisplayOrder
--     56: above the lobby windows, under the Daily (57), the notices (70) and the trip's cover (950).
--   * Gamepad B closes nothing here (the kit calls close with no offer): only the X itself drops the heist for good. The
--     gamepad focus starts on REJOIN (the kit puts the X last).
--   * It asks each time the lobby comes up (InLobby, WH_LobbyTop on, not on a pad) and hides when the lobby goes (a pad, the
--     trip's cover).
--   * (review 2026-12-20) PromptGate: it waits for a window already open (the Daily) to close, then claims the gate as the
--     visit's automatic window (Gate.claim: the gap after it, the phone's one card per visit). No jump sink (A's touch rule).
--   * (go-live audit 2026-12-20) "Shown" tells the server the card is on screen: its pad guard (a waiting heist keeps the
--     player off the pads until the card has shown) lets go, and a new heist then counts as X. Gamepad B puts the focus
--     back on REJOIN. A live offer of a solo heist says SOLO HEIST; a saved crew heist says it goes on solo.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ReleaseFlags = require(Shared:WaitForChild("ReleaseFlags")) :: any
if not ReleaseFlags.RejoinPopup then
	return
end
local remotes = ReplicatedStorage:WaitForChild("Remotes", math.huge)
local found = remotes:WaitForChild("RejoinOffer", 60)
if not found or not found:IsA("RemoteEvent") then
	return -- a crew's match server (no card there)
end
local remote = found :: RemoteEvent
local lobbyRemote = remotes:WaitForChild("Lobby", math.huge) :: RemoteEvent

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local Folk = require(ReplicatedStorage:WaitForChild("FolkStudUI")) :: any
local K, C = Folk.kit, Folk.COLOR
local Icons = ReplicatedStorage:WaitForChild("UiIcons")
local DC = require(Shared:WaitForChild("DifficultyConfig")) :: any
local Gate = require(Shared:WaitForChild("PromptGate")) :: any

local BLACK, WHITE = Color3.new(0, 0, 0), Color3.new(1, 1, 1)
local GOLD, LAV = Color3.fromHex("FFD84A"), Color3.fromHex("D6C8FF")
local DOT = " \u{00B7} "

----------------------------------------------------------------------------------------------------
-- the card: a kit window 600 x 320 on a 640 x 360 canvas (a Galaxy A16, 685 x 338, draws it at about 0.9)
----------------------------------------------------------------------------------------------------
local RW, RH = 640, 360
local WX, WY, WW, WH = 20, 20, 600, 320
local gui, s = K.screen(nil, "WH_RejoinOffer", RW, RH, nil, "lobby")
gui.Enabled = false -- before Folk.live: live shows an Enabled window at once
gui.DisplayOrder = 56
gui:SetAttribute("GateWindow", true)
K.new("TextButton", { Name = "FreeMouse", BackgroundTransparency = 1, Text = "", Size = UDim2.fromOffset(0, 0), Modal = true }, gui)
Folk.kitWindow(s, WX, WY, WW, WH, "Your heist is waiting", Icons:GetAttribute("vault"), nil, { titleSize = 34 })
local closeButton = s:FindFirstChild("Close")
if closeButton then
	closeButton:SetAttribute("Offer", "x") -- the X's click says "x"; gamepad B says nothing
end

-- left: the map's picture (the vault when the map has none)
local pic = K.rect(s, "Pic", 44, 104, 172, 212, 14, 3, Color3.fromHex("160628"))
K.ink(pic, 4)
local img = K.new("ImageLabel", { Name = "Map", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ScaleType = Enum.ScaleType.Crop, ZIndex = 3, Image = "" }, pic)
K.round(img, 12)
local vault = K.sticker(pic, "Vault", Icons:GetAttribute("vault"), 86, 106, 120, 4)

-- right: three lines (scaled down when long, never under 14 px on the screen) and REJOIN
local function line(name: string, cy: number, size: number, col: Color3): TextLabel
	local l = K.new("TextLabel", {
		Name = name, BackgroundTransparency = 1, FontFace = Folk.FONT, Text = "", RichText = true, TextScaled = true, TextColor3 = col,
		TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 6, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromOffset(236, cy),
		Size = UDim2.fromOffset(360, math.ceil(size * 1.25)),
	}, s)
	K.new("UITextSizeConstraint", { MaxTextSize = size, MinTextSize = 14 }, l)
	K.new("UIStroke", { Name = "UIStroke", Thickness = 3, Color = BLACK, LineJoinMode = Enum.LineJoinMode.Bevel }, l)
	return l
end
local headLine = line("Heist", 122, 34, WHITE)
local lootLine = line("Looted", 162, 26, GOLD)
local crewLine = line("Crew", 198, 22, LAV)
crewLine.Size = UDim2.fromOffset(360, 36) -- room for a second line (long names, long translations)
local go = K.button(s, "Rejoin", 236, 226, 360, 88, 16, C.btnLime, 5, { action = "rejoin", lip = 7, plain = true })
local goText = K.text(go, "Label", "REJOIN", 180, 40, 50, go.ZIndex + 2)

gui.Parent = playerGui

local function hexOf(c: any): string?
	if typeof(c) == "Color3" then
		return "#" .. c:ToHex()
	elseif type(c) == "string" and #c >= 6 then
		return "#" .. string.gsub(c, "#", "")
	end
	return nil
end

local function paint(o: { [string]: any })
	local map = if type(o.Map) == "string" then DC.MapById[o.Map] else nil
	local diff = if type(o.Diff) == "string" then DC.ById[o.Diff] else nil
	local mapName = if map and type(map.Name) == "string" then map.Name else "CASINO"
	local head = mapName
	if diff and type(diff.Name) == "string" then
		local col = hexOf(diff.Color)
		head = mapName .. DOT .. (if col then '<font color="' .. col .. '">' .. diff.Name .. "</font>" else diff.Name)
	end
	headLine.Text = head
	if type(o.Pct) == "number" then
		lootLine.Text = string.format("%d%% LOOTED", o.Pct) .. DOT .. string.format("%d MIN", tonumber(o.Mins) or 0)
	else
		lootLine.Text = "THE HEIST IS STILL RUNNING"
	end
	if o.Kind == "live" then
		crewLine.Text = if (tonumber(o.Crew) or 1) > 1 then "YOUR CREW IS STILL PLAYING" else "SOLO HEIST"
	elseif type(o.With) == "table" and #o.With > 0 then
		crewLine.Text = "YOU GO ON SOLO" .. DOT .. "CREW: " .. table.concat(o.With, ", ") -- (REJOIN continues a saved heist alone)
	elseif (tonumber(o.Crew) or 1) > 1 then
		crewLine.Text = "CREW HEIST"
	else
		crewLine.Text = "SOLO HEIST"
	end
	local image = if map and type(map.Image) == "string" then map.Image else ""
	img.Image = image
	if vault then
		vault.Visible = image == ""
	end
end

----------------------------------------------------------------------------------------------------
-- showing, the answers
----------------------------------------------------------------------------------------------------
local shown = false
local busy = false
local busyToken = 0
local release: (() -> ())? = nil -- PromptGate's claim while the card is up
local pending = false -- an offer waits for another window to close
local waitingWin = false
local tries = 0 -- Retry / Refused in a row: the next ask waits longer (2, 5, 10, 30, 60 s)
local BACKOFF = { 2, 5, 10, 30, 60 }
local lastOffer: { [string]: any }? = nil -- (fix review) an offer that came while the lobby was not up (a pad): shown when it comes back

local function backoff(): number
	tries += 1
	return BACKOFF[math.min(tries, #BACKOFF)]
end

local function windowBusy(): boolean
	local held = if type(Gate.held) == "function" then Gate.held() else nil
	return Gate.windowOpen() or held ~= nil
end

local function setBusy(on: boolean)
	busy = on
	busyToken += 1
	goText.Text = if on then "..." else "REJOIN"
end

local function lobbyShown(): boolean
	if player:GetAttribute("InLobby") ~= true or player:GetAttribute("PadName") ~= nil or player:GetAttribute("PadHold") ~= nil then
		return false
	end
	local top = playerGui:FindFirstChild("WH_LobbyTop")
	return top ~= nil and top:IsA("ScreenGui") and top.Enabled
end

local function hide()
	setBusy(false)
	pending = false
	if not shown then
		return
	end
	shown = false
	local r = release
	release = nil
	if r then
		r() -- the gap after an automatic window starts now
	end
	Folk.show(gui, false)
end

local function show(o: { [string]: any })
	paint(o)
	setBusy(false)
	if shown then
		return
	end
	pending = true
	if waitingWin then
		return
	end
	waitingWin = true
	task.spawn(function()
		-- never under or over another window (the Daily, a shop): it opens once that one has closed
		while pending and lobbyShown() and windowBusy() do
			task.wait(0.25)
		end
		waitingWin = false
		if pending and lobbyShown() and not shown then
			shown = true
			release = Gate.claim("rejoin")
			Folk.show(gui, true)
			-- (go-live audit; fix review: after a second on screen) the server's pad guard: the card has been seen
			task.delay(1, function()
				if shown and not busy then -- (verify 2) not while a REJOIN is out
					remote:FireServer("Shown")
				end
			end)
		end
		pending = false
	end)
end

local function askSoon(delay: number)
	task.delay(delay, function()
		if lobbyShown() and not shown then
			remote:FireServer("Ask")
		end
	end)
end

Folk.live(gui, {
	rejoin = function()
		if busy or not shown then
			return
		end
		setBusy(true)
		local token = busyToken
		remote:FireServer("Yes")
		task.delay(30, function() -- no answer: the button is free again (the X waits too: it never goes while REJOIN is out)
			if busy and busyToken == token then
				setBusy(false)
			end
		end)
	end,
	close = function(offer: any)
		if offer ~= "x" or busy then
			-- gamepad B (no offer): the heist is never dropped by accident; (go-live audit) the focus goes back to REJOIN
			if offer ~= "x" and shown then
				task.delay(0.1, function()
					if shown and gui.Enabled and GuiService.SelectedObject == nil and UserInputService.GamepadEnabled and go:IsA("GuiObject") and go.Selectable then
						GuiService.SelectedObject = go
					end
				end)
			end
			return
		end
		remote:FireServer("No")
		lastOffer = nil
		hide()
	end,
})

remote.OnClientEvent:Connect(function(kind: unknown, data: unknown)
	if kind == "Offer" and typeof(data) == "table" then
		tries = 0
		lastOffer = data :: any
		if lobbyShown() then
			show(data :: any)
		end
	elseif kind == "None" or kind == "Gone" or kind == "Closed" or kind == "Going" then
		tries = 0
		lastOffer = nil
		hide()
	elseif kind == "Retry" then
		-- (verify 2) the server holds no offer now (a failed read, a profile still loading): a card up would be a dead one
		lastOffer = nil
		hide()
		askSoon(math.max(5, backoff()))
	elseif kind == "Refused" then
		setBusy(false)
		if shown then
			remote:FireServer("Shown") -- (fix review) REJOIN reset "seen" on the server: the card is still up
		else
			askSoon(backoff()) -- the X could not be saved: the card comes back (later each time)
		end
	end
end)

lobbyRemote.OnClientEvent:Connect(function(kind: unknown)
	if kind == "DepartTeleport" or kind == "RejoinTeleport" or kind == "Depart" then
		hide()
	end
end)

-- the lobby coming up asks; the lobby going (a pad, the trip's cover) hides the card
local was = false
task.spawn(function()
	while true do
		task.wait(0.25)
		local now = lobbyShown()
		if now and not was then
			if lastOffer and not shown then
				show(lastOffer :: any) -- (fix review) at once; the ask below refreshes it
				task.delay(0.5, function() -- (verify 2) the refresh goes out even though the card is up
					if lobbyShown() then
						remote:FireServer("Ask")
					end
				end)
			else
				askSoon(0.5)
			end
		elseif was and not now then
			hide()
		end
		was = now
	end
end)
