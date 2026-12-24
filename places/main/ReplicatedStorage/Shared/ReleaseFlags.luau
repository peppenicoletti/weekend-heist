--!strict
-- ReleaseFlags (Agent B, 2026-12-17, record B-2026-12-17-update1-gate; user: "visto che l'agente A deve pubblicare dei fix,
-- fai in modo che le robe che verranno aggiunte nell'update 1 come le classi non vengano pubblicate anch'esse"): the ONE
-- switch for content that waits for UPDATE 1, the Christmas update "THE NORTH POLE JOB" (the CLASSES; the Christmas
-- map, modes, currency, crates and skins read it through Shared/Christmas/ModeConfig).
--   * Live servers and clients: Update1 = UPDATE1_LIVE, so a publish of fixes before the update keeps it all hidden.
--   * Studio (Play, Edit tests): on, so the agents keep building and testing it. The ReplicatedStorage attribute
--     DevUpdate1Off = true, set in Edit BEFORE Play, gives the live view (everything of UPDATE 1 hidden). It is read
--     once, when this module is first required.
--   * At the update's publish: UPDATE1_LIVE = true (one line), then publish.
-- Keep the API stable (B's Christmas session depends on it): ReleaseFlags.Update1 (boolean), attribute DevUpdate1Off;
-- ReleaseFlags.RackV2 (boolean), attribute DevRackV2 (below); ReleaseFlags.RejoinPopup (boolean), attribute DevRejoinPopup (below).
-- What it hides today: ServerScriptService/ClassService (no class remotes, attributes, perks or spins),
-- Systems/ClassSystem (its Studio DevClass hook), StarterPlayerScripts/ClassClient (the window) and ClassBadge (the
-- heist badge), ServerScriptService/Update1Gate (the lobby rail's CLASSES tile, the shop's +1 CLASS SLOT card,
-- HIGH ROLLER's "+ 6 MORE" line), Shared/RobuxShopConfig (ClassSlot off sale) and MainMenu/LobbyHud (the rail height).
-- Since 2026-12-19/20 also: A's Christmas guis and modules and A's Santa boss (Update1Gate moves them out of reach of live
-- clients), ServerScriptService/XmasService (B: XmasTicket, XmasCrates and XmasRemotes start only with Update1),
-- PlayerData's UPDATE1_FIELDS (CanesPaid, Xmas, ...: never written by a live server) and RobuxShopConfig's cane packs.

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UPDATE1_LIVE = false -- set to true only in the publish of UPDATE 1

local ReleaseFlags = {}

ReleaseFlags.Update1 = UPDATE1_LIVE or (RunService:IsStudio() and ReplicatedStorage:GetAttribute("DevUpdate1Off") ~= true)

-- RACK V2 (Agent B, 2026-12-18, record B-2026-12-18-rack-viewer; vault "Rack Viewer and Tool Capacity - Design"; user: a
-- rack viewer like the reference image with Robux INSTANT buys, and "rimuovere zona bag e i bag stessi e incorporarli negli
-- item", shipped in its OWN publish before the 24th): the camera rack viewer, tool CAPACITY instead of bags, one long tool
-- rack. Unlike Update1 it is OFF in Studio too unless the ReplicatedStorage attribute DevRackV2 = true is set in Edit
-- BEFORE Play, so the other agents' tests see today's game. At its publish: RACKV2_LIVE = true.
local RACKV2_LIVE = true -- (B, 2026-12-20) LIVE: the user's go, "salva e pubblica" (RackV2 approved 2026-12-18); UPDATE1_LIVE stays false
ReleaseFlags.RackV2 = RACKV2_LIVE or (RunService:IsStudio() and ReplicatedStorage:GetAttribute("DevRackV2") == true)

-- REJOIN POPUP (Agent B, 2026-12-20, record B-2026-12-20-rejoin-match-popup; user: "se un player rientra nel gioco dopo aver
-- quittato una partita, appare un pop up che chiede se rientrare in partita in corso oppure no"): a player who left a heist
-- by closing the game, a crash or a disconnect gets a REJOIN card (its X = never back into that heist) when they join again
-- (ServerScriptService/RejoinOfferService, StarterPlayerScripts/RejoinOfferClient), solo heists too through the heist save
-- engine (Systems/HeistSave, Shared/SaveSlotConfig: one automatic save, no slot UI). Like RackV2 it is OFF in Studio too
-- unless the ReplicatedStorage attribute DevRejoinPopup = true is set in Edit BEFORE Play. At its publish: REJOINPOPUP_LIVE = true.
local REJOINPOPUP_LIVE = true -- (B, 2026-12-21) LIVE: the user's "salva e pubblica e basta senza testare", after the pad-guard fix and 2 review rounds; UPDATE1_LIVE stays false
ReleaseFlags.RejoinPopup = REJOINPOPUP_LIVE or (RunService:IsStudio() and ReplicatedStorage:GetAttribute("DevRejoinPopup") == true)

return table.freeze(ReleaseFlags)
