-- HeistSave (Agent A, 2026-11-30, record A-2026-11-30-quit-points-data-safety; vault note "Weekend Heist - Quit Points and Data
-- Safety"). User: a heist in progress is continued after a quit, a crash or a disconnect, also solo, with no expiry; 3 save
-- slots in all, chosen in the pad's window; a continued heist adapts to the players present; after an update it goes on at
-- the same share looted.
--   * A SAVE is plain data in the player's own profile (PlayerData `Saves`, slot "1".."3"): { V = 1, Id, Map, Diff, Crew,
--     Share (the mountain's bag spots that left it, 0..1), Play (seconds played), At, With (names), Ev (the event clock),
--     Me (this player's own state: tokens, bags and what the bag holds, upgrades, tools, weapons, quest numbers, stats,
--     revives used, Down) }. Every player keeps only their own state; the heist's id ties the copies of one heist together.
--   * WRITING: PlayerData calls collect(player) inside every profile write (autosave, leaving, the server closing), so the
--     save and the gems always go out together and a continued heist never pays a milestone twice. Nothing is collected
--     in a lobby, before the heist starts for the player, during the tutorial, or in a test heist: the stored saves then
--     stay as they are. A heist that ends (won, lost, abandoned, the player out for good) empties its slot and its id is
--     marked done for that player.
--   * LEAVING: the other systems may drop a player's state before the profile's leave save runs. Their own leave code
--     hands the last state over (LoopState / ToolSystem / WeaponSystem.SetLeaveHook), kept here for that save.
--   * THE FURNACE's queue is not saved: what is still in the machines counts as paid in the save (the tokens are in it).
--   * CONTINUING (LobbyService.localDepart): ApplyMatch rebuilds the mountain for the crew that is PRESENT at the saved
--     share (the test heist's path: VaultSystem.SetPreDig + Rebuild, LoopState.TestRestore + PreBurn; not piece by
--     piece), puts the event clock back and the furnace level; ApplyPlayer gives each player their own copy back, or
--     nothing when they were not in that heist (they start inside it from zero). Prices follow the crew present.
--   * The player attribute SaveSlot (1..3) is set while this server's heist is saved for that player: the in-heist
--     settings then offer PAUSE and ABANDON (StarterPlayerScripts/GameSettings; EventAction "Abandon" -> Abandon).
--   * Off unless Shared/SaveSlotConfig.IsOn().
--   * (B, 2026-12-20, record B-2026-12-20-rejoin-match-popup; user: the REJOIN card for solo heists too, saves "Solo per
--     il popup"; edited without waiting for A on the user's word) POPUP MODE (SaveSlotConfig.PopupOnly: ReleaseFlags.
--     RejoinPopup with the slot feature off): the engine runs (collect, Begin, ended: SaveSlotConfig.EngineOn) with ONE
--     slot; a waiting save of another heist is never written over (LobbyService.depart drops it when a new heist starts:
--     that counts as the card's X); no SaveSlot attribute (no PAUSE / ABANDON rows) and no "slots are full" notice; the
--     LOBBY button's trip (MatchFlow.LeftOnPurpose) empties the save (no done id: a failed trip saves it again). The pad's
--     window stays as it is (Summary.On = IsOn). The REJOIN card itself: ServerScriptService/RejoinOfferService.
local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("SaveSlotConfig"))
local Economy = require(Shared:WaitForChild("Economy"))
local LoopConfig = require(Shared:WaitForChild("LoopConfig"))
local DifficultyConfig = require(Shared:WaitForChild("DifficultyConfig"))
local PlayerData = require(script.Parent:WaitForChild("PlayerData"))
local LoopState = require(script.Parent:WaitForChild("LoopState"))
local VaultSystem = require(script.Parent:WaitForChild("VaultSystem"))
local MachineSystem = require(script.Parent:WaitForChild("MachineSystem"))
local ToolSystem = require(script.Parent:WaitForChild("ToolSystem"))
local WeaponSystem = require(script.Parent:WaitForChild("WeaponSystem"))
local QuestSystem = require(script.Parent:WaitForChild("QuestSystem"))
local CrewStats = require(script.Parent:WaitForChild("CrewStats"))
local EventSystem = require(script.Parent:WaitForChild("EventSystem"))
local ReviveShop = require(script.Parent:WaitForChild("ReviveShop"))
local LifeSystem = require(script.Parent:WaitForChild("LifeSystem"))
local TestHeist = require(script.Parent:WaitForChild("TestHeist"))
local MatchFlow = require(script.Parent:WaitForChild("MatchFlow")) -- (B, 2026-12-20, popup mode) LeftOnPurpose; MatchFlow does not require this module

local HeistSave = {}

type Running = { Slot: number, Id: string }
local running: { [number]: Running } = {} -- UserId -> the slot this server's heist is saved in for that player
local gone: { [number]: boolean } = {} -- UserId -> abandoned it here
local frozen: { [Player]: { [string]: any } } = {} -- a leaving player's last state, handed over by the systems
local downAgain: { [Player]: boolean } = {}
local heistId: string? = nil -- this server's heist (one heist per server)
local over = false -- won or lost
local continued = false -- this server's heist went on from a save (ApplyMatch)
local applied: { [number]: boolean } = {} -- UserId -> ApplyPlayer ran for them here (once per server)
local leftLobby: { [number]: boolean } = {} -- (B, 2026-12-20, popup mode) UserId -> left by the LOBBY button (sticky: see collect)

function HeistSave.IsOn(): boolean
	return Config.IsOn()
end
-- (B, 2026-12-20, popup mode) the engine (saving / continuing) and the engine without the slot UI
function HeistSave.EngineOn(): boolean
	return Config.EngineOn()
end
function HeistSave.PopupOnly(): boolean
	return Config.PopupOnly()
end
-- (B, 2026-12-20) this server's heist id once a departure set it up (nil before): the REJOIN card's Studio continue checks it
function HeistSave.CurrentId(): string?
	return heistId
end

local function slotCount(): number
	return math.min(Config.SlotCount(), PlayerData.SaveSlots or Config.Slots) -- (B, 2026-12-20: SlotCount, one in popup mode)
end

-- a save this version can continue: its map and difficulty still exist
local function usable(s: any): boolean
	return type(s) == "table" and s.V == 1 and type(s.Id) == "string" and type(s.Me) == "table"
		and DifficultyConfig.MapById[s.Map] ~= nil and DifficultyConfig.ById[s.Diff] ~= nil
end

-- the slot of `player` for the heist `id`: the one that already holds it, else the first empty one; nil = none (or the
-- profile is not loaded here)
local function slotFor(player: Player, id: string): number?
	local saves = PlayerData.GetSaves(player)
	if type(saves) ~= "table" then
		return nil
	end
	local slots = if type(saves.Slots) == "table" then saves.Slots else {}
	-- (B, 2026-12-20, popup mode) the one slot: this heist's, an empty one, or one whose save can no longer go on; a waiting
	-- save of another heist is never written over (a new heist dropped it at the lobby; else this heist is not saved)
	if Config.PopupOnly() then
		local s = slots["1"]
		if s == nil or (type(s) == "table" and (s.Id == id or not usable(s) or PlayerData.IsHeistDone(player, tostring(s.Id)))) then
			return 1
		end
		return nil
	end
	local empty: number? = nil
	for i = 1, slotCount() do
		local s = slots[tostring(i)]
		if type(s) == "table" then
			if s.Id == id then
				return i
			end
		elseif not empty then
			empty = i
		end
	end
	return empty
end

local function seedOf(id: string): number
	local h = 7
	for i = 1, #id do
		h = (h * 31 + string.byte(id, i)) % 2147483647
	end
	return h
end

-- ===== writing =====
local function buildSave(player: Player, r: Running): any
	local map, diff = ReplicatedStorage:GetAttribute("HeistMap"), ReplicatedStorage:GetAttribute("Difficulty")
	if type(map) ~= "string" or type(diff) ~= "string" then
		return nil
	end
	local uid = player.UserId
	local f = frozen[player]
	local live = LoopState.ExportPlayer(player)
	local loop = live or (f and f.Loop)
	if type(loop) ~= "table" then
		return nil
	end
	-- the share looted: live, or as it was when the leaving player's bag was still out of the vault
	local share = if live == nil and f and type(f.Share) == "number" then f.Share else LoopState.LootedShare()
	-- the furnace's queue is not saved: what is still in the machines counts as paid
	local tok, carry = loop.Tok, loop.Carry or 0
	local okDue, due = pcall(function()
		return LoopState.TokensFor(player, MachineSystem.PendingMoney() / LoopConfig.MoneyPerToken)
	end)
	if okDue and type(due) == "number" and due == due and due > 0 then
		local total = due + carry
		local whole = math.floor(total + 1e-9)
		tok += whole
		carry = total - whole
	end
	local tools = ToolSystem.Export(player) or (f and f.Tools) or {}
	local w = WeaponSystem.Export(player) or (f and f.Weps) or {}
	local with: { string } = {}
	for _, p in Players:GetPlayers() do
		local o = running[p.UserId]
		if p ~= player and o and o.Id == r.Id and #with < 3 then
			table.insert(with, p.Name)
		end
	end
	return {
		V = 1, Id = r.Id, Map = map, Diff = diff, Crew = math.max(1, LoopState.GetCrew()), Share = share,
		Play = math.floor(CrewStats.Elapsed()), At = os.time(), With = with, Ev = EventSystem.Export(),
		Me = {
			Tok = tok, Carry = carry, Tool = loop.Tool, Tools = tools, Wep = w.Owned or {}, WepSel = w.Selected,
			BagId = loop.BagId, Bags = loop.Bags, BagLv = loop.BagLv, Items = loop.Items, Lv = loop.Lv, UpN = loop.UpN,
			Q = QuestSystem.Export(uid), St = CrewStats.Export(uid), Rv = ReviveShop.Used(uid),
			Down = if player:GetAttribute("Downed") == true then true else nil,
		},
	}
end

-- PlayerData's collector (inside every profile write): it must not yield
local function collect(player: Player): (number?, any, string?)
	if not Config.EngineOn() then -- (B, 2026-12-20: EngineOn, was IsOn)
		return nil
	end
	local uid = player.UserId
	local r = running[uid]
	if not r then
		return nil -- a lobby, or a heist that is not saved for this player: the stored saves stay as they are
	end
	if over or gone[uid] then
		return r.Slot, PlayerData.CLEAR_SAVE, r.Id
	end
	-- (B, 2026-12-20, popup mode; user: the LOBBY button ends the heist for good, no REJOIN card) the trip of the LOBBY
	-- button (MatchFlow.SendToLobby marks it before its travel save): the slot empties, with no done id, so a trip that
	-- fails (the mark is cleared) saves the heist again at the next write
	-- (review 2026-12-20) sticky for the departed player: a travel save that failed is retried after MatchFlow drops its mark
	-- (5 s after leaving), and must not write the heist back; a player still here with the mark gone (the trip failed) is
	-- saved again
	if Config.PopupOnly() then
		if MatchFlow.LeftOnPurpose(player) then
			leftLobby[uid] = true
		elseif player.Parent ~= nil then
			leftLobby[uid] = nil
		end
		if leftLobby[uid] then
			return r.Slot, PlayerData.CLEAR_SAVE, nil
		end
	end
	if TestHeist.IsActive() then
		return nil
	end
	if player:GetAttribute("OutAt") ~= nil or player:GetAttribute("Eliminated") == true then
		return r.Slot, PlayerData.CLEAR_SAVE, r.Id -- out for the rest of this heist
	end
	if player:GetAttribute("InGame") ~= true then
		return nil -- not started yet (the cover, the intro): nothing of this server to save
	end
	local step = player:GetAttribute("TutStep")
	if type(step) == "number" and step > 0 then
		return nil -- the first-heist tutorial is running: saved from its end on
	end
	local save = buildSave(player, r)
	if save == nil then
		return nil
	end
	return r.Slot, save
end

-- ===== the lobby =====
-- what the pad's window shows: per slot, a short description of the save in it
function HeistSave.Summary(player: Player): { [string]: any }
	local out: { [string]: any } = { On = Config.IsOn(), Count = slotCount(), Ready = false, Slots = {} }
	if not out.On then
		return out
	end
	local saves = PlayerData.GetSaves(player)
	if type(saves) ~= "table" then
		return out
	end
	out.Ready = true
	local slots = if type(saves.Slots) == "table" then saves.Slots else {}
	for i = 1, slotCount() do
		local s = slots[tostring(i)]
		if type(s) == "table" then
			out.Slots[tostring(i)] = {
				Map = s.Map, Diff = s.Diff, Crew = s.Crew, Pct = math.floor((tonumber(s.Share) or 0) * 100 + 0.5),
				Play = s.Play, At = s.At, With = s.With,
				Tool = if type(s.Me) == "table" then s.Me.Tool else nil, Bag = if type(s.Me) == "table" then s.Me.BagId else nil,
				Tok = if type(s.Me) == "table" then s.Me.Tok else nil,
				Ok = usable(s) and not PlayerData.IsHeistDone(player, tostring(s.Id)),
			}
		end
	end
	return out
end

-- the leader's choice of a slot at the pad -> a plan: { Kind = "resume", Slot, Save, Leader } (the slot holds a heist),
-- { Kind = "new", Slot, Leader } (an empty slot, or the first empty one when none was named), { Kind = "unsaved", Leader }
-- (no slot free: the heist is not saved), or { Kind = "refuse", Why }
function HeistSave.Plan(leader: Player, slot: number?): { [string]: any }
	local saves = PlayerData.GetSaves(leader)
	if type(saves) ~= "table" then
		return { Kind = "unsaved", Leader = leader }
	end
	local slots = if type(saves.Slots) == "table" then saves.Slots else {}
	if type(slot) == "number" and slot == math.floor(slot) and slot >= 1 and slot <= slotCount() then
		local s = slots[tostring(slot)]
		if s == nil then
			return { Kind = "new", Slot = slot, Leader = leader }
		elseif not usable(s) then
			return { Kind = "refuse", Why = "This save needs a newer version of the game" }
		elseif PlayerData.IsHeistDone(leader, s.Id) then
			return { Kind = "refuse", Why = "That heist is already over: delete the save" }
		end
		return { Kind = "resume", Slot = slot, Save = s, Leader = leader }
	end
	for i = 1, slotCount() do
		if slots[tostring(i)] == nil then
			return { Kind = "new", Slot = i, Leader = leader }
		end
	end
	return { Kind = "unsaved", Leader = leader }
end

-- the slot of the heist this player played last that can still go on (the slot the pad's window shows picked when it
-- opens, and the one a pad with no answer continues); nil = none
function HeistSave.Latest(player: Player): number?
	local saves = PlayerData.GetSaves(player)
	local slots = if type(saves) == "table" and type(saves.Slots) == "table" then saves.Slots else nil
	if not slots then
		return nil
	end
	local best: number?, bestAt = nil, -1
	for i = 1, slotCount() do
		local s = slots[tostring(i)]
		if usable(s) and not PlayerData.IsHeistDone(player, s.Id) then
			local at = tonumber(s.At) or 0
			if at > bestAt then
				best, bestAt = i, at
			end
		end
	end
	return best
end

-- a save deleted from the lobby (the id is marked done for this player); true when a save was there
function HeistSave.Delete(player: Player, slot: number): boolean
	local saves = PlayerData.GetSaves(player)
	local s = if type(saves) == "table" and type(saves.Slots) == "table" then saves.Slots[tostring(slot)] else nil
	if type(s) ~= "table" then
		return false
	end
	if not PlayerData.PutSave(player, slot, PlayerData.CLEAR_SAVE, if type(s.Id) == "string" then s.Id else nil) then
		return false
	end
	PlayerData.SaveSoon(player)
	return true
end

-- ===== the heist =====
-- where this player's copy of the heist `id` is saved: the leader's named slot, else the slot that already holds it, else
-- the first empty one. "wait": the profile is still loading (asked again once it has loaded).
local function assign(p: Player, plan: { [string]: any }?, id: string): string?
	local uid = p.UserId
	if running[uid] and not gone[uid] and p.Parent and p:GetAttribute("Eliminated") ~= true and Config.IsOn() then -- (B, 2026-12-20: not in popup mode)
		p:SetAttribute("SaveSlot", running[uid].Slot) -- back in this server's heist (a rejoin is a new Player object)
	end
	if running[uid] or gone[uid] or not p.Parent then
		return nil
	end
	local slot: number? = nil
	if plan and plan.Leader == p and not (Config.PopupOnly() and plan.Kind == "unsaved") then -- (B, 2026-12-20) popup mode: an unsaved plan (profile not loaded at the plan) looks again
		slot = if plan.Kind == "unsaved" then nil else plan.Slot
	else
		if PlayerData.GetSaves(p) == nil then
			return "wait"
		end
		slot = slotFor(p, id)
	end
	if slot then
		running[uid] = { Slot = slot, Id = id }
		if Config.IsOn() then -- (B, 2026-12-20) popup mode: no PAUSE / ABANDON rows
			p:SetAttribute("SaveSlot", slot) -- read by the settings' PAUSE / ABANDON rows (StarterPlayerScripts/GameSettings)
		end
	elseif Config.IsOn() then -- (B, 2026-12-20) popup mode: silent (one slot, no slot UI)
		LoopState.Notify(p, "Your " .. slotCount() .. " save slots are full: this heist is not saved for you", "bad")
	end
	return nil
end

-- the players who go into this server's heist: where each one's copy is saved
function HeistSave.Begin(going: { Player }, plan: { [string]: any }?)
	if not Config.EngineOn() then -- (B, 2026-12-20: EngineOn, was IsOn)
		return
	end
	-- (B, 2026-12-20, popup mode, review) a saved heist never goes on under another heist's id (a server whose heist was set
	-- up meanwhile): the plan is dropped, so its save is not written over with the other heist
	if Config.PopupOnly() and heistId and plan and plan.Kind == "resume" and type(plan.Save) == "table" and plan.Save.Id ~= heistId then
		plan = nil
	end
	if not heistId then
		heistId = if plan and plan.Kind == "resume" and type(plan.Save) == "table" then plan.Save.Id else HttpService:GenerateGUID(false)
	end
	local id = heistId :: string
	for _, p in going do
		if assign(p, plan, id) == "wait" then
			task.spawn(function()
				PlayerData.WaitForLoad(p, 30)
				if p.Parent then
					assign(p, plan, id)
				end
			end)
		end
	end
