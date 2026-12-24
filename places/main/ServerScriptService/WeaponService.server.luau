--!strict
-- WeaponService (Agent B, 2026-11-16): wires the ARMORY weapons (Systems.WeaponSystem) into the game.
-- Remotes (created here, in ReplicatedStorage.Remotes):
--   WeaponUse  client -> server  (action "Toggle" | "Holster" | "Attack" | "Reload", aim direction, head position)
--   WeaponFx   server -> clients (kind "Swing" | "Shot" | "Empty" | "Reload" | "Bought", player, weapon id, data)
-- The ARMORY rack (Workspace.Casino.ArmoryRack, in front of A's Map/Armory wall): each pad Model has attribute WeaponId;
-- its ProximityPrompt (Action = "ArmoryRack") buys or equips. Display models and texts come from WeaponConfig here.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local LoopConfig = require(ReplicatedStorage.Shared.LoopConfig)
local WeaponConfig = require(ReplicatedStorage.Shared.Weapons.WeaponConfig)
local WeaponModels = require(ReplicatedStorage.Shared.Weapons.WeaponModels)
local WeaponSystem = require(script.Parent:WaitForChild("Systems"):WaitForChild("WeaponSystem"))
-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) ReleaseFlags.RackV2: E at an ARMORY pad opens the client's rack viewer
-- (StarterPlayerScripts/RackViewer), which buys and equips through Remotes.RackShop (RackShopService, kind "Weapon"), so
-- the pad's prompt buys nothing here then. Off (live today): the prompt buys / equips as before.
local RACK_V2 = (require(ReplicatedStorage.Shared.ReleaseFlags) :: any).RackV2 == true

local remotes = ReplicatedStorage:WaitForChild("Remotes", math.huge)
local function remote(name: string): RemoteEvent
	local r = Instance.new("RemoteEvent")
	r.Name = name
	r.Parent = remotes
	return r
end
local weaponUse = remote("WeaponUse")
local weaponFx = remote("WeaponFx")

WeaponSystem.Init(weaponFx)
Players.PlayerAdded:Connect(WeaponSystem.AddPlayer)
for _, player in Players:GetPlayers() do
	WeaponSystem.AddPlayer(player)
end

local lastRack: { [Player]: number } = {}
Players.PlayerRemoving:Connect(function(player)
	WeaponSystem.RemovePlayer(player)
	lastRack[player] = nil
end)

