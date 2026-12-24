--!strict
-- TestHeist (Agent A, 2026-11-28, record A-2026-11-28-test-heist; vault notes "Gated Tester Commands and Debug Panels",
-- "Text Chat Customization with TextChatService"; project note "Weekend Heist - Test Heist"). User: "setuppa il prossimo
-- game pubblico per fare in modo che il 60% e bruciato e dai a tutti i giocatori che entrano spazio infinito nello zaino e
-- il coin e il guanto maxati, fai in modo anche che quando entriamo nella partita ce un tasto che riporta la montagna alla
-- percentuale di quando siamo entrati (60% bruciato) per testare, deve essere una cosa che si puo spegnere ed accendere".
-- Choices: only heists with a tester in them; a live switch with no publish; RESET for testers only; "coin" = Domino Chip.
--   * Testers: TestAccounts.Ids (pep_penicoletti, Kristo_fermici).
--   * Switch: DataStore WH_TestMode (Studio: WH_TestMode_Studio), key "Switch" = { On, By, At }. A tester types
--     "/testmode on" or "/testmode off" in the chat (any server, lobby too); "/testmode" says how it stands. Read when a
--     heist locks its crew (Main calls Start after lockCrew), so it counts from the next heist that starts.
--   * A test heist: the switch is on and a tester is in the server when the crew locks (or joins in the next LATE_JOIN s).
--     Then: the mountain is built again with SHARE of its bag spots dug (VaultSystem.SetPreDig, fixed SEED, counted as
--     burned: LoopState.PreBurn), every player in it gets a TEST_BAG bag (LoopState.SetTestBag) and the Domino Chip and
--     Jackpot Gauntlet with every upgrade at the top (Gauntlet in hand), testers skip the tutorial, and nothing goes to
--     analytics (ServerStorage attribute WH_TestHeist, read by Systems/Analytics). ReplicatedStorage WH_TestHeist = true.
--   * RESET: Remotes/TestHeist "Reset" from a tester (checked here), RESET_GAP s apart, not once the vault is done: the same
--     mountain again, every bag and machine emptied (MachineSystem.ResetAll, LoopState.TestRestore). ReplicatedStorage
--     WH_TestHeistBusy is true while it builds. Player attribute WH_TestTester = true shows the button
--     (StarterPlayerScripts/TestHeistClient).
--   * Not changed by it: gems, badges, clears and rewards work as in any heist (a non-tester in a test heist keeps them).

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local TextChatService = game:GetService("TextChatService")

local Systems = script.Parent
local LoopState = require(Systems:WaitForChild("LoopState"))
local VaultSystem = require(Systems:WaitForChild("VaultSystem"))
local MachineSystem = require(Systems:WaitForChild("MachineSystem"))
-- ToolSystem and TutorialSystem are required when first used: Main requires this module before its remotes exist
local function toolSystem(): any
	return require(Systems:WaitForChild("ToolSystem")) :: any
end
local function tutorialSystem(): any
	return require(Systems:WaitForChild("TutorialSystem")) :: any
end
local TestAccounts = require(Systems:WaitForChild("TestAccounts"))
local Economy = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Economy"))

local IS_STUDIO = RunService:IsStudio()
local STORE = if IS_STUDIO then "WH_TestMode_Studio" else "WH_TestMode"
local KEY = "Switch"
local SHARE = 0.6 -- of the mountain's bag spots, burned at the start (user: "il 60% e bruciato")
local SEED = 20261128 -- the same dug mountain every time
local TOOLS = { "DominoChip", "JackpotGauntlet" }
local EQUIP = "JackpotGauntlet"
local RESET_GAP = 8 -- seconds between two RESETs
local LATE_JOIN = 90 -- seconds after the start a tester's arrival still makes it a test heist

local TestHeist = {}

local remote: RemoteEvent? = nil
local started = false
local active = false
local busy = false
local lastReset = -math.huge
local setUp: { [Player]: boolean } = {}

local function isTester(player: Player): boolean
	return TestAccounts.Ids[player.UserId] ~= nil
end

local function store(): DataStore?
	local ok, ds = pcall(function()
		return DataStoreService:GetDataStore(STORE)
	end)
	return if ok then ds else nil