end

-- a continued heist's mountain, clock and furnace level, before anybody is let in. Yields (the rebuild). False: it
-- could not be rebuilt (the heist then runs unsaved, and the stored save is not touched).
function HeistSave.ApplyMatch(plan: { [string]: any }, going: { Player }): boolean
	local save = plan.Save
	local ok, why = pcall(function()
		local crew = Economy.CrewFor(math.max(1, LoopState.GetCrew()))
		local share = math.clamp(tonumber(save.Share) or 0, 0, 1)
		if share > 0.0005 then
			VaultSystem.SetPreDig(share, seedOf(tostring(save.Id)))
		end
		local built, total, count = pcall(VaultSystem.Rebuild, Economy.VaultPieces * crew.Vault, crew.Height)
		VaultSystem.SetPreDig(nil)
		if not built then
			error("rebuild: " .. tostring(total))
		end
		MachineSystem.ResetAll()
		if not LoopState.TestRestore(total :: number, count :: number) then
			error("the vault is done")
		end
		if share > 0.0005 then
			LoopState.PreBurn(VaultSystem.LastPreDig())
		end
		EventSystem.Restore(save.Ev)
		CrewStats.Seed(0, nil, tonumber(save.Play)) -- the heist's clock goes back by the seconds already played (once per server)
		local hot = if type(save.Me) == "table" and type(save.Me.Lv) == "table" then save.Me.Lv.BurnSpeed else nil
		if type(hot) == "number" and hot > 1 then
			LoopState.SetCrewUpgrade({ UserId = 0 } :: any, "BurnSpeed", math.floor(hot))
		end
	end)
	continued = ok
	if not ok then
		warn("[HeistSave] the saved heist could not be rebuilt: " .. tostring(why))
		for _, p in going do
			running[p.UserId] = nil
			p:SetAttribute("SaveSlot", nil)
			LoopState.Notify(p, if Config.PopupOnly() then "Your saved heist could not be rebuilt: this one is not saved" else "Your saved heist could not be rebuilt: this one is not saved. The save is still in its slot", "bad")
		end
		return false
	end
	return true