-- the free Baseball Bat on HARD / IMPOSSIBLE (B, 2026-11-20, record B-2026-11-20-difficulty-balance; Shared/DifficultyConfig
-- FreeBat): given when the player enters the heist (attribute InGame), once the match's difficulty is set
local DifficultyConfig = require(ReplicatedStorage.Shared:WaitForChild("DifficultyConfig")) :: any
local LoopStateForNotice = require(script.Parent:WaitForChild("Systems"):WaitForChild("LoopState"))
local function freeBat(player: Player)
	local function check()
		-- (B, 2026-11-27, release review #6, follow-up) not for an eliminated player who rejoined as a spectator (InGame is
		-- set for them too, LifeSystem.keepOut)
		if player:GetAttribute("InGame") == true and player:GetAttribute("Eliminated") ~= true and DifficultyConfig.IsLocked()
			and DifficultyConfig.Current().FreeBat then
			if WeaponSystem.Grant(player, "BaseballBat") then
				-- (B, 2026-11-27, release review #4) {WEAPON_KEY}: the HUD writes this player's Slot2 control (was "Q")
				LoopStateForNotice.Notify(player, DifficultyConfig.Current().Name .. ": a free Baseball Bat! {WEAPON_KEY}: in / out")
			end
		end
	end
	player:GetAttributeChangedSignal("InGame"):Connect(check)
	check()
end
Players.PlayerAdded:Connect(freeBat)
for _, player in Players:GetPlayers() do
	freeBat(player)
end
ReplicatedStorage:GetAttributeChangedSignal("DifficultyLocked"):Connect(function()
	for _, player in Players:GetPlayers() do
		if player:GetAttribute("InGame") == true and DifficultyConfig.Current().FreeBat then
			WeaponSystem.Grant(player, "BaseballBat")
		end
	end
end)

weaponUse.OnServerEvent:Connect(function(player: Player, action: unknown, aim: unknown, eye: unknown)
	if action == "Toggle" or action == "Holster" or action == "Attack" or action == "Reload" then
		WeaponSystem.Input(player, action, aim, eye)
	end
end)

-- rack ------------------------------------------------------------------------------------------------
local function formatNumber(n: number): string
	local s = tostring(math.floor(n))
	return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end

local RACK_REACH: number? = if (require(ReplicatedStorage.Shared.ReleaseFlags) :: any).RackV2 == true then (require(ReplicatedStorage.Shared.LoopConfig) :: any).RackReach else nil
local casino = require(ReplicatedStorage.Shared.MapRoot).Await() -- (B, 2026-12-17, Christmas XU-02) the mounted map (MapBoot)
local rack = casino:FindFirstChild("ArmoryRack")
if rack then
	for _, pad in rack:GetChildren() do
		local id = pad:GetAttribute("WeaponId")
		local def = if typeof(id) == "string" then WeaponConfig.ById[id] else nil
		if def and pad:IsA("Model") then
			local spot = pad:FindFirstChild("Display", true)
			local model = WeaponModels.Build(def.Id)
			if model and spot and spot:IsA("Attachment") then
				model.Name = "DisplayModel"
				local _, extent = model:GetBoundingBox()
				model:ScaleTo(math.min(1.4, 3.0 / math.max(extent.X, extent.Y, extent.Z))) -- (Agent A, 2026-11-23: 3 studs on the new gallery, was 2.4)
				-- centred on the display point, side-on to the room, tilted up a little (WeaponController turns it)
				local cf = model:GetBoundingBox()
				local offset = model:GetPivot():ToObjectSpace(cf)
				model:PivotTo(spot.WorldCFrame * CFrame.Angles(0, math.rad(90), 0) * CFrame.Angles(math.rad(15), 0, 0) * offset:Inverse())
				model.Parent = pad
			end
			for _, d in pad:GetDescendants() do
				if d:IsA("ProximityPrompt") and d:GetAttribute("Action") == "ArmoryRack" then
					d:SetAttribute("WeaponId", def.Id)
					-- (Agent A, 2026-11-23, EQUIPMENT/ARMORY redesign) 9 like the other racks: RackDisplay keeps only the looked-at
					-- pad's prompt enabled, so the wrong neighbour is never bought (it was 4, pads 3.6 apart)
					-- (Agent A, 2026-12-24) RackV2: the VIEW prompt shows from farther (LoopConfig.RackReach)
					d.MaxActivationDistance = if RACK_REACH then RACK_REACH else 9
					d.ObjectText = def.Name
					d.ActionText = string.format("Buy: %s tokens", formatNumber(def.Cost))
				elseif d:IsA("TextLabel") and d.Name == "Number" then
					d.Text = tostring(def.Number)
				elseif d:IsA("TextLabel") and d.Name == "Title" then
					d.Text = def.Name
				elseif d:IsA("TextLabel") and d.Name == "Price" then
					d.Text = formatNumber(def.Cost) .. " TOKENS"
				elseif d:IsA("TextLabel") and d.Name == "Desc" then
					d.Text = def.Desc
				end
			end
		end
	end
end

-- Economy v5 (Agent A, 2026-11-16): the rack's prices follow the crew's price factor (def.Cost, Economy.Track), set at the
-- first PLAY; the plaques and the default prompt texts are written again then
local Economy = require(ReplicatedStorage.Shared.Economy)
Economy.OnPrices(function()
	local rackFolder = casino:FindFirstChild("ArmoryRack")
	if not rackFolder then
		return
	end
	for _, pad in rackFolder:GetDescendants() do
		local id = pad:GetAttribute("WeaponId")
		local def = if pad:IsA("Model") and typeof(id) == "string" then WeaponConfig.ById[id] else nil
		if def then
			for _, d in pad:GetDescendants() do
				if d:IsA("ProximityPrompt") and d:GetAttribute("Action") == "ArmoryRack" then
					d.ActionText = string.format("Buy: %s tokens", formatNumber(def.Cost))
				elseif d:IsA("TextLabel") and d.Name == "Price" then
					d.Text = formatNumber(def.Cost) .. " TOKENS"
				end
			end
		end
	end
end)

ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, player: Player)
	if prompt:GetAttribute("Action") ~= "ArmoryRack" or not prompt.Enabled or not prompt:IsDescendantOf(casino) then
		return
	end
	if RACK_V2 then
		return -- (B, 2026-12-18, RackV2) the viewer opens on the client; it buys through Remotes.RackShop
	end
	local parent = prompt.Parent
	local at = if parent and parent:IsA("BasePart") then parent.Position elseif parent and parent:IsA("Attachment") then parent.WorldPosition else nil
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not at or not root or not root:IsA("BasePart") or (root.Position - at).Magnitude > LoopConfig.InteractRange then
		return
	end
	local now = os.clock()
	if now - (lastRack[player] or 0) < 0.3 then
		return
	end
	lastRack[player] = now
	WeaponSystem.BuyOrEquip(player, prompt:GetAttribute("WeaponId"))
end)

RunService.Heartbeat:Connect(WeaponSystem.Step)