end

-- true / false, or nil if the DataStore did not answer
local function readSwitch(): boolean?
	local ds = store()
	if not ds then
		return nil
	end
	local ok, value = pcall(function()
		return ds:GetAsync(KEY)
	end)
	if not ok then
		warn("[TestHeist] reading the switch: " .. tostring(value))
		return nil
	end
	return typeof(value) == "table" and value.On == true
end

local function writeSwitch(on: boolean, by: number): boolean
	local ds = store()
	if not ds then
		return false
	end
	local ok, err = pcall(function()
		ds:SetAsync(KEY, { On = on, By = by, At = os.time() })
	end)
	if not ok then
		warn("[TestHeist] writing the switch: " .. tostring(err))
	end
	return ok
end

-- a line in this player's chat (TestHeistClient shows it as a system message)
local function tell(player: Player, text: string)
	local r = remote
	if r and player.Parent then
		r:FireClient(player, "Msg", text)
	end
end

local function notifyAll(text: string, kind: string?)
	for _, p in Players:GetPlayers() do
		if LoopState.GetPlayer(p) then
			LoopState.Notify(p, text, kind)
		end
	end
end

-- the test mountain (SHARE dug, SEED), built again; then every bag and machine empty and the dug money burned
local function buildTestMountain(): boolean
	local crew = Economy.CrewFor(math.max(1, LoopState.GetCrew()))
	VaultSystem.SetPreDig(SHARE, SEED)
	local ok, total, count = pcall(VaultSystem.Rebuild, Economy.VaultPieces * crew.Vault, crew.Height)
	VaultSystem.SetPreDig(nil)
	if not ok then
		warn("[TestHeist] rebuild: " .. tostring(total))
		return false
	end
	MachineSystem.ResetAll()
	if not LoopState.TestRestore(total :: number, count :: number) then
		return false
	end
	local money = VaultSystem.LastPreDig()
	LoopState.PreBurn(money)
	return true
end

-- a player of a test heist: the endless bag, both tools at the top (Gauntlet in hand); a tester also skips the tutorial
-- and gets the RESET button
local function setupPlayer(player: Player)
	if setUp[player] then
		return
	end
	setUp[player] = true
	local t0 = os.clock()
	while player.Parent and not LoopState.GetPlayer(player) and os.clock() - t0 < 30 do
		task.wait(0.25)
	end
	if not player.Parent or not LoopState.GetPlayer(player) then
		setUp[player] = nil
		return
	end
	LoopState.SetTestBag(player, true)
	for _, id in TOOLS do
		LoopState.MaxToolUpgrades(player, id)
	end
	local function giveTools()
		-- (A, 2026-11-28, record A-2026-11-28-steep-slides; user: the test lacked the tool that picks up the loose cash) every
		-- tool is owned, as in a real late heist (the Band Magnet turns on the loose-group pick-up); TOOLS are the maxed ones
		local all = {}
		for id in require(ReplicatedStorage.Shared.Tools.ToolConfig).ById do
			table.insert(all, id)
		end
		local ok, granted = pcall(toolSystem().Grant, player, all, EQUIP)
		return ok and granted == true
	end
	if not giveTools() then
		task.spawn(function()
			local t1 = os.clock()
			while player.Parent and os.clock() - t1 < 30 and not giveTools() do
				task.wait(1)
			end
		end)
	end
	if isTester(player) then
		player:SetAttribute("WH_TestTester", true)
		-- the tutorial holds the tools and the bag back; a tester's account is a first-time one anyway
		task.spawn(function()
			local stop = os.clock() + 60
			while player.Parent and os.clock() < stop do
				local tut = tutorialSystem()
				if tut.IsActive(player) then
					tut.Skip(player)
					task.wait(0.5)
					giveTools()
				end
				task.wait(1)
			end
		end)
	end
end

