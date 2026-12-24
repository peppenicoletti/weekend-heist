--!strict
-- GameSettings (Agent B, 2026-11-18, record B-2026-11-18-ingame-settings): the in-game SETTINGS button and window.
-- User 2026-11-18: "aggiungi un tasto per le impostazioni in game e all'interno di quello metti return to lobby". It
-- replaces the small LOBBY button of record B-2026-11-18-lobby-button-results (this script was LobbyButton).
--   * The button: a small gear at the top left, in the Roblox top bar's free space (GuiService.TopbarInset), right of
--     Roblox's own buttons; the screen's top left when there is no top bar. Since 2026-11-20 (Agent A, record
--     A-2026-11-20-game-rail-shop-button; user: "fai l icona delle impostazioni accanto a quella degli upgrade e fallo nel
--     suo stile") that gear stays hidden: the SETTINGS tile of the game's right block (StarterGui/UpgradeRail, beside
--     UPGRADES) opens the window, through Device's action bus ("SettingsTile"; "SettingsClose" closes it).
--   * When: while the player is in the heist (attribute InGame), also when out and spectating. Hidden in the menu and the
--     lobby (InMenu; the lobby has its own SETTINGS tile), in cutscenes and the victory (InCutscene) and on the GAME OVER
--     screen, which have their own buttons.
--   * The window: a copy of the lobby's Settings window (StarterGui/WH_LobbySettings, FolkStudUI), made here. Effects
--     volume, music volume and reduce effects (Shared/Menu/MenuSettings, the same settings as in the menu and the lobby);
--     in place of "Skip the vault intro" (it only matters at the start) a RETURN TO LOBBY row. A Modal button frees the
--     mouse while it is open.
--   * RETURN TO LOBBY asks first (LEAVE / STAY). LEAVE sends EventAction "Lobby": the server (LifeSystem.ToLobby) teleports
--     this player alone to another server, straight into its lobby. Gems are saved; this game's tokens, tools and bag stay
--     here.
--   * RETURN TO SPAWN (A-match, 2026-11-25, record A-2026-11-25-match-flow): a row above RETURN TO LOBBY, GO sends
--     Remotes.ReturnToSpawn "Go" (server: MatchService); a 3 s cooldown with no countdown shown; the window closes on "Done".
--   * PAUSE / ABANDON (Agent A, 2026-11-30, record A-2026-11-30-quit-points-data-safety, heist save slots; approved mockup
--     slots-mockups/t4): while this heist is saved in one of the player's slots (attribute SaveSlot, set by
--     Systems/HeistSave) the RETURN TO LOBBY row reads PAUSE AND GO TO THE LOBBY (the same trip, EventAction "Lobby": the
--     heist stays in its slot and goes on from a pad) and a red ABANDON THIS HEIST row sits under it (EventAction
--     "Abandon": the server empties the slot, then the same trip). Both ask first. No SaveSlot: the rows of before.
--   * In first person the mouse is locked: free it first (the HUD's MOUSE tile, V) to click the gear. Touch taps it.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Feedback = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Feedback")) -- (Agent A, 2026-11-22, feedback cues)
local StarterGui = game:GetService("StarterGui")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local Folk = require(ReplicatedStorage:WaitForChild("FolkStudUI")) :: any
local MenuSettings = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Menu"):WaitForChild("MenuSettings")) :: any
local Device = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Device")) :: any -- (B, 2026-12-01, mobile UI audit G1) the window's compact layout

local FONT = Font.fromEnum(Enum.Font.FredokaOne)
local STUD = "rbxassetid://3014551673"
local hex = Color3.fromHex
local WHITE, BLACK = Color3.new(1, 1, 1), Color3.new(0, 0, 0)
local PURPLE = { hex("C830FF"), hex("9312E4") } -- the lobby's SETTINGS tile (FolkStudUI hudPurple)
local RED = { hex("FF7A6A"), hex("E3292B") } -- (2026-11-22, UI quality pass: the kit's button colours)
local LIME = { hex("A6F25A"), hex("58C21F") }
local BLUE = { hex("6FD0FF"), hex("1E9BFF") } -- (A, 2026-11-30, heist save slots) PAUSE

local function new(class: string, props: { [string]: any }, parent: Instance?): any
	local o = Instance.new(class)
	for k, v in props do
		(o :: any)[k] = v
	end
	if o:IsA("GuiObject") then
		o.BorderSizePixel = 0
	end
	o.Parent = parent
	return o
end
local function text(parent: Instance, name: string, str: string, size: number, props: { [string]: any }?): TextLabel
	local l = new("TextLabel", { Name = name, BackgroundTransparency = 1, FontFace = FONT, Text = str, TextColor3 = WHITE, TextScaled = true, Size = UDim2.fromScale(1, 1) }, parent)
	new("UITextSizeConstraint", { MaxTextSize = size }, l)
	new("UIStroke", { Thickness = if size >= 28 then 3.4 else 2.4, Color = BLACK, LineJoinMode = Enum.LineJoinMode.Bevel }, l)
	if props then
		for k, v in props do
			(l :: any)[k] = v
		end
	end
	return l
end
local function painted(o: GuiObject, pal: { Color3 }, radius: number, stroke: number)
	o.BackgroundColor3 = WHITE
	new("UIGradient", { Rotation = 90, Color = ColorSequence.new(pal[1], pal[2]) }, o)
	new("UICorner", { CornerRadius = UDim.new(0, radius) }, o)
	new("UIStroke", { Thickness = stroke, Color = BLACK, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, o)
end
-- the effects volume is heard at its new level right after +/- (Agent A, 2026-11-22)
local function previewVolume(key: any)
	if key == "EffectsVolume" then
		task.delay(0.06, function()
			Feedback.play("Good")
		end)
	end
end
local function popOnHover(b: GuiButton, icon: GuiObject?)
	local s = new("UIScale", { Name = "Pop" }, b)
	b.MouseEnter:Connect(function()
		TweenService:Create(s, TweenInfo.new(0.12, Enum.EasingStyle.Back), { Scale = 1.08 }):Play()
		if icon then
			TweenService:Create(icon, TweenInfo.new(0.2, Enum.EasingStyle.Back), { Rotation = 45 }):Play()
		end
	end)
	-- a press squeezes it (Agent A, 2026-11-22: LEAVE / STAY had no press feedback)
	b.MouseButton1Down:Connect(function()
		TweenService:Create(s, TweenInfo.new(0.07, Enum.EasingStyle.Quad), { Scale = 0.92 }):Play()
	end)
	b.MouseButton1Up:Connect(function()
		TweenService:Create(s, TweenInfo.new(0.2, Enum.EasingStyle.Back), { Scale = 1.08 }):Play()
	end)
	b.MouseLeave:Connect(function()
		TweenService:Create(s, TweenInfo.new(0.12), { Scale = 1 }):Play()
		if icon then
			TweenService:Create(icon, TweenInfo.new(0.2), { Rotation = 0 }):Play()
		end
	end)
end

local gui = new("ScreenGui", { Name = "WH_GameSettingsButton", ResetOnSpawn = false, IgnoreGuiInset = true, ScreenInsets = Enum.ScreenInsets.None, DisplayOrder = 8, Enabled = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, playerGui)

-- the small gear button
local gearIcon = "rbxassetid://139388274836764" -- ReplicatedStorage.UiIcons gear (the lobby's SETTINGS tile)
local icons = ReplicatedStorage:FindFirstChild("UiIcons")
if icons and typeof(icons:GetAttribute("gear")) == "string" then
	gearIcon = icons:GetAttribute("gear")
end
local button = new("TextButton", { Name = "Settings", Text = "", AutoButtonColor = true, AnchorPoint = Vector2.new(0, 0.5), Size = UDim2.fromOffset(40, 40), ZIndex = 2 }, gui)
painted(button, PURPLE, 10, 3)
local gear = new("ImageLabel", { Name = "Gear", BackgroundTransparency = 1, Image = gearIcon, ScaleType = Enum.ScaleType.Fit, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.78, 0.78), ZIndex = 3 }, button)
popOnHover(button, gear)

-- (Agent A, 2026-11-19, every device) The gear lives in a screen of its own that Roblox insets to the top bar's free
-- part (ScreenInsets.TopbarSafeInsets). Placed by hand from GuiService.TopbarInset on a full screen, it landed on
-- Roblox's own buttons, half off the top, on a phone with a notch (seen in Studio's iPhone emulation).
local barGui = new("ScreenGui", { Name = "WH_GameSettingsBar", ResetOnSpawn = false, ScreenInsets = Enum.ScreenInsets.TopbarSafeInsets, DisplayOrder = 8, Enabled = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, nil)
button.Parent = barGui
local function place()
	local h = barGui.AbsoluteSize.Y
	local bh = if h >= 24 then math.clamp(h - 14, 30, 42) else 40
	button.Size = UDim2.fromOffset(bh, bh)
	button.AnchorPoint = Vector2.new(0, 0.5)
	button.Position = UDim2.new(0, 6, 0.5, 0)
end
place()
barGui:GetPropertyChangedSignal("AbsoluteSize"):Connect(place)
-- the gear stays hidden (2026-11-20): the right block's SETTINGS tile replaces it
barGui.Enabled = false
barGui.Parent = player:WaitForChild("PlayerGui")

-- the LEAVE / STAY confirmation (the results screen's look, small)
local shade = new("Frame", { Name = "Confirm", BackgroundColor3 = BLACK, BackgroundTransparency = 0.45, Size = UDim2.fromScale(1, 1), Visible = false, ZIndex = 10 }, gui)
new("TextButton", { Name = "FreeMouse", BackgroundTransparency = 1, Text = "", Size = UDim2.fromOffset(0, 0), Modal = true, ZIndex = 10 }, shade)
local holder = new("Frame", { Name = "Holder", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(460, 250), ZIndex = 10 }, shade)
local fit = new("UIScale", { Name = "Fit" }, holder)
local panel = new("Frame", { Name = "Panel", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 1), ZIndex = 11 }, holder)
painted(panel, { hex("2A1036"), hex("12061A") }, 22, 5)
-- (no stud layer: user 2026-11-21, record A-2026-11-21-ui-no-studs)
local pop = new("UIScale", { Name = "Pop" }, panel)
local confirmTitle = text(panel, "Title", "LEAVE THE HEIST?", 38, { TextColor3 = hex("FFE600"), Size = UDim2.new(1, -40, 0, 50), Position = UDim2.fromOffset(20, 16), ZIndex = 12 })
local NOTE = if (require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ReleaseFlags")) :: any).RackV2 then "YOUR GEMS ARE SAVED. TOKENS AND TOOLS STAY HERE." -- (B, 2026-12-18, RackV2)
	else "YOUR GEMS ARE SAVED. TOKENS, TOOLS AND BAG STAY HERE."
local note = text(panel, "Text", NOTE, 20, { TextWrapped = true, Size = UDim2.new(1, -48, 0, 66), Position = UDim2.fromOffset(24, 72), ZIndex = 12 })
-- (A, 2026-12-22, record A-2026-12-22-social-popups; user: "torna domani metti anche nella scritta quando premi esc per uscire";
-- mockup approved) LEAVE only: the next daily gift under the note, in a panel 40 px taller
local NextGift = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("NextGift")) :: any
local giftLine = text(panel, "NextGift", "", 21, { TextColor3 = hex("FFD84A"), Size = UDim2.new(1, -40, 0, 32), Position = UDim2.fromOffset(20, 141), ZIndex = 12, Visible = false })
local panelH = 250
local function dialogButton(name: string, label: string, x: number, pal: { Color3 }): (TextButton, TextLabel)
	local b = new("TextButton", { Name = name, Text = "", AutoButtonColor = true, AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, x, 1, -20), Size = UDim2.fromOffset(190, 58), ZIndex = 12 }, panel)
	painted(b, pal, 16, 4)
	local t = text(b, "T", label, 28, { Size = UDim2.new(1, -16, 1, -18), Position = UDim2.fromOffset(8, 9), ZIndex = 13 })
	popOnHover(b)
	b.Activated:Connect(function()
		Feedback.play("Click") -- (Agent A, 2026-11-22)
	end)
	return b, t
end
local leave, leaveText = dialogButton("Leave", "LEAVE", -105, RED)
local stay = dialogButton("Stay", "STAY", 105, LIME)

local function fitNow()
	local cam = workspace.CurrentCamera
	if cam then
		local v = cam.ViewportSize
		fit.Scale = math.clamp(math.min((v.X - 24) / 460, (v.Y - 24) / panelH), 0.4, 1)
	end
end

-- (A, 2026-11-30, heist save slots) what the question asks: "leave" (as before: the heist is not saved), "pause" (it is
-- saved in a slot: attribute SaveSlot) or "abandon" (the saved heist ends for this player and its slot is emptied)
local CONFIRM: { [string]: { [string]: any } } = {
	leave = { Title = "LEAVE THE HEIST?", Note = NOTE, Word = "LEAVE", Busy = "LEAVING...", Pal = RED, Send = "Lobby" },
	pause = { Title = "PAUSE THE HEIST?", Note = "IT IS SAVED IN SLOT %d: CONTINUE IT ANY TIME FROM A PAD IN THE LOBBY.", Word = "PAUSE", Busy = "SAVING...", Pal = BLUE, Send = "Lobby" },
	abandon = { Title = "ABANDON THIS HEIST?", Note = if (require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ReleaseFlags")) :: any).RackV2 then "IT ENDS FOR GOOD AND SLOT %d IS FREED. TOKENS AND TOOLS ARE LOST. YOUR GEMS ARE KEPT." else "IT ENDS FOR GOOD AND SLOT %d IS FREED. TOKENS, TOOLS AND BAG ARE LOST. YOUR GEMS ARE KEPT.", Word = "ABANDON", Busy = "LEAVING...", Pal = RED, Send = "Abandon" }, -- (B, 2026-12-18, RackV2)
}
local confirmMode = "leave"
local leaveGradient = leave:FindFirstChildOfClass("UIGradient")
local leaving = false
-- (A, 2026-12-16, record A-2026-12-16-fix-mechanics, CU-4) a LEAVE with no answer (a late teleport give-up, a throttled press)
-- no longer holds the confirm: STAY works until this client's teleport has started, and LEAVE resets after LEAVE_TIMEOUT s
local LEAVE_TIMEOUT = 25
local leaveTry = 0
local teleporting = false
player.OnTeleport:Connect(function(state: Enum.TeleportState)
	teleporting = state == Enum.TeleportState.Started or state == Enum.TeleportState.WaitingForServer
		or state == Enum.TeleportState.InProgress
end)
local function openConfirm(on: boolean, mode: string?)
	if on then
		-- (B, 2026-12-19, phone UI) not opened while the REVIVE card is up either (setWindow's rule): the no-window fallback (the
		-- gear, the D-pad, the SETTINGS tile) put the dialog under the card too
		if player:GetAttribute("ReviveCard") == true then
			return
		end
		local slot = player:GetAttribute("SaveSlot")
		local saved = typeof(slot) == "number"
		confirmMode = if not saved then "leave" elseif mode == "abandon" then "abandon" else "pause"
		local c = CONFIRM[confirmMode]
		giftLine.Visible = confirmMode == "leave" -- (A, 2026-12-22)
		giftLine.Text = "\u{1F381} " .. NextGift.line(player)
		panelH = if giftLine.Visible then 290 else 250
		holder.Size = UDim2.fromOffset(460, panelH)
		fitNow()
		leaving = false
		leaveText.Text = c.Word
		note.Text = if saved then string.format(c.Note, slot :: any) else c.Note
		confirmTitle.Text = c.Title
		if leaveGradient then
			leaveGradient.Color = ColorSequence.new(c.Pal[1], c.Pal[2])
		end
		shade.Visible = true
		pop.Scale = 0.6
		TweenService:Create(pop, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		-- (B, 2026-12-19, readiness 4 / UI-S13) a gamepad starts on STAY (the safe answer)
		if Device.input() == "gamepad" then
			GuiService.SelectedObject = stay
		end
	elseif not leaving or not teleporting then
		if leaving then
			leaving = false
			leaveText.Text = CONFIRM[confirmMode].Word
		end
		shade.Visible = false
		local sel = GuiService.SelectedObject -- (B, 2026-12-19, readiness 4) the focus goes with the dialog
		if sel and sel:IsDescendantOf(shade) then
			GuiService.SelectedObject = nil
		end
	end
end
stay.Activated:Connect(function()
	openConfirm(false)
end)

-- the settings window: a copy of the lobby's (same look), RETURN TO LOBBY in place of the intro switch
local window: ScreenGui? = nil
local SPAWN_COOLDOWN = 3 -- s between two RETURN TO SPAWN presses (A-match, 2026-11-25; the same on the server)
local lastSpawnAsk = -math.huge
local function setWindow(on: boolean)
	local w = window
	-- (B, 2026-12-19, phone UI) not opened while the REVIVE card is up (ReviveClient's local attribute ReviveCard): any input
	-- (the SETTINGS tile, P, the D-pad) put it under the card (DisplayOrder 45 under 70), as HUD's upgradesBlocked keeps
	-- UPGRADES shut
	if on and player:GetAttribute("ReviveCard") == true then
		return
	end
	if w and w.Enabled ~= on then
		Folk.show(w, on)
	elseif w and not on then
		-- (B, 2026-12-19, phone UI) already off (a cutscene turned it off with the HUD): the close still counts a turn in
		-- FolkStudUI.show's ShowTurn, so EventCutscenes.showHud does not bring it back (FurnaceUpgrade.closeWindow's rule)
		w:SetAttribute("ShowTurn", (tonumber(w:GetAttribute("ShowTurn")) or 0) + 1)
	end
end
do
	local src = StarterGui:WaitForChild("WH_LobbySettings", 15)
	if src and src:IsA("ScreenGui") then
		local w = src:Clone()
		w.Name = "WH_GameSettings"
		w.Enabled = false
		w.ResetOnSpawn = false
		w.DisplayOrder = 45
		w:SetAttribute("Source", "Agent B, 2026-11-18 (record B-2026-11-18-ingame-settings): a run-time copy of WH_LobbySettings, made by StarterPlayerScripts/GameSettings")
		local stage = (w :: any).Root.Stage
		local row = stage:FindFirstChild("RowSkipIntro")
		if row then
			row.Name = "RowLobby"
			local sh = stage:FindFirstChild("RowSkipIntroShadow")
			if sh then
				sh.Name = "RowLobbyShadow"
			end
			for _, n in { "Label", "LabelDrop" } do
				local l = row:FindFirstChild(n)
				if l and l:IsA("TextLabel") then
					l.Text = "RETURN TO LOBBY"
				end
			end
			local on = row:FindFirstChild("On")
			if on then
				on:Destroy()
			end
			local off = row:FindFirstChild("Off")
			if off and off:IsA("GuiObject") then
				off.Name = "Lobby"
				off.Visible = true
				off:SetAttribute("Action", "lobby")
				off:SetAttribute("Offer", nil)
				-- (2026-11-22, UI quality pass) a red LEAVE button (danger), not the grey switch it was copied from
				local knob = off:FindFirstChild("Knob")
				if knob then
					knob:Destroy()
				end
				off.BackgroundColor3 = hex("6E0B0B")
				local face = off:FindFirstChild("Face")
				local fg = face and face:FindFirstChildOfClass("UIGradient")
				if fg then
					fg.Color = ColorSequence.new(RED[1], RED[2])
				end
				for _, c in { off, face } do
					local uc = c and c:FindFirstChildOfClass("UICorner")
					if uc then
						uc.CornerRadius = UDim.new(0, 11)
					end
				end
				for _, d in off:GetDescendants() do
					if d:IsA("TextLabel") and d.Text == "OFF" then
						d.Text = "LEAVE"
						d.Position = UDim2.fromOffset(59, 21)
					end
				end
			end
		end
		-- (A-match, 2026-11-25, record A-2026-11-25-match-flow; approved mockup match-flow/02; user: "un timer massimo di 3
		-- secondi basti, ma non farlo visibile il timer") a RETURN TO SPAWN row above RETURN TO LOBBY, with a lime GO button
		-- (action "spawn"): Remotes.ReturnToSpawn "Go"; the server checks it and moves the character to the spawn between the
		-- burn machine and the money mountain, facing the mountain. This window only shows in the heist. The window grows by
		-- one row. A press less than SPAWN_COOLDOWN s after the last one does nothing (no countdown is shown).
		local lobbyRow = stage:FindFirstChild("RowLobby")
		local lobbyShadow = stage:FindFirstChild("RowLobbyShadow")
		if lobbyRow and lobbyRow:IsA("GuiObject") then
			local STEP = 90 -- one row (78) and its gap
			local spawnRow = lobbyRow:Clone()
			spawnRow.Name = "RowSpawn"
			for _, n in { "Label", "LabelDrop" } do
				local l = spawnRow:FindFirstChild(n)
				if l and l:IsA("TextLabel") then
					l.Text = "RETURN TO SPAWN"
				end
			end
			local go = spawnRow:FindFirstChild("Lobby")
			if go and go:IsA("GuiObject") then
				go.Name = "Spawn"
				go:SetAttribute("Action", "spawn")
				go.BackgroundColor3 = hex("2F6B0E")
				local face = go:FindFirstChild("Face")
				local fg = face and face:FindFirstChildOfClass("UIGradient")
				if fg then
					fg.Color = ColorSequence.new(LIME[1], LIME[2])
				end
				for _, d in go:GetDescendants() do
					if d:IsA("TextLabel") and d.Text == "LEAVE" then
						d.Text = "GO"
					end
				end
			end
			if lobbyShadow and lobbyShadow:IsA("GuiObject") then
				local spawnShadow = lobbyShadow:Clone()
				spawnShadow.Name = "RowSpawnShadow"
				spawnShadow.Parent = stage
				lobbyShadow.Position += UDim2.fromOffset(0, STEP)
			end
			lobbyRow.Position += UDim2.fromOffset(0, STEP)
			spawnRow.Parent = stage
			for _, n in { "Window", "WindowShadow" } do
				local f = stage:FindFirstChild(n)
				if f and f:IsA("GuiObject") then
					f.Size += UDim2.fromOffset(0, STEP)
				end
			end
			local root = (w :: any).Root
			if root and root:IsA("GuiObject") then
				root.Size += UDim2.fromOffset(0, STEP)
			end
		end
		-- (B, 2026-12-01, mobile UI audit G1) the rows' contents are placed from the row's centre (y = 0.5 + offset from 39, the
		-- middle of a 78 px row), so applyLayout below can make the rows shorter on a phone without moving what is inside
		local needBase = w:GetAttribute("NeedH")
		for _, n in { "RowEffectsVolume", "RowMusicVolume", "RowGraphics", "RowReduceEffects", "RowSpawn", "RowLobby" } do
			local r = stage:FindFirstChild(n)
			if r then
				for _, c in r:GetChildren() do
					if c:IsA("GuiObject") and c.Position.Y.Scale == 0 then
						c.Position = UDim2.new(c.Position.X.Scale, c.Position.X.Offset, 0.5, c.Position.Y.Offset - 39)
					end
				end
			end
		end
		-- (A, 2026-11-30, record A-2026-11-30-quit-points-data-safety, heist save slots; approved mockup slots-mockups/t4)
		-- While this heist is saved in one of the player's slots (attribute SaveSlot) the RETURN TO LOBBY row reads PAUSE and a
		-- red ABANDON row sits under it; the window grows by that row. No SaveSlot: the rows of before.
		do
			local pauseRow = stage:FindFirstChild("RowLobby")
			local pauseShadow = stage:FindFirstChild("RowLobbyShadow")
			if pauseRow and pauseRow:IsA("GuiObject") then
				local STEP = 90
				local function subLine(row: Instance, str: string, color: Color3): TextLabel
					local l = new("TextLabel", { Name = "Sub", BackgroundTransparency = 1, FontFace = FONT, Text = str, TextColor3 = color, TextSize = 14, TextXAlignment = Enum.TextXAlignment.Left, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 22, 0.5, 16), Size = UDim2.fromOffset(480, 18), ZIndex = 4, Visible = false }, row) -- (B, 2026-12-01, mobile UI audit G1) 0.5 + 16 = the old y 55 in a 78 px row, now about the row's centre so a shorter row keeps it
					new("UIStroke", { Thickness = 2, Color = BLACK, LineJoinMode = Enum.LineJoinMode.Bevel }, l)
					return l
				end
				local function paintButton(b: Instance?, lip: Color3, pal: { Color3 }, word: string, size: number)
					if b and b:IsA("GuiObject") then
						b.BackgroundColor3 = lip
						local face = b:FindFirstChild("Face")
						local fg = face and face:FindFirstChildOfClass("UIGradient")
						if fg then
							fg.Color = ColorSequence.new(pal[1], pal[2])
						end
						for _, d in b:GetDescendants() do
							if d:IsA("TextLabel") then
								d.Text = word
								d.TextSize = size
							end
						end
					end
				end
				local abandonRow = pauseRow:Clone()
				abandonRow.Name = "RowAbandon"
				abandonRow.Position += UDim2.fromOffset(0, STEP)
				abandonRow.Visible = false
				local abandonButton = abandonRow:FindFirstChild("Lobby")
				if abandonButton then
					abandonButton.Name = "Abandon"
					abandonButton:SetAttribute("Action", "abandon")
					paintButton(abandonButton, hex("6E0B0B"), RED, "ABANDON", 18)
				end
				local abandonShadow: GuiObject? = nil
				if pauseShadow and pauseShadow:IsA("GuiObject") then
					local sh = pauseShadow:Clone()
					sh.Name = "RowAbandonShadow"
					sh.Position += UDim2.fromOffset(0, STEP)
					sh.Visible = false
					sh.Parent = stage
					abandonShadow = sh
				end
				-- a row's title sits higher when a second line shows under it
				local titles: { [TextLabel]: UDim2 } = {}
				for _, row in { pauseRow, abandonRow } do
					for _, n in { "Label", "LabelDrop" } do
						local l = row:FindFirstChild(n)
						if l and l:IsA("TextLabel") then
							titles[l] = l.Position
							if row == abandonRow then
								l.Text = "ABANDON THIS HEIST"
							end
						end
					end
				end
				local pauseSub = subLine(pauseRow, "", hex("A6F25A"))
				subLine(abandonRow, "ENDS IT FOR GOOD AND FREES THE SLOT. GEMS ARE KEPT", hex("FF9D90")).Visible = true
				abandonRow.Parent = stage
				local grown: { [GuiObject]: UDim2 } = {}
				for _, n in { "Window", "WindowShadow" } do
					local f = stage:FindFirstChild(n)
					if f and f:IsA("GuiObject") then
						grown[f] = f.Size
					end
				end
				local rootFrame = (w :: any).Root
				if rootFrame and rootFrame:IsA("GuiObject") then
					grown[rootFrame] = rootFrame.Size
				end
				local pauseButton = pauseRow:FindFirstChild("Lobby")
				-- the kit fits the window to the screen from NeedH (and fits it again when NeedH changes): the taller window says so
				local needBefore = w:GetAttribute("NeedH")
				local function paintSave()
					local slot = player:GetAttribute("SaveSlot")
					local saved = typeof(slot) == "number"
					for l, at in titles do
						l.Position = if saved or l.Parent == abandonRow then at - UDim2.fromOffset(0, 11) else at
						if l.Parent == pauseRow then
							l.Text = if saved then "PAUSE AND GO TO THE LOBBY" else "RETURN TO LOBBY"
						end
					end
					pauseSub.Visible = saved
					if saved then
						pauseSub.Text = string.format("SAVED IN SLOT %d: CONTINUE ANY TIME", slot :: any)
					end
					paintButton(pauseButton, if saved then hex("0C4F96") else hex("6E0B0B"), if saved then BLUE else RED, if saved then "PAUSE" else "LEAVE", 22)
					abandonRow.Visible = saved
					if abandonShadow then
						abandonShadow.Visible = saved
					end
					for f, size in grown do
						f.Size = if saved then size + UDim2.fromOffset(0, STEP) else size
					end
					if typeof(needBefore) == "number" then
						w:SetAttribute("NeedH", if saved then needBefore + STEP + 24 else needBefore)
					end
				end
				paintSave()
				player:GetAttributeChangedSignal("SaveSlot"):Connect(paintSave)
			end
		end
		-- (B, 2026-12-01, mobile UI audit G1) on a small screen (Device.compact) the rows are 56 px tall at a 64 px step (were 78 / 90)
		-- and the window is shorter by that much: 518 design px tall with 6 rows (582 with the PAUSE / ABANDON rows) instead of 682
		-- (772 / 886), so the kit scales it to about 0.65 on a 338 px screen instead of 0.49 and the buttons and text draw bigger.
		-- The row's sub line goes to 16 so it draws 10 px. Taken back (and the old sizes kept) on a big screen.
		do
			local ORDER = { "RowEffectsVolume", "RowMusicVolume", "RowGraphics", "RowReduceEffects", "RowSpawn", "RowLobby", "RowAbandon" }
			local laidCompact = false
			local function setY(f: Instance?, y: number, h: number)
				if f and f:IsA("GuiObject") then
					f.Size = UDim2.new(f.Size.X.Scale, f.Size.X.Offset, 0, h)
					f.Position = UDim2.new(f.Position.X.Scale, f.Position.X.Offset, 0, y)
				end
			end
			local function applyLayout()
				local compact = Device.compact()
				if not compact and not laidCompact then
					return -- the layout of before is untouched
				end
				laidCompact = compact
				local saved = typeof(player:GetAttribute("SaveSlot")) == "number"
				local rowH, pitch, top0 = if compact then 56 else 78, if compact then 64 else 90, if compact then 100 else 108
				local n = 0
				for _, name in ORDER do
					local row = stage:FindFirstChild(name)
					if row and row:IsA("GuiObject") and (name ~= "RowAbandon" or saved) then
						local y = top0 + pitch * n
						n += 1
						setY(row, y, rowH)
						setY(stage:FindFirstChild(name .. "Shadow"), y + 6, rowH)
						local sub = row:FindFirstChild("Sub")
						if sub and sub:IsA("TextLabel") then
							sub.TextSize = if compact then 16 else 14
						end
					end
				end
				local winH = if compact then (top0 + pitch * (n - 1) + rowH + 22) - 20 else 102 + 90 * n
				for _, fname in { "Window", "WindowShadow" } do
					local f = stage:FindFirstChild(fname)
					if f and f:IsA("GuiObject") then
						f.Size = UDim2.new(f.Size.X.Scale, f.Size.X.Offset, 0, winH)
					end
				end
				local rootFrame = (w :: any).Root
				if rootFrame and rootFrame:IsA("GuiObject") then
					rootFrame.Size = UDim2.new(rootFrame.Size.X.Scale, rootFrame.Size.X.Offset, 0, winH + 40)
					if typeof(needBase) == "number" then
						w:SetAttribute("NeedH", if compact then winH + 40 else needBase + (if saved then 90 + 24 else 0))
					end
				end
			end
			applyLayout()
			player:GetAttributeChangedSignal("SaveSlot"):Connect(applyLayout) -- (after paintSave's own handler)
			Device.Changed:Connect(applyLayout)
		end
		new("TextButton", { Name = "FreeMouse", BackgroundTransparency = 1, Text = "", Size = UDim2.fromOffset(0, 0), Modal = true }, w)
		w.Parent = playerGui
		window = w
		Folk.live(w, {
			minus = function(key: any)
				MenuSettings.Set(key, MenuSettings.Get(key) - 1)
				previewVolume(key)
			end,
			plus = function(key: any)
				MenuSettings.Set(key, MenuSettings.Get(key) + 1)
				previewVolume(key)
			end,
			toggle = function(key: any)
				MenuSettings.Set(key, not MenuSettings.Get(key))
			end,
			lobby = function()
				setWindow(false)
				openConfirm(true)
			end,
			abandon = function() -- (A, 2026-11-30, heist save slots) the red ABANDON row: it asks first
				setWindow(false)
				openConfirm(true, "abandon")
			end,
			spawn = function() -- (A-match, 2026-11-25) RETURN TO SPAWN
				local now = os.clock()
				if now - lastSpawnAsk < SPAWN_COOLDOWN then
					return -- quietly nothing (user: no visible timer); the server keeps the same cooldown
				end
				lastSpawnAsk = now
				local r = ReplicatedStorage:FindFirstChild("Remotes")
				local rts = r and r:FindFirstChild("ReturnToSpawn")
				if rts and rts:IsA("RemoteEvent") then
					rts:FireServer("Go")
				end
			end,
		})
		-- the server moved the character: close the window so the player sees where they are
		task.spawn(function()
			local rts = ReplicatedStorage:WaitForChild("Remotes", math.huge):WaitForChild("ReturnToSpawn", 30)
			if rts and rts:IsA("RemoteEvent") then
				rts.OnClientEvent:Connect(function(kind: unknown)
					if kind == "Done" then
						setWindow(false)
					end
				end)
			end
		end)
		local function refresh()
			for _, key in { "EffectsVolume", "MusicVolume" } do
				local r = stage:FindFirstChild("Row" .. key)
				local value = r and r:FindFirstChild("Value")
				if value and value:IsA("TextLabel") then
					value.Text = tostring(MenuSettings.Get(key))
				end
				Folk.setPips(r and r:FindFirstChild("Pips"), MenuSettings.Get(key)) -- (2026-11-22) the kit window's pips
			end
			local r = stage:FindFirstChild("RowReduceEffects")
			local on, off = r and r:FindFirstChild("On"), r and r:FindFirstChild("Off")
			if on and off and on:IsA("GuiObject") and off:IsA("GuiObject") then
				local v = MenuSettings.Get("ReduceEffects") == true
				on.Visible = v
				off.Visible = not v
			end
		end
		refresh()
		MenuSettings.Changed:Connect(refresh)
	else
		warn("GameSettings: StarterGui/WH_LobbySettings is missing: the settings window is not available")
	end
end

button.Activated:Connect(function()
	if shade.Visible then
		return
	end
	local w = window
	if w then
		setWindow(not w.Enabled)
	else
		openConfirm(true) -- no window: the gear still offers the way back
	end
end)
-- Gamepad (Agent A, 2026-11-19, every device; Shared/Device.Binds): D-pad down opens and closes the settings, B backs out
local DeviceRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Device"))
local lastPadToggle = -math.huge -- (B, 2026-12-19, readiness 4) the last D-pad SETTINGS toggle (os.clock)
UserInputService.InputBegan:Connect(function(input, processed)
	if input.KeyCode == Enum.KeyCode.Escape and shade.Visible then
		openConfirm(false)
		return
	end
	if DeviceRules.input() ~= "gamepad" or not gui.Enabled then
		return
	end
	local w = window
	if DeviceRules.isKey("Back", input.KeyCode) and input.KeyCode ~= Enum.KeyCode.Escape then
		if shade.Visible then
			openConfirm(false)
		elseif w and w.Enabled then
			setWindow(false)
		end
	elseif DeviceRules.isKey("Settings", input.KeyCode) and not shade.Visible then
		-- (B, 2026-12-19, readiness 4) one toggle per 0.35 s (one D-pad down opened it and shut it 0.12 s later), and while it
		-- is open a press the UI navigation took (processed: the selection moving down the rows) does not close it; B and the
		-- SETTINGS tile still do. Opening does not look at processed, as before.
		local now = os.clock()
		if now - lastPadToggle < 0.35 or (processed and w ~= nil and w.Enabled) then
			return
		end
		lastPadToggle = now
		if w then
			setWindow(not w.Enabled)
		else
			openConfirm(true)
		end
	end
end)

-- the right block's SETTINGS tile (HUD fires "SettingsTile"); the shop or the upgrade window opening closes this one
DeviceRules.on("SettingsTile", function(down: boolean)
	if not down or not gui.Enabled or shade.Visible then
		return
	end
	local w = window
	if w then
		setWindow(not w.Enabled)
	else
		openConfirm(true)
	end
end)
DeviceRules.on("SettingsClose", function(down: boolean)
	if down then
		setWindow(false)
	end
end)

local remotes = ReplicatedStorage:WaitForChild("Remotes", math.huge)
local action = remotes:WaitForChild("EventAction") :: RemoteEvent
local fx = remotes:WaitForChild("EventFx") :: RemoteEvent
leave.Activated:Connect(function()
	if leaving then
		return
	end
	leaving = true
	leaveText.Text = CONFIRM[confirmMode].Busy
	action:FireServer(CONFIRM[confirmMode].Send)
	leaveTry += 1
	local try = leaveTry
	task.delay(LEAVE_TIMEOUT, function()
		if leaving and leaveTry == try and not teleporting then
			leaving = false
			leaveText.Text = CONFIRM[confirmMode].Word
			note.Text = "COULD NOT LEAVE: TRY AGAIN"
		end
	end)
end)
fx.OnClientEvent:Connect(function(kind: unknown, a: unknown)
	if kind == "LobbyFailed" then
		leaving = false
		leaveText.Text = CONFIRM[confirmMode].Word
		if shade.Visible then
			note.Text = tostring(a)
		end
	end
end)

-- when it shows
local eventState = ReplicatedStorage:WaitForChild("EventState", 30)
local function refreshShown()
	local show = player:GetAttribute("InGame") == true and player:GetAttribute("InMenu") ~= true and player:GetAttribute("InCutscene") ~= true
		and not (eventState and eventState:GetAttribute("GameOver") == true)
	gui.Enabled = show or leaving
	if not show and not leaving then
		shade.Visible = false
		local sel = GuiService.SelectedObject -- (B, 2026-12-19, readiness 4) the STAY focus goes with the dialog here too
		if sel and sel:IsDescendantOf(shade) then
			GuiService.SelectedObject = nil
		end
		setWindow(false)
	end
end
for _, name in { "InGame", "InMenu", "InCutscene" } do
	player:GetAttributeChangedSignal(name):Connect(refreshShown)
end
-- (B, 2026-12-19, phone UI) the REVIVE card coming up closes the window (as HUD's closeIfBlocked closes UPGRADES)
player:GetAttributeChangedSignal("ReviveCard"):Connect(function()
	if player:GetAttribute("ReviveCard") == true then
		setWindow(false)
	end
end)
if eventState then
	eventState:GetAttributeChangedSignal("GameOver"):Connect(refreshShown)
end
refreshShown()
