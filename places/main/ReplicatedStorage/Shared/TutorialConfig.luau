--!strict
-- TutorialConfig (Agent A, 2026-11-18/19, records A-2026-11-18-tutorial-missions and A-2026-11-18-tutorial-highlights-trail;
-- vault note "Weekend Heist - Tutorial"): the first heist's tutorial, its missions, texts, targets, guide and sounds.
-- User 2026-11-18: right after the intro cutscene the player is taught the first steps with missions on screen; the first
-- bag is not given but bought in the tutorial; by its end the player has collected the first cash, bought the first bag
-- and made an upgrade. Answers: only the first heist of an account (saved with the gems), skippable (SKIP gives the
-- Pocket Pouch); without a bag the hands carry LoopConfig.Hands.Capacity spots, burned they pay for the Pouch (10 tokens);
-- at the end only a TUTORIAL COMPLETE banner.
-- Polish (user 2026-11-18): no TUTORIAL title and no mission heading on the panel (smaller); the targets glow.
-- Second round (user 2026-11-19, "very understandable for every kind of player, really easy to follow"): the guide is a
-- chest-height ribbon of bold arrows from the player to the target; stronger highlights and a light pillar at the spot to
-- reach; the furnace's spot is in front of it; the full Pocket Pouch sells for 50 tokens and the last mission is BIGGER
-- GRAB (50); the button to press is spotlit and the rest of the screen dimmed.
--   * server: ServerScriptService/Systems/TutorialSystem (state, steps, skip, the saved flag) via TutorialService
--   * client: StarterPlayerScripts/TutorialClient (the mission panel top right, the banner) and its TutorialGuide module
--     (arrow, highlights, pillar, spotlight) on StarterGui/WH_Tutorial (built in Edit by FolkStudUI.tutorial)
-- (Agent A, 2026-12-10, record A-2026-12-10-analytics-progression-description; Creator Hub funnels: TutFill lost 17%, only
-- 34% of tutorial finishers bought the Bucket. User: "togliere la borsa dal tutorial e mettere il bucket", then the 7
-- missions below; "fai maxare il bucket ... fai vedere il salto di qualita tramite animazione del grab") the bag is no
-- longer bought: step 3 buys the CASH BUCKET (its price paid by a bonus on the first burn) and the Pocket Pouch comes with
-- it; the last two missions buy BIGGER BUCKET (11 -> 22 a scoop; 7 -> 14 since the faster cooldowns of 2026-12-11) and take one scoop with it. Old config:
-- ServerStorage/Backups/Progression_2026-12-10/TutorialConfig_before.

local TutorialConfig = {}

