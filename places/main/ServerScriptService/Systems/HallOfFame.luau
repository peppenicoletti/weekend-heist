--!strict
-- HallOfFame (Agent B, 2026-11-29, record B-2026-11-29-hall-of-fame-crew-return): the fastest wins, for the lobby board.
-- User 2026-11-29: "aggiungere una classifica alla lobby con il best time".
--   * One OrderedDataStore per difficulty and crew type: "WH_BestTime_v1_<Difficulty>_<Solo|Crew>" (Solo = a crew of 1,
--     Crew = 2-4), "_Studio" added in Studio unless ServerStorage DevLiveData. Key "u_<UserId>", value = whole seconds;
--     a post is kept only when faster than the player's posted time.
--   * Submit(player, diff, size, seconds): from CrewStats at a win, only when it is the player's new best. Never for a test
--     heist (ServerStorage WH_TestHeist) or a test / DEV tester (WH_TestTester, WH_DevTester).
--   * Start() (HallOfFameService, lobby servers): reads the top Top of every board every Refresh s and publishes it as JSON on
--     the ReplicatedStorage folder HallOfFame (attribute "<Difficulty>_<Kind>" = [{ u = userId, n = display name, t = s }]).

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local UserService = game:GetService("UserService")

local DifficultyConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("DifficultyConfig"))

local HallOfFame = {}

HallOfFame.Kinds = { "Solo", "Crew" }
HallOfFame.Top = 10
HallOfFame.Refresh = 120 -- s between two reads of the boards

local LIVE = not RunService:IsStudio() or ServerStorage:GetAttribute("DevLiveData") == true
local SUFFIX = if LIVE then "" else "_Studio"

local stores: { [string]: OrderedDataStore } = {}
local function storeFor(diff: string, kind: string): OrderedDataStore
	local name = "WH_BestTime_v1_" .. diff .. "_" .. kind .. SUFFIX
	local s = stores[name]
	if not s then
		s = DataStoreService:GetOrderedDataStore(name)
		stores[name] = s
	end
	return s
end

function HallOfFame.KindFor(size: number): string
	return if size <= 1 then "Solo" else "Crew"
end

function HallOfFame.Submit(player: Player, diff: string, size: number, seconds: number)
	if not DifficultyConfig.ById[diff] or typeof(seconds) ~= "number" or seconds < 1 or seconds ~= seconds then
		return
	end
	if ServerStorage:GetAttribute("WH_TestHeist") == true or player:GetAttribute("WH_TestTester") == true or player:GetAttribute("WH_DevTester") == true then
		return -- test heists and testers never post
	end
	local value = math.max(1, math.floor(seconds))
	local key = "u_" .. player.UserId
	local store = storeFor(diff, HallOfFame.KindFor(size))
	task.spawn(function()
		for try = 1, 3 do
			local ok, err = pcall(function()
				store:UpdateAsync(key, function(old: any)
					if typeof(old) == "number" and old <= value then
						return nil -- the posted time is already as fast
					end
					return value
				end)
			end)
			if ok then
				return
			end
			warn("[HallOfFame] post failed (try " .. try .. "): " .. tostring(err))
			task.wait(try * 2)
		end
	end)
end

local names: { [number]: string } = {}
local function resolveNames(ids: { number })
	local missing = {}
	for _, id in ids do
		if not names[id] then
			table.insert(missing, id)
		end
	end
	if #missing == 0 then
		return
	end
	local ok, infos = pcall(function()
		return UserService:GetUserInfosByUserIdsAsync(missing)
	end)
	if ok and type(infos) == "table" then
		for _, info in infos do
			names[info.Id] = info.DisplayName
		end
	end
end

local folder: Folder? = nil
function HallOfFame.RefreshNow()
	local f = folder
	if not f then
		return
	end
	for _, d in DifficultyConfig.Difficulties do
		for _, kind in HallOfFame.Kinds do
			local ok, pages = pcall(function()
				return storeFor(d.Id, kind):GetSortedAsync(true, HallOfFame.Top, 1)
			end)
			if ok and pages then
				local rows = {}
				local ids = {}
				for _, entry in (pages :: any):GetCurrentPage() do
					local uid = tonumber(string.match(entry.key, "^u_(%d+)$"))
					if uid then
						table.insert(rows, { u = uid, t = entry.value })
						table.insert(ids, uid)
					end
				end
				resolveNames(ids)
				for _, r in rows do
					r.n = names[r.u] or ("Player " .. r.u)
				end
				f:SetAttribute(d.Id .. "_" .. kind, HttpService:JSONEncode(rows))
			end
		end
	end
	f:SetAttribute("UpdatedAt", os.time())
end

function HallOfFame.Start()
	local f = ReplicatedStorage:FindFirstChild("HallOfFame") :: Folder?
	if not f then
		local n = Instance.new("Folder")
		n.Name = "HallOfFame"
		n.Parent = ReplicatedStorage
		f = n
	end
	folder = f
	task.spawn(function()
		while true do
			HallOfFame.RefreshNow()
			task.wait(HallOfFame.Refresh)
		end
	end)
end

return HallOfFame