local function activate()
	if active then
		return
	end
	active = true
	busy = true
	ServerStorage:SetAttribute("WH_TestHeist", true)
	ReplicatedStorage:SetAttribute("WH_TestHeist", true)
	ReplicatedStorage:SetAttribute("WH_TestHeistBusy", true)
	for _, p in Players:GetPlayers() do
		task.spawn(setupPlayer, p)
	end
	notifyAll("TEST HEIST: setting the vault to 60% burned...", "good")
	local ok = buildTestMountain()
	busy = false
	ReplicatedStorage:SetAttribute("WH_TestHeistBusy", false)
	notifyAll(if ok then "TEST HEIST: 60% burned, endless bag, Domino Chip and Jackpot Gauntlet maxed" else "TEST HEIST: the 60% mountain failed (see the server log)", if ok then "good" else "bad")
end

local function reset(player: Player)
	if not active or not isTester(player) then
		return
	end
	local now = os.clock()
	if busy or now - lastReset < RESET_GAP then
		LoopState.Notify(player, "RESET: wait a moment", "bad")
		return
	end
	if LoopState.IsCompleted() then
		LoopState.Notify(player, "RESET: the vault is done, start a new heist", "bad")
		return
	end
	lastReset = now
	busy = true
	ReplicatedStorage:SetAttribute("WH_TestHeistBusy", true)
	notifyAll(player.DisplayName .. " reset the vault: back to 60% burned...", "good")
	local ok = buildTestMountain()
	busy = false
	lastReset = os.clock()
	ReplicatedStorage:SetAttribute("WH_TestHeistBusy", false)
	notifyAll(if ok then "Vault back to 60% burned" else "RESET failed (see the server log)", if ok then "good" else "bad")
end