end

-- a player of a continued heist gets their own copy back (their own profile's save of this heist), before being let in
function HeistSave.ApplyPlayer(player: Player)
	if PlayerData.GetSaves(player) == nil then
		-- the profile is still loading: this player is let in only after it (the caller waits on this call)
		PlayerData.WaitForLoad(player, 20)
	end
	if PlayerData.GetSaves(player) == nil then
		-- not loaded: nothing of this heist is written for this player, so a stored copy is never overwritten by a fresh start
		running[player.UserId] = nil
		gone[player.UserId] = nil
		player:SetAttribute("SaveSlot", nil)
		LoopState.Notify(player, "Your progress did not load: this heist is not saved for you", "bad")
		return
	end
	if applied[player.UserId] then
		return -- back in this server's heist (a rejoin): their state here is RejoinCache's, not the stored copy's
	end
	applied[player.UserId] = true
	if heistId and not running[player.UserId] then
		assign(player, nil, heistId)
	end
	local r = running[player.UserId]
	if not r then
		return
	end
	local saves = PlayerData.GetSaves(player)
	local s = if type(saves) == "table" and type(saves.Slots) == "table" then saves.Slots[tostring(r.Slot)] else nil
	if type(s) ~= "table" or s.Id ~= r.Id or type(s.Me) ~= "table" then
		return -- not in that heist before: they start inside it from zero
	end
	local me = s.Me
	LoopState.RestorePlayer(player, me)
	if type(me.Tools) == "table" then
		ToolSystem.Grant(player, me.Tools, nil)
	end
	if type(me.Tool) == "string" then
		ToolSystem.Equip(player, me.Tool)
	end
	WeaponSystem.Restore(player, me.Wep, me.WepSel)
	QuestSystem.Seed(player, me.Q)
	CrewStats.Seed(player.UserId, me.St, tonumber(s.Play))
	ReviveShop.SeedUsed(player, me.Rv)
	if me.Down == true then
		downAgain[player] = true -- saved while knocked out: knocked out again once back in (no free dodge)
	end
end

-- the in-heist ABANDON: this player's copy ends here for good
function HeistSave.Abandon(player: Player): boolean
	local r = running[player.UserId]
	if not r then
		return false
	end
	gone[player.UserId] = true
	player:SetAttribute("SaveSlot", nil)
	PlayerData.PutSave(player, r.Slot, PlayerData.CLEAR_SAVE, r.Id)
	PlayerData.SaveSoon(player)
	return true
end

-- this server's heist went on from a save: a later arrival gets their own copy too (LobbyService.localDepart)
function HeistSave.IsContinued(): boolean
	return continued
end

function HeistSave.Running(player: Player): (number?, string?)
	local r = running[player.UserId]
	if r then
		return r.Slot, r.Id
	end
	return nil, nil
end

-- ===== wiring =====
local function part(player: Player): { [string]: any }
	local f = frozen[player]
	if not f then
		f = {}
		frozen[player] = f
		task.delay(60, function()
			if frozen[player] == f then
				frozen[player] = nil
			end
		end)
	end
	return f
end
LoopState.SetLeaveHook(function(player: Player, data: any)
	local f = part(player)
	f.Loop = data
	f.Share = LoopState.LootedShare() -- the bag is still out of the vault at this point
end)
ToolSystem.SetLeaveHook(function(player: Player, data: any)
	part(player).Tools = data
end)
WeaponSystem.SetLeaveHook(function(player: Player, data: any)
	part(player).Weps = data
end)

local function ended()
	if over then
		return
	end
	over = true
	for _, p in Players:GetPlayers() do
		local r = running[p.UserId]
		p:SetAttribute("SaveSlot", nil)
		if r and Config.EngineOn() then -- (B, 2026-12-20: EngineOn, was IsOn)
			PlayerData.PutSave(p, r.Slot, PlayerData.CLEAR_SAVE, r.Id)
			PlayerData.SaveSoon(p)
		end
	end
end
LoopState.OnCompleted(ended)
LifeSystem.OnGameOver(ended)

local function watch(player: Player)
	-- out for the rest of this heist: this player's copy is emptied (collect), so the settings no longer offer a PAUSE
	local function out()
		if player:GetAttribute("OutAt") ~= nil or player:GetAttribute("Eliminated") == true then
			player:SetAttribute("SaveSlot", nil)
		end
	end
	player:GetAttributeChangedSignal("OutAt"):Connect(out)
	player:GetAttributeChangedSignal("Eliminated"):Connect(out)
	player:GetAttributeChangedSignal("InGame"):Connect(function()
		if player:GetAttribute("InGame") == true and downAgain[player] then
			downAgain[player] = nil
			task.delay(2, function()
				if player.Parent and not over then
					pcall(LifeSystem.Damage, player, 999, nil)
				end
			end)
		end
	end)
end
Players.PlayerAdded:Connect(watch)
for _, p in Players:GetPlayers() do
	watch(p)
end
Players.PlayerRemoving:Connect(function(p)
	downAgain[p] = nil
end)

PlayerData.SetHeistCollector(collect)

HeistSave._Test = { collect = collect, buildSave = buildSave, slotFor = slotFor, seedOf = seedOf, usable = usable }

return HeistSave
