--!strict
-- Retention (Agent A, 2026-12-12, record A-2026-12-12-retention-acquisition-prompts; user: "applica tutto, fallo in modo non
-- estremamente disturbante, devono essere introdotte in modo scorrevole col gameplay, tramite pop up ben fatti", then "per
-- aver messo il gioco tra i preferiti dai buff temporanei e fallo anche sapere nel pop up"; vault note "Weekend Heist -
-- Social Prompts"). The server half of the small touches that bring players back and bring friends in. Started by
-- ServerScriptService/RetentionService; numbers in ReplicatedStorage.Shared.RetentionConfig; the HUD chips and gift toasts
-- are StarterPlayerScripts/RetentionClient; the cards are SocialPrompts / SocialPromptClient.
--   * Store: DataStore "WH_Retention_v1" (Studio: "WH_Retention_v1_Studio"; no API access: memory only), key u_<UserId>:
--     { Day, Play, Gifts, FavOn, FavLeft, RefBy, RefPaid, RefPlay, Owed, AskDay, Asked }, and r_<UserId>: the referral mailbox
--   * Owed (review 2026-12-12): gems of a claim already written that could not be given (the player left or was being
--     teleported in between); paid at the next join, never lost.
--     { Friends, Count, Pending }. Every write is an UpdateAsync that MERGES (same day: the larger Play / Gifts; FavLeft:
--     the smaller once started; Asked: the union), so a lobby -> heist teleport that reads before the last server's write
--     lands loses nothing and repeats nothing. Saved every 60 s, on leaving and at BindToClose.
--   * (A, 2026-12-15, record A-2026-12-15-playtime-gifts) the heist's playtime gifts: Systems/PlaytimeGifts, started in
--     Retention.Start on buffRuns (RetentionConfig.HeistGifts). They replace the daily gifts below: Gifts.Minutes is empty,
--     so no GiftAt is published and RetentionClient's chip stays hidden (the daily code stays, unused).
--   * Playtime gifts: active play (moved within Gifts.IdleAfter s) counts per UTC day; when the next gift's minute is
--     reached the client claims it (Remotes.Retention "Gift", when no scene or window is up); the claim is written first
--     (Gifts = n only if it was below), then the gems are given (LoopState.AddCurrency, bought = true: never doubled).
--     Player attributes GiftPlay (s today), GiftAt (s of the next gift, nil = all done today), GiftGems (its gems).
--   * Favorite buff: Retention.GrantFavorite (SocialPrompts, after Roblox's favorite prompt succeeded or the game was a
--     favorite already): once per account (PlayerData Seen "FavBuff"), Favorite.Seconds of heist time at +TokenBonus
--     tokens, counted only while InGame. Player attribute FavBuffLeft (s).
--   * Friend crew bonus: in a heist (InGame), each Roblox friend among the other InGame players adds FriendBonus.PerFriend
--     tokens, at most Max (Player:IsFriendsWith, cached per pair). Player attributes FriendBonus (0.2 = +20%), FriendCount.
--     Tokens: one LoopState.AddStatBonus on "TokenBonus" (1 + favorite + friends), no LoopState change.
--   * Referral (Roblox's Referral Rewards): a NEW player (first real join, tutorial never done) whose join data names
--     ReferredByPlayerId keeps RefBy; once the tutorial is done, RefPaid is claimed in the store, the player gets
--     NewPlayerGems and the inviter's mailbox gets InviterGems (at most InviterCap friends ever), with a MessagingService
--     nudge ("WH_Referral") so an inviter who is online collects at once (else at the next join).
--   * WEEKEND RUSH: Saturday 00:00 to Monday 00:00 UTC. ReplicatedStorage attributes RushLive, RushStart, RushEnd; gems
--     earned in a heist x Weekend.GemMultiplier through ShopPerks.ExtraGemMultiplier.
--   * VICTORY like line: player attribute LikeLine = true from the Like.FromWin-th win on (read by Shared/ResultsPanel).
--   * Daily notification: dormant until RetentionConfig.Notify is filled in (Secret + MessageId); then a MemoryStore
--     sorted map of players who left with tomorrow's daily reward pending, sent once it is ready.
--   * Studio: ReplicatedStorage attributes DevRush = true (WEEKEND RUSH live now), DevReferredBy = <userId> (a referral
--     join), DevGiftFast = true (gift minutes become seconds).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DataStoreService = game:GetService("DataStoreService")
local MessagingService = game:GetService("MessagingService")
local MemoryStoreService = game:GetService("MemoryStoreService")
local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")

local Systems = script.Parent
local PlayerData = require(Systems:WaitForChild("PlayerData")) :: any
local LoopState = require(Systems:WaitForChild("LoopState")) :: any
local ShopPerks = require(Systems:WaitForChild("ShopPerks")) :: any
local Analytics = require(Systems:WaitForChild("Analytics")) :: any
local FreeBuffs = require(Systems:WaitForChild("FreeBuffs")) :: any -- (A, 2026-12-17) free token boosts: one at a time
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("RetentionConfig")) :: any
local TutorialConfig = require(Shared:WaitForChild("TutorialConfig")) :: any

local Retention = {}

local IS_STUDIO = RunService:IsStudio()
local STORE_NAME = if IS_STUDIO then "WH_Retention_v1_Studio" else "WH_Retention_v1"
local SAVE_EVERY = 60
local LOAD_DELAY = 1.5 -- s: the last server's leave write lands first (the merge covers the rest)
local FAV_FLAG = "FavBuff"
local FAV_DONE = "FavDone" -- SocialPrompts: favorited (or already a favorite)
local REF_TOPIC = "WH_Referral"

local store: DataStore? = nil
local memoryOnly = false
do
	local ok, s = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		store = s
	else
		memoryOnly = true
	end
end

type State = {
	Loaded: boolean,
	Day: number, Play: number, Gifts: number,
	FavOn: boolean, FavLeft: number,
	RefBy: number?, RefPaid: boolean,
	AskDay: number, Asked: { [string]: boolean },
	MovedAt: number, LastPos: Vector3?,
	Friends: number,
	Busy: boolean,
	Leaving: boolean,
	RefPlay: number, RefRetryAt: number, -- active seconds before the referral pays; next try after a failed write
	Owed: number, -- gems the store keeps for this player (paid in tick)
	ReadFailed: boolean, -- both reads failed: today's asks count as made (never a second card)
}
local states: { [Player]: State } = {}
local friendCache: { [string]: boolean } = {}

local function utcDay(): number
	return os.time() // 86400
end

local function num(v: any, d: number): number
	return if typeof(v) == "number" and v == v then v else d
end

local function call<T...>(fn: (T...) -> any, ...: T...): (boolean, any)
	if memoryOnly or not store then
		return false, "memory"
	end
	local last: any = nil
	for i = 1, 3 do
		local ok, r = pcall(fn, ...)
		if ok then
			return true, r
		end
		last = r
		if IS_STUDIO and typeof(r) == "string" and (r:find("StudioAccessToApisNotAllowed", 1, true) or r:find("403", 1, true)) then
			-- Studio without API access: this server keeps everything in memory. Never in a live server, where one error
			-- text holding "403" would stop every claim being saved (review 2026-12-12)
			memoryOnly = true
			return false, r
		end
		task.wait(i)
	end
	return false, last
end

-- the stored value with this server's state merged in (see the header)
local function merge(old: any, st: State): { [string]: any }
	local v: { [string]: any } = if type(old) == "table" then old else {}
	v.V = 1
	local vd = num(v.Day, 0)
	if vd == st.Day then
		v.Play = math.max(num(v.Play, 0), st.Play)
		v.Gifts = math.max(num(v.Gifts, 0), st.Gifts)
	elseif vd < st.Day then
		v.Day, v.Play, v.Gifts = st.Day, st.Play, st.Gifts
	end
	if st.FavOn then
		v.FavLeft = if v.FavOn == true then math.min(num(v.FavLeft, 0), st.FavLeft) else st.FavLeft
		v.FavOn = true
	end
	if st.RefBy and typeof(v.RefBy) ~= "number" then
		v.RefBy = st.RefBy
	end
	if st.RefPaid then
		v.RefPaid = true
	end
	if st.RefPlay > num(v.RefPlay, 0) then
		v.RefPlay = st.RefPlay
	end
	local ad = num(v.AskDay, 0)
	if ad == st.AskDay then
		local asked = if type(v.Asked) == "table" then v.Asked else {}
		for k in st.Asked do
			asked[k] = true
		end
		v.Asked = asked
	elseif ad < st.AskDay then
		local asked = {}
		for k in st.Asked do
			asked[k] = true
		end
		v.AskDay, v.Asked = st.AskDay, asked
	end
	return v
end

-- the other way: what the store knows that this server did not
local function adopt(v: any, st: State)
	if type(v) ~= "table" then
		return
	end
	local vd = num(v.Day, 0)
	if vd == st.Day then
		st.Play = math.max(st.Play, num(v.Play, 0))
		st.Gifts = math.max(st.Gifts, num(v.Gifts, 0))
	elseif vd > st.Day then
		st.Day, st.Play, st.Gifts = vd, num(v.Play, 0), num(v.Gifts, 0)
	end
	if v.FavOn == true then
		st.FavLeft = if st.FavOn then math.min(st.FavLeft, num(v.FavLeft, 0)) else num(v.FavLeft, 0)
		st.FavOn = true
	end
	if typeof(v.RefBy) == "number" and not st.RefBy then
		st.RefBy = v.RefBy
	end
	if v.RefPaid == true then
		st.RefPaid = true
	end
	st.RefPlay = math.max(st.RefPlay, num(v.RefPlay, 0))
	local ad = num(v.AskDay, 0)
	if ad == st.AskDay and type(v.Asked) == "table" then
		for k, on in v.Asked do
			if on == true and type(k) == "string" then
				st.Asked[k] = true
			end
		end
	elseif ad > st.AskDay then
		st.AskDay, st.Asked = ad, {}
		if type(v.Asked) == "table" then
			for k, on in v.Asked do
				if on == true and type(k) == "string" then
					st.Asked[k] = true
				end
			end
		end
	end
end

-- a merging write; extra(v) may change the merged value and returns true when this write did what it claims
local function write(player: Player, extra: ((v: { [string]: any }) -> boolean)?): boolean
	local st = states[player]
	if not st then
		return false
	end
	if memoryOnly or not store then
		if extra then
			local v = merge(nil, st)
			local did = extra(v)
			adopt(v, st)
			return did
		end
		return true
	end
	local did = false
	local key = "u_" .. player.UserId
	local ok, res = call(function()
		return (store :: DataStore):UpdateAsync(key, function(old)
			local v = merge(old, st)
			did = if extra then extra(v) else true
			return v, { player.UserId }
		end)
	end)
	if not ok then
		if memoryOnly and extra then
			local v = merge(nil, st)
			local d2 = extra(v)
			adopt(v, st)
			return d2
		end
		return false
	end
	adopt(res, st)
	return did
end

local function rollDay(st: State)
	local d = utcDay()
	if d ~= st.Day then
		st.Day, st.Play, st.Gifts = d, 0, 0
	end
	if d ~= st.AskDay then
		st.AskDay, st.Asked = d, {}
	end
end

local function giftMinutes(): { number }
	return Config.Gifts.Minutes
end

local function giftSeconds(i: number): number
	local m = giftMinutes()[i]
	if not m then
		return math.huge
	end
	local fast = IS_STUDIO and ReplicatedStorage:GetAttribute("DevGiftFast") == true
	return if fast then m * 6 else m * 60
end

local function publish(player: Player)
	local st = states[player]
	if not st or not player.Parent then
		return
	end
	local function set(k: string, v: any)
		if player:GetAttribute(k) ~= v then
			player:SetAttribute(k, v)
		end
	end
	if st.Loaded then
		local nextI = st.Gifts + 1
		local at = if giftMinutes()[nextI] then giftSeconds(nextI) else nil
		set("GiftPlay", math.floor(st.Play))
		set("GiftAt", at)
		set("GiftGems", if at then Config.Gifts.Gems[nextI] else nil)
	end
	set("FavBuffLeft", if st.FavOn and st.FavLeft > 0 then math.ceil(st.FavLeft) else nil)
	local fb = math.min(Config.FriendBonus.Max, st.Friends * Config.FriendBonus.PerFriend)
	set("FriendBonus", if fb > 0 then fb else nil)
	set("FriendCount", if st.Friends > 0 then st.Friends else nil)
end

local function inHeist(player: Player): boolean
	return player:GetAttribute("InGame") == true and player:GetAttribute("InLobby") ~= true
end

-- the favorite buff's clock: heist time really played, like the paid 2x boost (ShopPerks boostRuns, user "Sì, pausa"):
-- not once the heist is won, not in the victory scene, not in an event cutscene (review 2026-12-12)
local function buffRuns(player: Player): boolean
	if not inHeist(player) or LoopState.IsCompleted() or ReplicatedStorage:FindFirstChild("EndingScene") ~= nil then
		return false
	end
	local es = ReplicatedStorage:FindFirstChild("EventState")
	local at = es and es:GetAttribute("CutAt")
	local len = es and es:GetAttribute("CutLen")
	if typeof(at) == "number" and at > 0 and typeof(len) == "number" then
		local t = workspace:GetServerTimeNow()
		if t >= at and t <= at + len then
			return false
		end
	end
	return true
end

local function notify(player: Player, text: string, kind: string?)
	LoopState.Notify(player, text, kind or "good")
end

local remote: RemoteEvent? = nil

-- ===== weekend rush =====
local function rushWindow(now: number): (boolean, number, number)
	local d = now // 86400
	local wd = (d + 3) % 7 -- Monday 0 .. Sunday 6 (1970-01-01 was a Thursday)
	if IS_STUDIO and ReplicatedStorage:GetAttribute("DevRush") == true then
		return true, now - 60, now + 3600
	end
	if wd >= 5 then
		local start = (d - (wd - 5)) * 86400
		return true, start, start + 2 * 86400
	end
	local start = (d + (5 - wd)) * 86400
	return false, start, start + 2 * 86400
end

function Retention.RushLive(): boolean
	local live = rushWindow(os.time())
	return live
end

local function publishRush()
	local live, s, e = rushWindow(os.time())
	if ReplicatedStorage:GetAttribute("RushLive") ~= live then
		ReplicatedStorage:SetAttribute("RushLive", live)
	end
	if ReplicatedStorage:GetAttribute("RushStart") ~= s then
		ReplicatedStorage:SetAttribute("RushStart", s)
	end
	if ReplicatedStorage:GetAttribute("RushEnd") ~= e then
		ReplicatedStorage:SetAttribute("RushEnd", e)
	end
end

-- ===== friends in the crew =====
local function pairKey(a: number, b: number): string
	return if a < b then a .. "_" .. b else b .. "_" .. a
end

local refreshFriends: () -> ()
local friendRetry = false
local function areFriends(a: Player, b: Player): boolean
	local k = pairKey(a.UserId, b.UserId)
	local c = friendCache[k]
	if c ~= nil then
		return c
	end
	local ok, r = pcall(function()
		return a:IsFriendsWith(b.UserId)
	end)
	if not ok then
		-- not cached: asked again in 20 s (a heist sets InGame once, so no later change would ask; review 2026-12-12)
		if not friendRetry then
			friendRetry = true
			task.delay(20, function()
				friendRetry = false
				refreshFriends()
			end)
		end
		return false
	end
	friendCache[k] = r == true
	return r == true
end

local friendsBusy = false
local friendsAgain = false
function refreshFriends() -- (declared above areFriends)
	if friendsBusy then
		friendsAgain = true
		return
	end
	friendsBusy = true
	repeat
		friendsAgain = false
		local crew: { Player } = {}
		for _, p in Players:GetPlayers() do
			if inHeist(p) then
				table.insert(crew, p)
			end
		end
		for _, p in Players:GetPlayers() do
			local st = states[p]
			if st then
				local n = 0
				if inHeist(p) then
					for _, o in crew do
						if o ~= p and o.Parent and areFriends(p, o) then
							n += 1
						end
					end
				end
				if st.Friends ~= n then
					st.Friends = n
					publish(p)
				end
			end
		end
	until not friendsAgain
	friendsBusy = false
end

-- ===== gems for a claim already written (review 2026-12-12) =====
-- the store keeps gems that could not be given: the player left, or PlayerData released the save for a teleport
local function owe(uid: number, gems: number)
	if gems <= 0 or memoryOnly or not store then
		return
	end
	task.spawn(call, function()
		return (store :: DataStore):UpdateAsync("u_" .. uid, function(old)
			local v: { [string]: any } = if type(old) == "table" then old else { V = 1 }
			v.Owed = math.clamp(math.floor(num(v.Owed, 0) + gems), 0, 100000)
			return v, { uid }
		end)
	end)
end

-- gives the gems now when the player can still take them, else owes them; returns the gems given
local function give(player: Player, gems: number): number
	if gems <= 0 then
		return 0
	end
	if player.Parent and LoopState.GetPlayer(player) and PlayerData.CanSpend(player) then
		local added = LoopState.AddCurrency(player, 0, gems, true)
		if added > 0 then
			return added
		end
	end
	owe(player.UserId, gems)
	return 0
end

local function payOwed(player: Player)
	local st = states[player]
	if not st or st.Busy or memoryOnly or not store then
		return
	end
	if not LoopState.GetPlayer(player) or not PlayerData.CanSpend(player) then
		return
	end
	st.Busy = true
	st.Owed = 0
	local amount = 0
	local ok = call(function()
		return (store :: DataStore):UpdateAsync("u_" .. player.UserId, function(old)
			amount = 0
			if type(old) ~= "table" or num(old.Owed, 0) <= 0 then
				return nil -- nothing owed: no write
			end
			amount = math.clamp(math.floor(num(old.Owed, 0)), 0, 100000)
			old.Owed = nil
			return old, { player.UserId }
		end)
	end)
	if ok and amount > 0 then
		local added = give(player, amount)
		if added > 0 then
			notify(player, string.format("+%d GEMS FROM LAST TIME", added), "good")
		end
	end
	st.Busy = false
end

local function refSeconds(): number
	local fast = IS_STUDIO and ReplicatedStorage:GetAttribute("DevGiftFast") == true
	return if fast then 30 else num(Config.Referral.PlaySeconds, 600)
end

-- ===== referral =====
local function profileOf(player: Player): any
	return PlayerData.Get(player)
end

local function tutorialDone(player: Player): boolean
	local p = profileOf(player)
	return p ~= nil and num(p.Tutorial, 0) >= num(TutorialConfig.Version, 1)
end

local function firstVisit(player: Player): boolean
	local p = profileOf(player)
	return p ~= nil and num(p.Joins, 0) == 1 and num(p.Tutorial, 0) == 0
end

local function referredBy(player: Player): number?
	if IS_STUDIO then
		local dev = ReplicatedStorage:GetAttribute("DevReferredBy")
		if typeof(dev) == "number" and dev > 0 then
			return dev
		end
	end
	local ok, jd = pcall(function()
		return player:GetJoinData()
	end)
	local r = if ok and type(jd) == "table" then jd.ReferredByPlayerId else nil
	return if typeof(r) == "number" and r > 0 then r else nil
end

local function nameOf(uid: number): string
	local p = Players:GetPlayerByUserId(uid)
	if p then
		return p.DisplayName
	end
	local ok, n = pcall(function()
		return Players:GetNameFromUserIdAsync(uid)
	end)
	return if ok and typeof(n) == "string" then n else "A FRIEND"
end

-- the inviter's side: take what the mailbox holds, give it
local function collect(player: Player)
	local st = states[player]
	if not st or not LoopState.GetPlayer(player) or not PlayerData.CanSpend(player) then
		return
	end
	local taken: { any } = {}
	if memoryOnly or not store then
		return
	end
	local ok = call(function()
		return (store :: DataStore):UpdateAsync("r_" .. player.UserId, function(old)
			if type(old) ~= "table" or type(old.Pending) ~= "table" or #old.Pending == 0 then
				taken = {}
				return nil -- nothing to take: no write
			end
			taken = old.Pending
			old.Pending = {}
			return old, { player.UserId }
		end)
	end)
	if not ok then
		return
	end
	-- one grant for everything taken (one at a time, a leave or teleport between them lost the rest: review 2026-12-12)
	local total, names = 0, {}
	for _, e in taken do
		if type(e) == "table" then
			local gems = math.clamp(math.floor(num(e.Gems, 0)), 0, 10000)
			if gems > 0 then
				total += gems
				table.insert(names, string.upper(tostring(e.Name or "A FRIEND")))
				Analytics.Custom(player, "Referral", { "InviterPaid", gems })
			end
		end
	end
	if total > 0 then
		local added = give(player, total)
		if added > 0 then
			local who = if #names == 1 then names[1] .. " JOINED YOUR CREW!" else #names .. " FRIENDS JOINED YOUR CREW!"
			notify(player, string.format("+%d GEMS: %s", added, who), "good")
		end
	end
end

local function payReferral(player: Player)
	local st = states[player]
	if not st or st.Busy or st.RefPaid or not st.RefBy then
		return
	end
	if not LoopState.GetPlayer(player) or not PlayerData.CanSpend(player) then
		return
	end
	st.Busy = true
	local inviter = st.RefBy :: number
	-- 1. the inviter's credit first. It is idempotent (Friends[k]), so a failure is simply tried again later; claiming
	-- RefPaid first left the inviter unpaid for good after one failed write (review 2026-12-12)
	local credited = false
	local done = memoryOnly or not store
	if not done then
		done = call(function()
			return (store :: DataStore):UpdateAsync("r_" .. inviter, function(old)
				local m: { [string]: any } = if type(old) == "table" then old else {}
				m.Friends = if type(m.Friends) == "table" then m.Friends else {}
				m.Pending = if type(m.Pending) == "table" then m.Pending else {}
				m.Count = num(m.Count, 0)
				local k = tostring(player.UserId)
				if m.Friends[k] or m.Count >= Config.Referral.InviterCap then
					credited = false
					return nil
				end
				m.Friends[k] = true
				m.Count += 1
				table.insert(m.Pending, { Id = player.UserId, Name = player.DisplayName, Gems = Config.Referral.InviterGems })
				credited = true
				return m, { inviter }
			end)
		end)
	end
	if not done then
		st.RefRetryAt = os.clock() + 60
		st.Busy = false
		return
	end
	-- 2. the new player's claim, then the gems
	local claimed = write(player, function(v)
		if v.RefPaid == true then
			return false
		end
		v.RefPaid = true
		return true
	end)
	if claimed then
		st.RefPaid = true
		local gems = Config.Referral.NewPlayerGems
		local added = give(player, gems)
		if added > 0 then
			notify(player, string.format("+%d GEMS: WELCOME, FRIEND OF %s!", added, string.upper(nameOf(inviter))), "good")
		end
		Analytics.Custom(player, "Referral", { "NewPlayerPaid", gems })
	elseif not st.RefPaid then
		st.RefRetryAt = os.clock() + 60
	end
	if credited then
		local here = Players:GetPlayerByUserId(inviter)
		if here then
			task.spawn(collect, here)
		else
			pcall(function()
				MessagingService:PublishAsync(REF_TOPIC, inviter)
			end)
		end
	end
	st.Busy = false
end

-- ===== gifts =====
local function claimGift(player: Player)
	local st = states[player]
	if not st or not st.Loaded or st.Busy then
		return
	end
	rollDay(st)
	local i = st.Gifts + 1
	if not giftMinutes()[i] or st.Play < giftSeconds(i) then
		return
	end
	if not LoopState.GetPlayer(player) or not PlayerData.CanSpend(player) then
		return
	end
	st.Busy = true
	local day = st.Day
	local ok = write(player, function(v)
		if num(v.Day, 0) ~= day or num(v.Gifts, 0) >= i then
			return false
		end
		v.Gifts = i
		return true
	end)
	if ok then
		st.Gifts = math.max(st.Gifts, i)
		local gems = Config.Gifts.Gems[i] or 0
		local added = give(player, gems)
		if remote and added > 0 and player.Parent then
			(remote :: RemoteEvent):FireClient(player, "Gift", i, added)
		end
		Analytics.Custom(player, "PlaytimeGift", { i, added })
	end
	st.Busy = false
	publish(player)
end

-- ===== favorite buff =====
-- once per account; true when the buff was given now
function Retention.GrantFavorite(player: Player): boolean
	local st = states[player]
	if not st or PlayerData.IsSeen(player, FAV_FLAG) then
		return false
	end
	local mode = PlayerData.Mode(player)
	if mode ~= "Cloud" and mode ~= "Memory" then
		return false
	end
	if not PlayerData.MarkSeen(player, FAV_FLAG) then
		return false
	end
	st.FavOn = true
	st.FavLeft = Config.Favorite.Seconds
	task.spawn(write, player)
	publish(player)
	if remote then
		(remote :: RemoteEvent):FireClient(player, "FavBuff", Config.Favorite.TokenBonus, Config.Favorite.Seconds)
	end
	Analytics.Custom(player, "FavoriteBuff", { "Given" })
	return true
end

-- ===== the daily asks (the lobby cards) =====
function Retention.WaitLoaded(player: Player, timeout: number): boolean
	local stop = os.clock() + timeout
	while player.Parent and os.clock() < stop do
		local st = states[player]
		if st and st.Loaded then
			return true
		end
		task.wait(0.25)
	end
	local st = states[player]
	return st ~= nil and st.Loaded
end

function Retention.AskedToday(player: Player, key: string): boolean
	local st = states[player]
	if not st or st.ReadFailed then
		return true
	end
	rollDay(st)
	return st.Asked[key] == true
end

function Retention.MarkAsked(player: Player, key: string)
	local st = states[player]
	if not st then
		return
	end
	rollDay(st)
	st.Asked[key] = true
	task.spawn(write, player)
end

-- ===== daily notification (dormant until configured) =====
local notifyOn = Config.Notify.Enabled == true and Config.Notify.Secret ~= "" and Config.Notify.MessageId ~= ""
local dueMap: MemoryStoreSortedMap? = nil
if notifyOn then
	local ok, m = pcall(function()
		return MemoryStoreService:GetSortedMap("WH_NotifyDue")
	end)
	dueMap = if ok then m else nil
end

local function sendNotification(uid: number, day: number): boolean
	local okS, secret = pcall(function()
		return HttpService:GetSecret(Config.Notify.Secret)
	end)
	if not okS then
		return false
	end
	local body = HttpService:JSONEncode({
		source = { universe = "universes/" .. tostring(game.GameId) },
		payload = {
			message_id = Config.Notify.MessageId,
			type = "MOMENT",
			parameters = { day = { string_value = tostring(day) } },
			join_experience = { launch_data = "daily" },
			analytics_data = { category = "DailyReady" },
		},
	})
	local ok, res = pcall(function()
		return HttpService:RequestAsync({
			Url = "https://apis.roblox.com/cloud/v2/users/" .. uid .. "/notifications",
			Method = "POST",
			Headers = { ["x-api-key"] = secret :: any, ["Content-Type"] = "application/json" },
			Body = body,
		})
	end)
	return ok and type(res) == "table" and res.Success == true
end

local function notifyLoop()
	local map = dueMap
	if not map then
		return
	end
	while true do
		task.wait(55 + math.random() * 10)
		local okR, items = pcall(function()
			return map:GetRangeAsync(Enum.SortDirection.Ascending, 20, nil, { sortKey = os.time() })
		end)
		if okR and type(items) == "table" then
			for _, it in items do
				local key = it.key
				local mine = false
				pcall(function()
					map:UpdateAsync(key, function(old: any)
						if type(old) ~= "table" or old.Claimed then
							return nil
						end
						old.Claimed = game.JobId
						mine = true
						return old
					end, 600)
				end)
				if mine then
					local uid = tonumber(key)
					local day = if type(it.value) == "table" then num(it.value.Day, 0) else 0
					if uid and not Players:GetPlayerByUserId(uid) then
						sendNotification(uid, day)
					end
					pcall(function()
						map:RemoveAsync(key)
					end)
				end
			end
		end
	end
end

-- ===== players =====
local function load(player: Player)
	local st: State = {
		Loaded = false, Day = utcDay(), Play = 0, Gifts = 0, FavOn = false, FavLeft = 0, RefBy = nil, RefPaid = false,
		AskDay = utcDay(), Asked = {}, MovedAt = os.clock(), LastPos = nil, Friends = 0, Busy = false, Leaving = false,
		RefPlay = 0, RefRetryAt = 0, Owed = 0, ReadFailed = false,
	}
	states[player] = st
	task.wait(LOAD_DELAY)
	if not player.Parent then
		return
	end
	if not memoryOnly and store then
		local ok, v = call(function()
			return (store :: DataStore):GetAsync("u_" .. player.UserId)
		end)
		if not ok and not memoryOnly then
			task.wait(5) -- one more try; after that the merge on the next write keeps what the store has
			ok, v = call(function()
				return (store :: DataStore):GetAsync("u_" .. player.UserId)
			end)
			st.ReadFailed = not ok and not memoryOnly -- today's asks unknown: count them as made (review 2026-12-12)
		end
		if ok then
			adopt(v, st)
			if type(v) == "table" then
				st.Owed = math.max(0, num(v.Owed, 0))
			end
		end
	end
	rollDay(st)
	st.Loaded = true
	-- a new player who came from a friend's invite
	local mode = PlayerData.WaitForLoad(player, 20)
	if (mode == "Cloud" or mode == "Memory") and not st.RefBy then
		local ref = referredBy(player)
		local devRef = IS_STUDIO and ReplicatedStorage:GetAttribute("DevReferredBy") ~= nil
		if ref and ref ~= player.UserId and (firstVisit(player) or devRef) then
			st.RefBy = ref
			task.spawn(write, player)
			Analytics.Custom(player, "Referral", { "Joined" })
		end
	end
	-- a favorite from before the buff existed: the buff now (once)
	if (mode == "Cloud" or mode == "Memory") and PlayerData.IsSeen(player, FAV_DONE) and not PlayerData.IsSeen(player, FAV_FLAG) then
		task.delay(8, function()
			if player.Parent then
				Retention.GrantFavorite(player) -- RetentionClient says thanks (the "FavBuff" message)
			end
		end)
	end
	-- the like line on VICTORY: from the FromWin-th win (this heist's win would be the next one)
	local stats = PlayerData.GetStats(player)
	if type(stats) == "table" and num(stats.HeistsWon, 0) + 1 >= Config.Like.FromWin then
		player:SetAttribute("LikeLine", true)
	end
	publish(player)
	task.spawn(collect, player)
	if dueMap then
		pcall(function()
			(dueMap :: MemoryStoreSortedMap):RemoveAsync(tostring(player.UserId))
		end)
	end
end

local function leave(player: Player)
	local st = states[player]
	if not st then
		return
	end
	st.Leaving = true
	if st.Loaded then
		write(player)
	end
	if dueMap and player:GetAttribute("DailyReady") == false then
		local reset = player:GetAttribute("DailyReset")
		local day = player:GetAttribute("DailyDay")
		if typeof(reset) == "number" then
			pcall(function()
				(dueMap :: MemoryStoreSortedMap):SetAsync(tostring(player.UserId), { Day = num(day, 0) }, 2 * 86400, reset + 300)
			end)
		end
	end
	states[player] = nil
end

-- one second of the clock: active play, the favorite buff, the gifts and the referral check
local function tick(player: Player, st: State)
	rollDay(st)
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		local pos = root.Position
		if not st.LastPos or (pos - (st.LastPos :: Vector3)).Magnitude > 1 then
			st.MovedAt = os.clock()
		end
		st.LastPos = pos
	end
	local active = os.clock() - st.MovedAt < Config.Gifts.IdleAfter
	if st.Loaded and active and giftMinutes()[st.Gifts + 1] then
		st.Play += 1
	end
	-- (A, 2026-12-17, record A-2026-12-17-rebalance-length) FAVORITE waits while another free token boost runs (FreeBuffs)
	if st.FavOn and st.FavLeft > 0 and buffRuns(player) and FreeBuffs.Runs(player, "Token", "Favorite") then
		st.FavLeft = math.max(0, st.FavLeft - 1)
	end
	if st.Loaded and st.RefBy and not st.RefPaid then
		if active then
			st.RefPlay += 1
		end
		if not st.Busy and os.clock() >= st.RefRetryAt and st.RefPlay >= refSeconds() and tutorialDone(player) then
			task.spawn(payReferral, player)
		end
	end
	if st.Loaded and st.Owed > 0 and not st.Busy then
		task.spawn(payOwed, player)
	end
	publish(player)
end

function Retention.Start()
	local r = Instance.new("RemoteEvent")
	r.Name = "Retention"
	r.Parent = ReplicatedStorage:WaitForChild("Remotes", math.huge)
	remote = r
	local lastAsk: { [Player]: number } = {}
	r.OnServerEvent:Connect(function(player: Player, what: any)
		local now = os.clock()
		if now - (lastAsk[player] or -math.huge) < 0.5 then
			return
		end
		lastAsk[player] = now
		if what == "Gift" then
			task.spawn(claimGift, player)
		end
	end)

	-- (A, 2026-12-17, record A-2026-12-17-rebalance-length) FAVORITE is a free token boost: with the gift's 2x or a bonus
	-- quest's TOKENS boost only the stronger runs, the other waits with its time (the friends' bonus is not timed: kept)
	FreeBuffs.Register("Token", "Favorite", function(player: Player): number
		local st = states[player]
		return if st and st.FavOn and st.FavLeft > 0 and inHeist(player) then 1 + Config.Favorite.TokenBonus else 1
	end)
	-- tokens: favorite buff + friends, one multiplier
	LoopState.AddStatBonus(function(player: Player, stat: string): number
		if stat ~= "TokenBonus" then
			return 1
		end
		local st = states[player]
		if not st or not inHeist(player) then
			return 1
		end
		local m = 1
		if st.FavOn and st.FavLeft > 0 and FreeBuffs.Runs(player, "Token", "Favorite") then
			m += Config.Favorite.TokenBonus
		end
		m += math.min(Config.FriendBonus.Max, st.Friends * Config.FriendBonus.PerFriend)
		return m
	end)
	-- WEEKEND RUSH gems
	ShopPerks.ExtraGemMultiplier = function(player: Player): number
		return if Retention.RushLive() and inHeist(player) then Config.Weekend.GemMultiplier else 1
	end
	-- (A, 2026-12-15, record A-2026-12-15-playtime-gifts) the heist's playtime gifts, on this buff clock (never blocks or
	-- breaks the rest of Retention)
	task.spawn(function()
		local ok, err = pcall(function()
			(require(Systems:WaitForChild("PlaytimeGifts")) :: any).Start(buffRuns)
		end)
		if not ok then
			warn("[Retention] PlaytimeGifts did not start: " .. tostring(err))
		end
	end)

	local function added(player: Player)
		task.spawn(load, player)
		player:GetAttributeChangedSignal("InGame"):Connect(function()
			task.spawn(refreshFriends)
		end)
		task.spawn(refreshFriends)
	end
	Players.PlayerAdded:Connect(added)
	for _, p in Players:GetPlayers() do
		added(p)
	end
	Players.PlayerRemoving:Connect(function(p)
		lastAsk[p] = nil
		leave(p)
		for k in friendCache do
			local a, b = k:match("^(%d+)_(%d+)$")
			if a == tostring(p.UserId) or b == tostring(p.UserId) then
				friendCache[k] = nil
			end
		end
		task.spawn(refreshFriends)
	end)
	game:BindToClose(function()
		local n = 0
		for p in states do
			n += 1
			task.spawn(function()
				write(p)
				n -= 1
			end)
		end
		local stop = os.clock() + 8
		while n > 0 and os.clock() < stop do
			task.wait(0.1)
		end
	end)

	pcall(function()
		MessagingService:SubscribeAsync(REF_TOPIC, function(msg)
			local uid = tonumber(msg.Data)
			local p = if uid then Players:GetPlayerByUserId(uid) else nil
			if p then
				task.spawn(collect, p)
			end
		end)
	end)

	task.spawn(function()
		local saveAt: { [Player]: number } = {}
		while true do
			task.wait(1)
			publishRush()
			for p, st in states do
				if p.Parent and not st.Leaving then
					tick(p, st)
					if st.Loaded and os.clock() - (saveAt[p] or os.clock()) >= SAVE_EVERY then
						saveAt[p] = os.clock()
						task.spawn(write, p)
					elseif not saveAt[p] then
						saveAt[p] = os.clock()
					end
				end
			end
			for p in saveAt do
				if not states[p] then
					saveAt[p] = nil
				end
			end
		end
	end)
	if dueMap then
		task.spawn(notifyLoop)
	end
end

return Retention