-- (A, 2026-11-28, record A-2026-11-28-dev-button; user: "in studio fai ancora un tasto chiamato dev che da tutti upgrade tutti
-- soldi e tutto spazio con un solo click di questo pulsante, solo in playtest a kristo_fermici e pep_penicoletti") the
-- DEV button (TestHeistClient; player attribute WH_DevTester): Studio Play only, testers only, checked here. One press:
-- every tool, every upgrade at the top (HOT MACHINES for the whole crew, without the camera shot), DEV_TOKENS tokens,
-- DEV_GEMS gems, the TEST_BAG bag; the tutorial is skipped if it runs.
local DEV_TOKENS = 999999999
local DEV_GEMS = 1000000
local lastDev: { [Player]: number } = {}
local function dev(player: Player)
	if not IS_STUDIO or not isTester(player) or not LoopState.GetPlayer(player) then
		return
	end
	local now = os.clock()
	if now - (lastDev[player] or -math.huge) < 1 then
		return
	end
	lastDev[player] = now
	local tut = tutorialSystem()
	if tut.IsActive(player) then
		tut.Skip(player)
	end
	local tools = toolSystem()
	local all = {}
	for id in require(ReplicatedStorage.Shared.Tools.ToolConfig).ById do
		table.insert(all, id)
	end
	pcall(tools.Grant, player, all, nil)
	-- HOT MACHINES is the crew's (a nobody "buyer": every client evolves the machine where it stands, no camera shot)
	local burn = LoopState.FindUpgrade("BurnSpeed")
	if burn and LoopState.IsCrewUpgrade("BurnSpeed") then
		LoopState.SetCrewUpgrade({ UserId = 0 } :: any, "BurnSpeed", #burn.Levels)
	end
	LoopState.MaxAllUpgrades(player)
	pcall(function()
		require(Systems:WaitForChild("TalentSystem")).ApplyWalkSpeed(player)
	end)
	LoopState.SetTestBag(player, true)
	LoopState.DevSetTokens(player, DEV_TOKENS)
	LoopState.AddCurrency(player, 0, DEV_GEMS, true)
	LoopState.Notify(player, "DEV: every tool and upgrade maxed, 999,999,999 tokens, +1,000,000 gems, endless bag", "good")
end

-- "/testmode", "/testmode on", "/testmode off" (testers only; anyone else gets no answer)
local function command(player: Player, text: string)
	if not isTester(player) then
		return
	end
	local arg = string.lower(string.match(text, "^%S+%s+(%S+)") or "")
	if arg == "on" or arg == "off" then
		local on = arg == "on"
		if writeSwitch(on, player.UserId) then
			tell(player, "Test heist " .. (if on then "ON" else "OFF") .. ": from the next heist that starts with a tester in it.")
		else
			tell(player, "Test heist: the switch could not be saved, try again.")
		end
		return
	end
	local on = readSwitch()
	local state = if on == nil then "UNKNOWN (no answer)" elseif on then "ON" else "OFF"
	tell(player, "Test heist is " .. state .. (if active then "; this heist is a test heist" else "") .. ". Type /testmode on or /testmode off.")
end
TestHeist._Command = command -- (tests)

-- (A, 2026-12-22, record A-2026-12-22-newplayer-switch; user: "aggiungere un comando che posso usare per switchare on e off")
-- "/newplayer", "/newplayer on", "/newplayer off": the owner's own new-player mode (Systems/TestAccounts), from their next
-- entry into the game. Anyone else gets no answer.
local function newPlayer(player: Player, text: string)
	local uid = player.UserId
	if not TestAccounts.Switchable(uid) then
		return
	end
	local arg = string.lower(string.match(text, "^%S+%s+(%S+)") or "")
	if arg == "on" or arg == "off" then
		if not TestAccounts.SetSwitch(uid, arg == "on") then
			tell(player, "New player mode: the switch could not be saved, try again.")
		elseif arg == "on" then
			tell(player, "New player mode ON: leave the game and join again. Every time you join you start from zero.")
		else
			tell(player, "New player mode OFF: leave the game and join again to get your real save and passes back.")
		end
		return
	end
	tell(player, "New player mode is " .. (if TestAccounts.FirstTime(uid) then "ON" else "OFF") .. " in this visit. Type /newplayer on or /newplayer off, then join again.")
end
TestHeist._NewPlayer = newPlayer -- (tests)

function TestHeist.Init(remotes: Instance)
	local r = Instance.new("RemoteEvent")
	r.Name = "TestHeist"
	r.Parent = remotes
	remote = r
	r.OnServerEvent:Connect(function(player: Player, what: unknown)
		if what == "Reset" then
			reset(player)
		elseif what == "Dev" then
			dev(player)
		end
	end)
	local cmd = Instance.new("TextChatCommand")
	cmd.Name = "WH_TestMode"
	cmd.PrimaryAlias = "/testmode"
	cmd.AutocompleteVisible = false -- the server checks the tester, not the secrecy
	cmd.Parent = TextChatService
	cmd.Triggered:Connect(function(source: TextSource, text: string)
		local player = Players:GetPlayerByUserId(source.UserId)
		if player then
			task.spawn(command, player, text)
		end
	end)
	local mode = Instance.new("TextChatCommand") -- (A, 2026-12-22)
	mode.Name = "WH_NewPlayer"
	mode.PrimaryAlias = "/newplayer"
	mode.AutocompleteVisible = false
	mode.Parent = TextChatService
	mode.Triggered:Connect(function(source: TextSource, text: string)
		local player = Players:GetPlayerByUserId(source.UserId)
		if player then
			task.spawn(newPlayer, player, text)
		end
	end)
	Players.PlayerAdded:Connect(function(p)
		if active then
			task.spawn(setupPlayer, p)
		end
		if IS_STUDIO and isTester(p) then
			p:SetAttribute("WH_DevTester", true) -- (A, 2026-11-28) the DEV button (Studio only)
		end
	end)
	for _, p in Players:GetPlayers() do
		if IS_STUDIO and isTester(p) then
			p:SetAttribute("WH_DevTester", true)
		end
	end
	Players.PlayerRemoving:Connect(function(p)
		setUp[p] = nil
		lastDev[p] = nil
	end)
end

-- Main calls it once the heist's crew is locked
function TestHeist.Start()
	if started then
		return
	end
	started = true
	if readSwitch() ~= true then
		return
	end
	for _, p in Players:GetPlayers() do
		if isTester(p) then
			activate()
			return
		end
	end
	local t0 = os.clock()
	local conn: RBXScriptConnection
	conn = Players.PlayerAdded:Connect(function(p)
		if isTester(p) and not active and os.clock() - t0 <= LATE_JOIN then
			conn:Disconnect()
			task.spawn(activate)
		end
	end)
	task.delay(LATE_JOIN, function()
		if conn.Connected then
			conn:Disconnect()
		end
	end)
end

function TestHeist.IsActive(): boolean
	return active
end

return TestHeist
