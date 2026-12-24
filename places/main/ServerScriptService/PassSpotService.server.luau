--!strict
-- PassSpotService (Agent A, 2026-12-03, record A-2026-12-03-four-adjustments): the game-pass podiums in the world.
-- User 2026-12-03: "place strategic places for gamepasses around the map too, like they do in popular games"; the 7 spots
-- were approved on the map ("Yes, all 7 spots"): in the heist AUTO GRAB and FAST LEGS by the vault door, AUTO BURN and
-- 2x TOKENS by the burn machine, BIG BAG in front of the equipment wall; in the lobby the featured offer (STARTER PACK,
-- then HIGH ROLLER) and VIP by the heist pads.
--   * A podium is a Model tagged "PassSpot" (attribute PassKey) in Workspace/Casino/Map/PassSpots or
--     Workspace/Lobby/PassSpots, built in Edit with its ProximityPrompt (attribute PassSpot) on Anchor.PromptAt.
--   * Pressing it opens Roblox's pass prompt after the same checks as RobuxShopService's "Buy" for a pass (on sale, not
--     owned, a bundle not fully owned); a refusal goes out on Remotes.RobuxShop as "Refused" (RobuxShopClient shows it).
--     The pass is granted by RobuxShopService's PromptGamePassPurchaseFinished, as for the shop window: nothing here
--     grants anything.
--   * PassKey "Featured": the first of FEATURED the player does not own (all owned: the last one).
--   * StarterPlayerScripts/PassSpotClient draws the floating cards, turns the medallions and switches the prompt off
--     (on that client) for an owned pass, in menus, cutscenes and the tutorial.
--   * (A, 2026-12-07, record A-2026-12-07-pass-stand-ui; user: "interagibili da piu lontano", no Roblox prompt, a
--     self-made UI) the prompts are Style Custom with a reach of 14 studs: the card's own BUY button (E, gamepad X, tap,
--     click) triggers them. The range check here follows the prompt's own MaxActivationDistance plus LAG.

local Players = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("RobuxShopConfig")) :: any
local ShopPrice = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ShopPrice")) :: any -- (A, 2026-12-13) TOKEN LEVELS

local FEATURED = { "StarterPack", "HighRoller" } -- the order of RobuxShopConfig.Featured, without VIP (it has its own podium)
local LAG = 5 -- studs past the prompt's own reach (MaxActivationDistance, 14 since 2026-12-07) allowed for lag
local lastAsk: { [Player]: number } = {}

local remote: RemoteEvent? = nil
task.spawn(function()
	local remotes = ReplicatedStorage:WaitForChild("Remotes", 60)
	local r = remotes and remotes:WaitForChild("RobuxShop", 60)
	if r and r:IsA("RemoteEvent") then
		remote = r
	end
end)

local function refuse(player: Player, text: string)
	local r = remote
	if r then
		r:FireClient(player, "Refused", text)
	end
end

local function owns(player: Player, key: string): boolean
	return player:GetAttribute("Pass_" .. key) == true
end

-- a bundle whose every pass is already owned would give nothing
local function bundleOwned(player: Player, item: any): boolean
	if not item.Includes then
		return false
	end
	for _, key in item.Includes do
		if not owns(player, key) then
			return false
		end
	end
	return true
end

local function resolve(player: Player, key: string): string
	-- (A, 2026-12-13, record A-2026-12-13-token-pass-levels) the TOKEN LEVELS case sells this player's next level (all 5
	-- owned: the last one, which is refused as owned)
	local family = Config.ByKey[key]
	if family and family.Levels then
		return ShopPrice.NextTokenKey(player) or family.Levels[#family.Levels]
	end
	if key ~= "Featured" then
		return key
	end
	for _, k in FEATURED do
		local item = Config.ByKey[k]
		if item and Config.OnSale(item) and not owns(player, k) and not bundleOwned(player, item) then
			return k
		end
	end
	return FEATURED[#FEATURED]
end

ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, player: Player)
	if prompt:GetAttribute("PassSpot") ~= true then
		return
	end
	local spot = prompt:FindFirstAncestorWhichIsA("Model")
	local key = spot and spot:GetAttribute("PassKey")
	if typeof(key) ~= "string" then
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local at = prompt.Parent
	local pos = if at and at:IsA("Attachment") then at.WorldPosition elseif at and at:IsA("BasePart") then at.Position else nil
	if not root or not root:IsA("BasePart") or not pos or (root.Position - pos).Magnitude > prompt.MaxActivationDistance + LAG then
		return
	end
	local now = os.clock()
	if now - (lastAsk[player] or -math.huge) < 1 then
		return
	end
	lastAsk[player] = now
	local item = Config.ByKey[resolve(player, key)]
	if not item or item.Kind ~= "Pass" or not Config.OnSale(item) then
		refuse(player, "Not for sale yet")
		return
	end
	if owns(player, item.Key) then
		refuse(player, "You already own it")
		return
	end
	if bundleOwned(player, item) then
		refuse(player, "You own every pass in it")
		return
	end
	local ok, err = pcall(MarketplaceService.PromptGamePassPurchase, MarketplaceService, player, item.Id)
	if not ok then
		warn("PassSpotService: the pass prompt did not open:", err)
		refuse(player, "The purchase window could not open")
	end
end)

Players.PlayerRemoving:Connect(function(p: Player)
	lastAsk[p] = nil
end)
