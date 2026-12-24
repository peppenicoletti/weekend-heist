--!nonstrict
-- XmasClient (Agent A, 2026-12-18, record A-2026-12-18-xu18-19-xmas-ui; mockups weekend-heist/workshop/review/ui s2, s3, s6):
-- binds the Christmas guis built by FolkXmasUI into StarterGui: WH_LobbyCrates (the crate window; CrateWindow), WH_XmasTile
-- (the lobby tile beside PLAY; XmasTile), WH_XmasBanner (the end-of-event banner; XmasBanner) and WH_XmasHud (the Blitz timer
-- and cane chip; BlitzChip). Everything reads ReplicatedStorage/Shared/XmasUI/XmasUiData only: the server's odds, prices and
-- results, never a roll of its own. GATE FIRST: with ReleaseFlags.Update1 false nothing of this exists: the player's copies
-- of the four guis are destroyed and nothing is bound.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local Flags = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ReleaseFlags"))
local NAMES = { "WH_LobbyCrates", "WH_XmasTile", "WH_XmasBanner", "WH_XmasHud" }
local playerGui = player:WaitForChild("PlayerGui")

if not Flags.Update1 then
	for _, n in ipairs(NAMES) do
		local g = playerGui:FindFirstChild(n)
		if g then
			g:Destroy()
		end
	end
	-- (a copy that arrives later goes too)
	playerGui.ChildAdded:Connect(function(c)
		if table.find(NAMES, c.Name) then
			c:Destroy()
		end
	end)
	return
end

local function load(name: string): any
	local m = script:FindFirstChild(name)
	if not m then
		warn("XmasClient: missing module " .. name)
		return nil
	end
	local ok, res = pcall(require, m)
	if not ok then
		warn("XmasClient: " .. name .. " failed to load: " .. tostring(res))
		return nil
	end
	return res
end
local function gui(name: string): ScreenGui?
	return playerGui:WaitForChild(name, 30) :: any
end
local function start(mod: any, ...)
	if mod then
		local ok, err = pcall(mod.start, ...)
		if not ok then
			warn("XmasClient: start failed: " .. tostring(err))
		end
	end
end

local crates = load("CrateWindow")
local gCrates = gui("WH_LobbyCrates")
if crates and gCrates then
	start(crates, gCrates)
else
	crates = nil -- (review 2026-12-18) no crate window: the tile and the banner stay off too (they would open nothing)
end
local tile, banner, chip = load("XmasTile"), load("XmasBanner"), load("BlitzChip")
local gTile, gBanner, gHud = gui("WH_XmasTile"), gui("WH_XmasBanner"), gui("WH_XmasHud")
if gTile and crates then
	start(tile, gTile, crates)
end
if gBanner and crates then
	start(banner, gBanner, crates)
end
if gHud then
	start(chip, gHud)
end