TutorialConfig.Enabled = true -- false: nobody gets the tutorial and everybody starts with the Pocket Pouch as before
TutorialConfig.Version = 1 -- saved per account when finished or skipped (PlayerData Tutorial); raise it to show a new tutorial to everyone
TutorialConfig.Bag = "PocketPouch" -- (2026-12-10) given with the Cash Bucket in step 3, and by SKIP (was bought in step 3)
TutorialConfig.Tool = "CashBucket" -- (2026-12-10) the tool bought in step 3; the first burn pays a bonus up to its price
TutorialConfig.Upgrades = { "BucketCount" } -- (2026-12-10) BIGGER BUCKET (the Bucket's first upgrade, level 2; user: "maxare solo il primo upgrade"). Was BIGGER GRAB (HandGrabAmount), before 2026-11-19 LONG REACH + QUICK HANDS
-- the second burn (the full Pocket Pouch) pays at least this many tokens in all: its normal payout plus a tutorial
-- bonus, spread over the burn. 50 = BIGGER GRAB's price (user 2026-11-19: "the items should sell for 50"). With dearer
-- crew prices the bonus grows so that the tutorial's upgrade can still be bought.
TutorialConfig.FullPouchTokens = 0 -- (2026-12-10) 0: the full Pouch's own tokens (~100) already pay BIGGER BUCKET (40); the bonus only tops up a dearer crew price. Was 135 (BIGGER GRAB), 100, 50
TutorialConfig.SkipConfirm = 3 -- s: SKIP asks "SURE?" and a second press within this time skips
-- (Agent A, 2026-11-22, user: "in the tutorial make the burn go faster", answer x3) a tutorial player's burns are this many
-- times faster (MachineSystem): the first two burns take about 3 and 4 s instead of about 10 and 13
TutorialConfig.BurnSpeed = 7.5 -- (A, 2026-11-25, furnace rework: HOT MACHINES x1 is 0.4x the old x1) x2.5, so the two burns stay ~3 and ~4 s; was 3
-- (Agent A, 2026-11-22, user: "force the player to buy the items and upgrades that it requires you to buy", answer: only the
-- required item) while the tutorial runs, tokens buy only the current step's item; anything else gets this notice
TutorialConfig.Locked = {
	Bag = "Tutorial: buy the %s first", -- the Bag step (%s: the pouch's name)
	Tool = "Tutorial: buy the %s first", -- (2026-12-10) the Bucket step (%s: the tool's name)
	Upgrade = "Tutorial: buy %s first", -- the Upgrade step (%s: the upgrade's name)
	Other = "Follow the tutorial first", -- the other steps
}

-- the missions, in order. Text is the panel's only line about the mission (8 words or so; the hint adds how). Count:
-- what the bar shows ("Space" = bag spots / capacity, "Carry" = the same, read as what is left to burn, "Tokens" =
-- tokens / the bag's price, "Upgrades" = tokens / the upgrade's price). Target: where the guide leads
-- (TutorialConfig.Targets, or the upgrade window's buttons for "Upgrades"). Title is kept for the record only.
TutorialConfig.Steps = {
	{ Id = "Grab", Title = "GRAB CASH", Text = "Grab cash from the money mountain", Target = "Mountain", Count = "Space" },
	{ Id = "Burn", Title = "BURN IT", Text = "Walk onto the BURN machine to burn it", Target = "Burn", Count = "Carry" },
	-- (2026-12-10) was { Id = "Bag", Title = "BUY A BAG", Text = "Buy the POCKET POUCH at the BAGS rack", Target = "BagPad", Count = "Tokens" }
	{ Id = "Bucket", Title = "BUY THE BUCKET", Text = "Buy the CASH BUCKET at the TOOLS rack", Target = "BucketPad", Count = "Tokens" },
	{ Id = "Fill", Title = "FILL THE POUCH", Text = "Fill your new pouch with the bucket", Target = "Mountain", Count = "Space" },
	{ Id = "Burn2", Title = "BURN IT AGAIN", Text = "Burn the full pouch at the BURN machine", Target = "Burn", Count = "Carry" },
	-- %s: the UPGRADES control on the input in use (Shared/Device: "B", "D-PAD UP")
	{ Id = "Upgrade", Title = "BUY BIGGER BUCKET", Text = "Press %s and buy BIGGER BUCKET", TextTouch = "Tap UPGRADES and buy BIGGER BUCKET", TextGamepad = "Press %s and buy BIGGER BUCKET", Target = "Upgrades", Count = "Upgrades" },
	-- (2026-12-10) one scoop with the bigger bucket: the user wants the jump seen in the grab (22 bundles fly in, not 11; 14 and 7 since 2026-12-11)
	{ Id = "BigGrab", Title = "BIGGER SCOOPS", Text = "Scoop cash with your BIGGER BUCKET", Target = "Mountain", Count = "Scoops" },
}
-- extra lines under a mission, when they apply
TutorialConfig.Hints = {
	-- Grab / Fill, at the mountain. %s: the grab control ("RT")
	Aim = "Aim at the cash and click", AimTouch = "Tap the cash", AimPad = "Aim at the cash and hold %s",
	Full = "Hands full: take it to the BURN machine",
	Wait = "Burning... the tokens are coming", -- Bag / Upgrade, while the tokens are short and a burn is running
	Short = "Burn more cash: %d tokens to go", -- Upgrade, the tokens are short and nothing is burning
	-- Bag, at the pad. %s: the prompt's key ("E", "X")
	-- (user 2026-11-22: "Press", was "Hold": every rack prompt is a tap, HoldDuration 0)
	Prompt = "Press %s at the pouch to buy it", PromptTouch = "Tap the pouch's button to buy it",
	PromptTool = "Press %s at the bucket to buy it", PromptToolTouch = "Tap the bucket's button to buy it", -- (2026-12-10) the Bucket step
	Bigger = "Twice the cash in every scoop!", -- (2026-12-10) the BigGrab step
}
-- the spotlight's caption next to the button to press in the upgrade step
TutorialConfig.Spot = {
	Open = "PRESS %s", OpenTouch = "TAP HERE", -- %s: the UPGRADES control
	Tab = "OPEN THE TOOL TAB",
	Buy = "BUY IT!",
}
-- the line under the crosshair at the mountain in the first mission, until GrabCount items are in hand
TutorialConfig.Cues = { Grab = "CLICK THE CASH!", GrabTouch = "TAP THE CASH!", GrabPad = "HOLD %s ON THE CASH!", GrabCount = 3, Walk = "WALK TO THE CASH" } -- the Hand takes 1 a grab again (user 2026-11-22; 6 during the first mountain x2 build)
TutorialConfig.Done = { Title = "TUTORIAL COMPLETE!", Sub = "Now burn the whole vault before Monday", Seconds = 4 }
-- (A, 2026-12-12, record A-2026-12-12-firstjoin-daily-outlines-buy-quest; user: "alla fine del tutorial ... un messaggio
-- che comunica al player di continuare a giocare") right after the TUTORIAL COMPLETE banner the same banner says to keep
-- playing, for Seconds, animated (TutorialClient). Icon: a UiIcons key. The mountain's outline shows from the tutorial's
-- end until the first cash is taken.
TutorialConfig.KeepLooting = { Title = "KEEP LOOTING!", Sub = "Grab more cash, burn it, buy better tools", Icon = "cash2", Seconds = 5 }
-- (same record; user: "la montagna sia evidenziata tramite outline che si vede anche attraverso i muri", only in the
-- tutorial: on the way to the mountain in a mission that leads there, until that mission's first grab or the vault, and
-- after the last mission until the first cash is taken) the mountain's outline (TutorialGuide). A Highlight draws nothing
-- on a part with any Transparency (tested in Studio 2026-12-12), so it adorns a client-only model of opaque columns on a
-- Cell-stud grid, from Floor up to Sink studs under the pile's surface (unseen, but with the pile's silhouette); columns
-- under MinHeight are left out. Color: the outline (white since 2026-12-12, user: "piu contrasto rispetto allo sfondo e
-- al colore dei soldi"; green vanished on the green cash; a thicker line is not possible: stacked Highlights on bigger
-- copies show only the outermost line, tested); Inner: the hidden columns. It breathes: the outline's
-- transparency goes Breath[1] .. Breath[2] and the fill's Fill[1] .. Fill[2] over Period seconds (still with Reduce
-- effects). Step: the columns' heights in steps of this (more same-height neighbours become one part). Budget: ms of
-- building per frame (and of removing an old model). While it shows, the pieces are followed: a piece taken lowers the
-- columns round it at once to Sink under what is left in its cell, and Sweep pieces a frame are looked at again for
-- slides (VaultSystem moves a sliding piece, it does not take it out). Refit pieces come or gone since the last build
-- bring a full rebuild, at most every Rebuild seconds (independent review 2026-12-12).
TutorialConfig.Outline = {
	Path = "Vault.Mountain", Color = Color3.fromRGB(255, 255, 255), Inner = Color3.fromRGB(28, 70, 32),
	Cell = 3, Step = 0.5, Sink = 0.6, Floor = 0.4, MinHeight = 0.3, Breath = { 0, 0.55 }, Fill = { 1, 0.86 }, Period = 1.6,
	Budget = 2, Sweep = 250, Refit = 1500, Rebuild = 10,
}

-- (Agent A, 2026-11-22, user: "the player should spawn in front of the furnace facing the pile of cash, then when he has
-- to go somewhere (furnace or to buy tools or bags) the player camera has to pan or tween towards the objective facing it")
-- Spawn: where a tutorial player stands when the heist starts (TutorialSystem): on the carpet in front of the Money Burn
-- dais (off its feed pad), facing Look; new players arriving together stand Spread studs apart.
TutorialConfig.Spawn = { At = Vector3.new(0, 3.5, 8), Look = Vector3.new(0, 8, -70), Spread = 4 }
-- Turn: when a mission leads to another place, the camera turns to face it (the target's Look, or 3 studs over its Goal)
-- over Seconds, unless it is already within Skip degrees of the view (TutorialClient). Reduced motion: at once.
TutorialConfig.Turn = { Seconds = 0.5, Delay = 1, Skip = 12 } -- (user 2026-11-22: about 1 s after the moment, then about half a second)
-- (Agent A, 2026-12-10, record A-2026-12-10-tutorial-camera-play-button; user: "regoli la visuale in punti migliori chiave
-- durante il viaggio verso il tool e dal tool verso il pile di cash") authored camera turns for the two long walks, in place
-- of the route-following turn (TutorialClient guideTurn). Per step Id, in order: Look = the point the view turns to (nil:
-- the step's target's Look). The first view turns at the step's start (after Turn.Delay); a later one once the feet come
-- within Radius studs (flat) of Near, or, with Clear, once the straight way to the step's goal is clear. A later view that
-- comes due first skips the ones before it. The game is first person, so each view is also the line W walks: the points
-- keep that line clear of the AUTO BURN pedestal, the conveyor and the vault door's open left leaf (its invisible
-- collider runs from about (-11.3, 6.5) to (-9.5, -4.1): a line left of it ends stuck against the jamb). Both walks were
-- run in Play with only W held, 2026-12-10: rack reached; vault entered and the cash pile reached. (2026-12-11, zone
-- swap: the bucket pad is at z 29.25 and the Fill walk starts there; see the vault's Weekend Heist - Tutorial note.)
-- (A, 2026-12-13, record A-2026-12-12-pile-tool-guidance; user: "il direzionamento da pila a tool e viceversa sia piu
-- ottimale, aggirando gamepass fisici senza girare la visuale del player troppe volte in uno spazio ridotto") both walks go
-- round the AUTO BURN pass display on its open south side, not through the 3-stud gap between it and the dais, with fewer
-- turns spaced wider apart: Bucket 2 turns (was 3), Fill 3 (was 4, three of them within about 12 studs). A catch view
-- (Bucket by the TOOLS counter, Fill past the vault door; independent review 2026-12-13) and a last view in each only turn
-- a player whose walk drifted off the line or who came another way: a W walker never gets near them or already faces
-- there (under Turn.Skip). The guide's arrows go round every pass display too (Guide.Avoid). Was: Bucket { Look (-24, 5.5, 17.5) }, { Near (-18.5, 0, 26), Radius 4.5,
-- Clear }, { Near (-46.6, 0, 29.25), Radius 9 }; Fill { Look (-21, 4.5, 26.5) }, { Near (-21, 0, 26.5), Radius 3, Look
-- (-7.5, 5, -7) }, { Near (-17.5, 0, 16.5), Radius 3, Look (10, 5, -7) }, { Near (0, 0, -4), Radius 10 }.
-- (A, 2026-12-20, record A-2026-12-20-map-light-layout) layout B: the burn dais 8 south and the west racks 6 in; the
-- views' and targets' points at them moved with them (Burn +8 z; Bucket +6 x / +8 z; BagPad, BucketPad +6 x)
TutorialConfig.Views = {
	Bucket = {
		{ Look = Vector3.new(-29, 5, 22) }, -- at the furnace: west-south-west off the dais front, well south of the AUTO BURN display
		{ Near = Vector3.new(-29, 0, 22), Radius = 4 }, -- past the display's south-west corner: the bucket (the target's Look)
		{ Near = Vector3.new(-38, 0, 20), Radius = 10 }, -- along the TOOLS counter: the bucket, for a walk that drifted 8+ degrees and missed the turn above (a W walker passes 10.9 studs away)
		{ Near = Vector3.new(-40.6, 0, 29.25), Radius = 9 }, -- at the TOOLS rack: the bucket, for one who came another way
	},
	Fill = {
		{ Look = Vector3.new(-25, 4.5, 10) }, -- at the rack: south-east, clear of the AUTO BURN display and the dais corner
		{ Near = Vector3.new(-25, 0, 10), Radius = 4, Look = Vector3.new(12, 4.5, 9) }, -- east along the dais front, north of the open door leaf
		{ Near = Vector3.new(-2.5, 0, 9), Radius = 3 }, -- in front of the vault door: the cash pile (the target's Look)
		{ Near = Vector3.new(6, 0, 12), Radius = 5 }, -- past the vault door along the dais front: the cash pile, for a walk that drifted north and missed the turn above (a W walker stays 10+ studs away)
		{ Near = Vector3.new(0, 0, -4), Radius = 10 }, -- in the door: the cash pile, for one who came another way
	},
}
TutorialConfig.ViewGap = 0.1 -- s after one view's turn ends before the next may start
-- (same record; user: "visto che ce un altra quest dopo aver maxato il bucket, chiudi l upgrade ui da solo") seconds after
-- BIGGER BUCKET is bought (the Upgrade mission done) until the upgrade window closes by itself
TutorialConfig.UpgradeClose = 0.7

-- where each step leads (measured on the map 2026-11-18/19). Goal: the floor point the arrow ends at, with its ring and
-- light pillar (its height comes from a ray). Arrive: flat studs from Goal at which the arrow, ring and pillar go (the
-- player is there). Zone: a box { centre, size } that counts as there too. Highlight: what glows, as paths under
-- Workspace.Casino (or under Workspace when the path starts with "Workspace.").
TutorialConfig.Targets = {
	-- the vault's open front (its floor runs z -106..-22, the pile from z -24.6); the whole vault counts as there
	-- Proxy (perf audit 2026-11-21 #1, user): the glow adorns client-side boxes over the Proxy exposed pieces nearest the
	-- Goal (the pile's front, where the player grabs), not the 15-21k pieces of the whole pile (TutorialGuide).
	Mountain = { Goal = Vector3.new(0, 0.4, -18), Look = Vector3.new(0, 8, -70), Arrive = 5, Zone = { Vector3.new(0, 22, -80), Vector3.new(144, 48, 144) } },
	-- (A, 2026-12-12) was also Highlight = { "Vault.Mountain" }, Proxy = 500: its nearly invisible boxes drew no glow at all
	-- (a Highlight skips parts with any Transparency); TutorialConfig.Outline is the mountain's highlight now
	-- on the Money Burn dais (34 x 22 at 0, 1, 24; standing on it burns), IN FRONT of the machine: its reels and lever
	-- face the vault (z < 20.4; the pylons at z 26.6 are its back). User 2026-11-19 (the spot was behind it, at z 29).
	Burn = { Goal = Vector3.new(0, 1.6, 24.5), Look = Vector3.new(0, 5.5, 29.9), Arrive = 3.5, Zone = { Vector3.new(0, 4, 32), Vector3.new(34, 10, 22) }, Highlight = { "Map.MoneyBurn.Dais", "BurnMachines.BurnMachine1" } },
	-- in front of the Pocket Pouch's pad (BagRack/Pad1; its prompt reaches 6 studs)
	BagPad = { Goal = Vector3.new(-40.6, 0.4, 55.8), -- (A, 2026-11-23) in front of the luggage wall's first bay (A, 2026-12-11: the bag and tool zones swapped places, user; was z 18.15)
		 Arrive = 3.5, Highlight = { "BagRack.Pad1" } }, -- (B, 2026-11-21) the rack moved 56 east with the vertical layout
	-- (2026-12-10) in front of the Cash Bucket's pad (ToolRack/Pad3, its prompt spot at -51.4, 5.9, 29.25 since the zone swap of 2026-12-11; was z 58.4), like BagPad
	BucketPad = { Goal = Vector3.new(-40.6, 0.4, 29.25), Look = Vector3.new(-45.4, 5.9, 29.25), Arrive = 3.5, Highlight = { "ToolRack.Pad3" } },
}

-- the lobby guide (Agent A, 2026-11-21, record A-2026-11-21-first-time-path; vault note "Weekend Heist - Video Tips",
-- idea 1). User: "Guida in lobby", "Tutti, fino al primo pad": at every lobby entry, every player is led by the guide
-- (arrows, ring, pillar, the pad's glow) from where they stand to a heist pad, with Cue under the crosshair if set, until they
-- have stood on a pad. TutorialClient registers each pad as a target (Targets["LobbyPad_<name>"]) and picks the nearest
-- one with room (its Pad part's Count < Capacity); the current pick wins ties within Stick studs.
TutorialConfig.Lobby = {
	Enabled = true,
	-- the line under the crosshair (nil = none). Off (A, 2026-11-21): the lobby's top banner WH_LobbyTop already says
	-- "START THE HEIST! / STEP ON A GREEN PAD AT THE HEIST GATE", and in the lobby's third-person view this line sat on
	-- the character's chest. To show it: Cue = "STEP ON A PAD TO START".
	Cue = nil :: string?,
	Pads = "Lobby.HeistGate.Pads", -- under Workspace: models with a Pad part (LobbyService's contract)
	Arrive = 3, -- flat studs from the pad's centre that count as there (the pad itself counts too)
	Margin = 0.3, -- studs around the pad that count as on it (LobbyService uses the same)
	Stick = 6, -- studs: another pad must be this much nearer to take over the current pick
	-- (Agent A, 2026-11-29, record A-2026-11-29-tutorial-pad-highlight) user: "evidenziare in un altra maniera l'entrare
	-- nella piattaforma"; from the mockups: "a + c aggiungendo la scritta di c in a", and the floating arrows kept. With
	-- the Marker on, the pads get no ring, light pillar or pale highlight (the highlight hid the pad's green), and
	-- TutorialClient/LobbyPadMarker draws the zone, the pill and the chevrons. Color: the floating arrows, the zone and the
	-- chevrons. Green was tried first; the user preferred the guide's blue ("mi sa che il colore blu era meglio").
	Color = Color3.fromRGB(0, 214, 255), -- the tutorial guide's cyan (Guide.Color)
	Marker = {
		Enabled = true, -- false: back to the cyan ring, pillar and highlight on the pad (the arrows keep Color)
		Text = "GO HERE!",
		Pill = Color3.fromRGB(10, 156, 240), -- the pill's fill (white text, black outlines): FolkStudUI's HUD blue
		WallHeight = 6.5, -- studs: the glowing walls rising from the pad's edges, fading upward (seen over the player's head) (A, 2026-12-13: 8 over every pad's new soft aura, Lobby/LightDecor/PadAura, then the user 'diminuisci un po l effetto sul pad puntato dalla freccia': 6.5; was 6)
		WallBrightness = 2.4, -- (A, 2026-12-13, same: 3, then 2.4; was 2.2)
		Border = 0.7, -- studs: the walls stand this far outside the Pad part (on its frame)
		-- the pill stands on the pad's counter label ("0/4 STEP ON TO START", its Counter part at 9.4), the double chevron
		-- sits between that label and the pad: each in free space from the spawn's view
		PillSize = UDim2.new(4.6, 40, 1.5, 14), -- studs + px
		PillAbove = 2.6, -- studs from the Counter part to the pill's foot
		ModeLift = 1.8, -- studs higher while the pad's crew mode line (Counter.ModeGui) shows
		ChevronHeight = 3.3, -- studs over the pad's top: the double chevron's centre
		ChevronSize = UDim2.new(3.4, 16, 3.8, 18), -- studs + px
		ArrowStop = true, -- the floating arrows end at the zone's wall (TutorialGuide's target ArrowStop), not inside it
		-- the lobby's floating arrows, denser than the heist's (user 2026-11-29: "deve essere piu insistente anche quando
		-- guarda da altri lati", "dovrebbe essere piu denso piu frecce"); the heist keeps Guide's 3.6 / 15 / 1.7 / 5
		Arrows = { Spacing = 1.8, Count = 26, Size = 2.1, Ahead = 2.5 },
		FadeNear = { 9, 15 }, -- studs from the camera: the pill and chevrons are hidden within the first, full from the second
		Edge = true, -- while the pad is off screen, the pill and an arrow at the screen's edge point to it
		-- the edge pointer hides while a window is open: an enabled ScreenGui with a DisplayOrder in this range (the lobby's
		-- plan 30, shop / Robux / settings / talents 40, wheel 55, daily 57; measured 2026-11-29)
		WindowOrders = { 30, 57 },
	},
	-- (Agent A, 2026-12-10, record A-2026-12-10-tutorial-camera-play-button; user: "ogni volta che lo preme le freccie hanno
	-- una sorta di animazione che evidenzia o anima le freccie che puntano la direzione") the lobby's PLAY button
	-- (StarterPlayerScripts/LobbyPlayClient, ServerScriptService/LobbyPlay): after a press the guide shows the way to the
	-- pad it picked for Force seconds (also after the player has stood on a pad), and the arrows pulse: Waves bright waves
	-- run along them toward the pad at Speed studs a second (Width studs wide, Gap s apart), each arrow growing by Grow and
	-- whitening by Glow at a wave's crest, Bright more BillboardGui brightness; the whole ribbon glows a moment (Base).
	-- Reduce effects: the glow only.
	Play = {
		Force = 3,
		-- (A, 2026-12-10, user: "un suttle sound effect quando la freccia viene evidenziata ... a kind of pop sound effect that
		-- goes in succession") one soft pop for each arrow the first wave of light passes, at least Gap s apart, at most Max;
		-- a pool of Pool sounds cycling through the Ids (Pro Sound Effects "Suction Pop, Thumb Out of Bottle, Hollow" 4, 3, 2:
		-- sharp attacks, about the same peak; No. 7 pops 0.1 s late), each at a fresh pitch 0.92-1.08. Volume 0.12: a pop's peak
		-- lands under a grab clink's (PlaybackLoudness x Volume, measured in Studio at PlaybackSpeed 0.2). In Play the wave
		-- passed 5 arrows from 12 studs out: 5 pops about 0.13 s apart, from 0.5 s after the press.
		Pop = { Ids = { "rbxassetid://9119669065", "rbxassetid://9119668978", "rbxassetid://9119668796" }, Volume = 0.12, Start = 0, Pool = 6, Gap = 0.07, Max = 10 },
		Pulse = { Seconds = 1.4, Speed = 42, Width = 2.6, Waves = 2, Gap = 0.3, Grow = 0.8, Glow = 0.65, Bright = 1.6, Base = 0.4 },
	},
}

-- the guide's look (TutorialGuide)
TutorialConfig.Guide = {
	-- the guide's own colour: arrows, ring, pillar, sparkles, the highlights' outline, the spotlight's ring. Cyan, because
	-- the casino is gold, purple and white and the cash is green: gold or yellow vanished on it (measured 2026-11-19).
	Color = Color3.fromRGB(0, 214, 255),
	-- highlights: a pale fill that pulses, an outline in the guide's colour. Seen through walls until the player is there.
	Fill = Color3.fromRGB(215, 248, 255),
	Outline = Color3.fromRGB(0, 214, 255),
	FillFar = { 0.35, 0.7 }, -- FillTransparency, pulsing between these, while the player is on the way
	FillNear = { 0.8, 0.93 }, -- once there (the target must stay readable under it)

	-- the arrows: camera-facing chevrons floating at chest height along the way
	Arrow = "rbxassetid://123472668452259", -- a bold chevron, white with a black outline, tip up (Agent A, generated 2026-11-19)
	ArrowSize = 1.7, -- studs
	ArrowSpacing = 3.6, -- studs between two arrows
	ArrowSpeed = 6, -- studs per second they march toward the target
	ArrowCount = 15, -- arrows drawn at most (the way's nearest 54 studs)
	ArrowBrightness = 1.3,
	ArrowHeight = 2.5, -- studs over the floor: chest height
	ArrowAhead = 5, -- studs in front of the player where they start (nearer, a faint giant arrow filled the screen's bottom)
	ArrowFade = 3, -- studs over which they fade in there

	-- the spot to reach: a rippling ring on the floor, a light pillar and sparkles
	Ring = "rbxassetid://119083325453100", -- the ripple ring (Agent A, generated 2026-11-18)
	RingSize = 9, -- studs
	Column = "rbxassetid://128388366139766", -- a soft light column (Agent A, generated 2026-11-19)
	PillarHeight = 26, -- studs
	PillarWidth = 3.2, -- studs (its halo is twice as wide)

	-- the spotlight on a button
	SpotCorner = "rbxassetid://95812403346427", -- the hole's rounded corners, 9-slice 32 (Agent A, generated 2026-11-19)
	SpotDim = 0.42, -- the dimmed screen's BackgroundTransparency (0 = black)
	SpotBlockSeconds = 20, -- s the dimmed area swallows clicks inside a window; then only the look stays (never a dead end)

	-- (A, 2026-12-13, record A-2026-12-12-pile-tool-guidance; user: "aggirando gamepass fisici") the arrows' way goes round
	-- the physical gamepass displays: under each Part of each model in Path (under Workspace.Casino) TutorialGuide lays a
	-- client-only invisible slab Margin studs wider on every side (Top studs over the floor, Depth under it) whose
	-- PathfindingModifier Label costs Cost to cross, and a straight shortcut keeps Margin - Slack studs from them
	Avoid = { Path = "Map.PassSpots", Part = "Collider", Label = "WH_GuideAvoid", Margin = 4, Slack = 0.5, Cost = 40, Top = 0.1, Depth = 1 },
}

-- licensed assets already used in the game (the user's CoinChing; Pro Sound Effects on the Creator Store)
TutorialConfig.Sounds = {
	Step = { Id = "rbxassetid://131274456707506", Volume = 0.55, Start = 0.04, Source = "the user's CoinChing: a mission done" },
	Done = { Id = "rbxassetid://9119220836", Volume = 0.75, Start = 0.3, Source = "Pro Sound Effects: Slot Machine 3 (SFX), the jackpot jingle" },
}

-- (A, 2026-12-20, record A-2026-12-20-tutorial-dim-clues; user: "usare la tecnica dell'oscurazione dello schermo con text
-- clues anche per andare in diversi punti della mappa durante il tutorial, come nella parte degli upgrade del tutorial, non
-- devi mettere uno sfondo preciso per evidenziare basta oscurare il resto dello schermo, fai questo specialmente quando si
-- sta comprando un tool nel tutorial, ma fallo per tutti movimenti e azioni cruciali del tutorial, con text clues"; then
-- "dove puoi evidenzia anche gli obbiettivi come burn machine, il tool, tasti e banconote nel pile") the focus: the rest of
-- the screen dimmed round what to look at, with a short caption (TutorialGuide's focus, TutorialClient's focusFor).
--   * Walks (Burn, Bucket, Fill, Burn2, BigGrab, and the Upgrade mission's walk back for more cash): the target stays lit
--     (the burn machine, the Cash Bucket on its pad, the cash pile's front through the vault door), or the way's next corner
--     while the target is round it (CornerFar studs from the goal). No ring there: the target's own Highlight glows in it.
--   * Buying the Cash Bucket: the pad's prompt card (VIEW), then BUY in the rack viewer, with the upgrade step's ring and
--     hand (BUY blocks: the dark area swallows other clicks for Guide.SpotBlockSeconds, as in the upgrade step).
--   * The first grabs (Cues.Grab) and the first scoop of Fill and BigGrab (Cues.Scoop): the crosshair with the cue under it,
--     and the bills in reach glow (Cash).
-- Enabled: on everywhere since the user's go of 2026-12-20 (false: the tutorial as before). Dim: the walks' dark
-- (BackgroundTransparency; buttons keep Guide.SpotDim). Pad, Min: px round / at least a world spot's hole. Full: a spot over
-- this share of the screen counts as reached (no dim). Center: the crosshair hole's height as a share of the screen's
-- shorter side (1.35 times as wide). Edge, EdgeMargin: px, the hole at the screen's edge toward a spot off screen, with
-- Text.Turn. CornerBox, ItemBox: studs lit round the way's corner and the pad's item. PileEvery: s between two looks at the
-- pile's box (15-21k pieces). WindowOrders: a world focus hides while a window is open (an enabled ScreenGui with a
-- DisplayOrder in this range). Lit: the objects, under Workspace.Casino, read at run time (the map may move): the pile's
-- front is PileIn studs in from its box (and from the vault door), PileBox studs, on Floor's top. Cash: the grabbable
-- pieces round the crosshair's hit, within Radius studs, at most Max, glow (client copies Shrink times their size, hidden
-- inside them: a Highlight skips see-through parts), looked at every Every s. Outside a window the dark never takes input:
-- the touch thumbstick and buttons work under it (rule of 2026-12-19). The arrows' Targets keep their measured coordinates.
TutorialConfig.Focus = {
	Enabled = true, -- (user 2026-12-20: "Next publish"; was ReleaseFlags.Update1, off on live servers)
	Dim = 0.5,
	Pad = 16, Min = { 170, 130 }, Full = 0.8, Center = 0.3, Edge = 150, EdgeMargin = 30,
	CornerFar = 4, CornerBox = Vector3.new(4, 5, 4), ItemBox = Vector3.new(5, 6, 5), PileEvery = 5,
	WindowOrders = { 30, 57 },
	Lit = {
		Burn = "BurnMachines.BurnMachine1", BucketSpot = "ToolRack.Pad3.Plate.PromptSpot",
		Pile = "Vault.Mountain", Door = "Map.VaultDoorGold", Floor = "Vault.VaultFloor", PileIn = 2, PileBox = Vector3.new(16, 8, 8),
	},
	Cash = { Radius = 3, Max = 10, Shrink = 0.94, Every = 0.1 },
	-- the captions (%s: the control on the input in use)
	Text = {
		Mountain = "GO TO THE CASH", Back = "BACK TO THE CASH", Burn = "STEP ON THE BURN MACHINE", Bucket = "GO TO THE CASH BUCKET",
		Prompt = "PRESS %s", PromptTouch = "TAP VIEW", PromptPad = "PRESS %s",
		Buy = "BUY IT!", Turn = "THIS WAY!",
	},
}
-- (same record) the first scoop of the Fill and BigGrab missions, under the crosshair once the cash is in reach
TutorialConfig.Cues.Scoop = "CLICK TO SCOOP!"
TutorialConfig.Cues.ScoopTouch = "TAP THE CASH!"
TutorialConfig.Cues.ScoopPad = "PRESS %s TO SCOOP!"
-- (A, 2026-12-22, record A-2026-12-22-tutorial-smooth-focus; user: "renderlo più scorrevole con animazioni evidenziazioni,
-- rendendo le evidenziazioni più sfumate e non da nere a non nere, la direzione della visuale del player ed evidenziazione
-- devono essere più reattive a quando il player fa un'azione durante il tutorial") the smooth focus:
--   * Soft: a black 9-slice, clear in the middle (corners SoftCorner px): the dark fades into the lit hole over Feather px
--     round a button, over World x the hole's shorter side (at most WorldMax px) on the map; there the clear part starts
--     WorldCore x that width inside the hole, so the fade straddles its edge.
--   * FadeIn, FadeOut: s, the whole dark. Glide: s, the hole from one thing to the next (Grow: px wider when it first
--     shows). Grace: s it waits for the next thing before it fades. Near: a map target over this share of the screen starts
--     to lose the dark, gone at Focus.Full. CapIn, CapOut: s, a caption's change. Glow: s, the targets' highlights.
--   * Spent: s a pressed button's spot stays away while the server answers. RouteWait: s a walk waits for its route.
--     Steady: s "round a corner" must hold before the hole moves. TurnText: s off screen before "THIS WAY!".
--   * Turn: the camera, Delay s after the step (Turn.Delay's 1 s before); Min + the angle / Rate seconds, at most Max. It
--     adds to the player's own look and stops once they turned it Yield degrees themselves (forgiven at Forgive degrees a
--     second); a view moving over Moving degrees a second at the start is waited for: still for Rest s, within WaitFor s.
--   * UpgradeClose: s, in place of TutorialConfig.UpgradeClose.
--     Settle: s it waits after a viewer or a cutscene gives the camera back (the rack viewer holds the view 0.15 s).
--   * Line, Bills (user: "una sorta di outline sui soldi quando dice di raccoglierli"): studs, the line round each of the Bills nearest bills that the tool in
--     hand can take from here, through all of a grab mission and not only its first takes. Close: the rack viewer's X once the tool is bought (nothing said to close it).
-- Enabled: false until the user OKs it. In Studio the ReplicatedStorage attribute DevTutSmooth = true turns it on, live.
TutorialConfig.Focus.Smooth = {
	Enabled = true, -- (user 2026-12-22, after the phone test)
	Soft = "rbxassetid://83662787067621", SoftSlice = Rect.new(120, 120, 136, 136), SoftCorner = 120,
	Feather = 26, World = 0.9, WorldMax = 230, WorldCore = 0.3,
	FadeIn = 0.26, FadeOut = 0.34, Glide = 0.34, Grow = 60, Grace = 0.3, Near = 0.5,
	CapIn = 0.16, CapOut = 0.1, Glow = 0.25,
	Spent = 1, RouteWait = 0.25, Steady = 0.25, TurnText = 0.7, WindowEvery = 0.08,
	Turn = { Delay = 0.15, Min = 0.35, Rate = 500, Max = 0.65, Yield = 5, Forgive = 6, Moving = 40, Rest = 0.25, WaitFor = 1.5, Settle = 0.2 },
	UpgradeClose = 0.35,
	CornerNear = 9, -- studs: a way's corner nearer than this fills the screen, so the way this far ahead is lit
	Again = 1.2, -- s without a take, the crosshair past the cash in reach: LOOK DOWN AT THE CASH again
	Line = 0.045, Bills = 6, Close = "CLOSE",
}

-- RACK V2 (B, 2026-12-18, record B-2026-12-18-rack-viewer; vault "Rack Viewer and Tool Capacity - Design", build plan step
-- 2; user: "rimuovere zona bag ... in modo tale da avere una zona piu ampia per i tool"): with ReleaseFlags.RackV2 on, the
-- TOOLS rack runs the whole west wall (ServerScriptService/RackLayoutV2) and the Cash Bucket's pad (ToolRack/Pad3, RackNumber
-- 1) stands at its south end, Shared/MapContract.ToolRackV2 (FirstZ = 56.7, PadX), whatever the number of pads. So the Bucket
-- step's target and the authored turns that pointed at z 29.25 follow it: the walk from the furnace keeps its first two
-- turns (west-south-west to (-29, 14), then the bucket: the line from there to z 56.7 passes 7 studs west of the AUTO BURN
-- display), the catch view at the rack moves with the pad, and the Fill walk's first turn looks at (-27, 4.5, 10) (from the
-- new pad that line also passes 7 studs west of the display, and within 2 studs of the next view's Near). No bags: the Fill
-- and Burn2 missions name the bucket (wording only; what they count is TutorialSystem's: the old Pouch's load). Off:
-- everything above, as it was.
if require(script.Parent:WaitForChild("ReleaseFlags")).RackV2 then
	local rack = require(script.Parent:WaitForChild("MapContract")).ToolRackV2
	local z = rack.FirstZ
	TutorialConfig.Targets.BucketPad.Goal = Vector3.new(-40.6, 0.4, z)
	TutorialConfig.Targets.BucketPad.Look = Vector3.new(rack.PadX, 5.9, z)
	local views = TutorialConfig.Views :: any -- (the views' rows differ in shape)
	views.Bucket[4].Near = Vector3.new(-40.6, 0, z)
	views.Fill[1].Look = Vector3.new(-27, 4.5, 10)
	-- (B, 2026-12-18, RackV2) the pad's prompt opens the rack viewer and BUY is pressed there (%s as before: the prompt's key)
	TutorialConfig.Hints.PromptTool = "Press %s at the bucket, then BUY"
	TutorialConfig.Hints.PromptToolTouch = "Tap the bucket's button, then BUY"
	-- (B, 2026-12-18, record B-2026-12-18-rack-viewer, review) TutorialSystem counts the Fill mission to the old Pouch's
	-- load (53), not to a full Bucket (442 at level 1), and TutorialClient's hint then reads "Loaded up": so these say
	-- "load", never "full" (a new player told to burn the "full" bucket at 53 / 442 would keep filling it).
	for _, step in TutorialConfig.Steps :: { any } do
		if step.Id == "Fill" then
			step.Title = "LOAD THE BUCKET"
			step.Text = "Load your new bucket with cash"
		elseif step.Id == "Burn2" then
			step.Text = "Burn the bucket's load at the BURN machine"
		end
	end
end

return TutorialConfig
