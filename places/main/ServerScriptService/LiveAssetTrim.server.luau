--!strict
-- LiveAssetTrim (Agent B, 2026-12-19, pre-publish: no Update 1 on live; readiness blocker B2). NOT Update 1: a live-only
-- asset trim. Kept apart from Update1Gate on purpose: that script returns when Update1 is on, so from the update's publish
-- this would stop with it.
-- ReplicatedStorage/Assets/Sounds/GrabRustle1-4 (cash sound set A) are the user's private uploads: live clients log
-- "GrabRustle2 permission" errors (~161 a week) when MountainGrab's preload and ReplicatedFirst/WHLoading's preload ask
-- for them. The game plays set C (GrabSoundSet default "C"); set A is a Studio sound-lab choice. On a live server (never
-- in Studio), at its start before anyone joins, the four go to ServerStorage/LiveHiddenSounds, so clients never see them.
-- Every reader takes them by FindFirstChild and copes with none: MountainGrab (loadSounds -> an empty set A, playRustle and
-- playRemoteRustle return on an empty set, the preload lists only what is there), ClassReveal's sound() (Update 1 only),
-- SoundLab (Studio only).
local RunService = game:GetService("RunService")
if RunService:IsStudio() then
	return
end

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local assets = ReplicatedStorage:FindFirstChild("Assets")
local sounds = assets and assets:FindFirstChild("Sounds")
if not sounds then
	return
end
local box: Instance? = nil
for _, name in { "GrabRustle1", "GrabRustle2", "GrabRustle3", "GrabRustle4" } do
	local s = sounds:FindFirstChild(name)
	if s then
		if not box then
			local f = Instance.new("Folder")
			f.Name = "LiveHiddenSounds"
			f.Parent = ServerStorage
			box = f
		end
		s.Parent = box
	end
end
