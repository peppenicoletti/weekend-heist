--!strict
-- SoundLab (Agent A, 2026-11-29, record A-2026-11-29-sound-audit). STUDIO ONLY: a panel to hear every sound the
-- 2026-11-29 sound pass changed, old against new (user: "puoi farmi una ui che posso aprire e selezionare suoni vecchi e
-- nuovi cosi posso testare?"). Open it with the SOUND LAB button at the bottom right (it frees the mouse while open).
-- The banknote row also switches the set the game uses (ReplicatedStorage attribute GrabSoundSet, like CASH SOUND).
-- Every sound is the id and the settings the game uses (Pro Sound Effects / APM on the Creator Store, Roblox-licensed,
-- or the user's own uploads). VECCHIO replays what the game played before the pass; "-" = there was no sound.
-- Tool rows play only the layer that changed. Music previews play 20 s at the in-game level (the game's music pauses).
-- Hidden unless the ReplicatedStorage attribute DevSoundLab is true (user 2026-11-29: "nascondi l ui per quando
-- riservira"): set it to true in Studio (Edit or during Play) to show the SOUND LAB and CASH SOUND buttons again.

local RunService = game:GetService("RunService")
if not RunService:IsStudio() then
	return
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local ContentProvider = game:GetService("ContentProvider")

local player = Players.LocalPlayer
local Feedback = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Feedback")) :: any
local soundsFolder = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Sounds")

local function rid(n: number): string
	return "rbxassetid://" .. n
end

-- playback helpers ---------------------------------------------------------------------------------------
local playing: { Sound } = {}
local function track(s: Sound?)
	if s then
		table.insert(playing, s)
		if #playing > 40 then
			table.remove(playing, 1)
		end
	end
end
local function snd(id: number, vol: number, speed: number?, start: number?, cut: number?)
	track(Feedback.playId(rid(id), vol, speed, start, cut))
end
local function after(t: number, f: () -> ())
	task.delay(t, f)
end
local function cue(name: string, opts: any?)
	track(Feedback.play(name, opts))
end
-- a banknote template as MountainGrab plays it (x1.6 cash gain; a PlaybackRegion becomes start + cut)
local CASH_GAIN = 1.6
local function tmpl(name: string, speed: number?, volMul: number?)
	local s = soundsFolder:FindFirstChild(name)
	if not (s and s:IsA("Sound")) then
		return
	end
	local start, cut = nil, nil
	if s.PlaybackRegionsEnabled then
		start, cut = s.PlaybackRegion.Min, s.PlaybackRegion.Max - s.PlaybackRegion.Min
	end
	local base = s:GetAttribute("BaseSpeed")
	track(Feedback.playId(s.SoundId, s.Volume * CASH_GAIN * (volMul or 1), (speed or 1) * (if typeof(base) == "number" then base else 1), start, cut))
end
local LADDER = { 0, 2, 4, 7, 9 }
local function grabBurst(set: string)
	for i = 1, 5 do
		after((i - 1) * 0.1, function()
			local takes = if set == "C" then 6 else 4
			tmpl((if set == "A" then "GrabRustle" else "GrabRustle" .. set) .. ((i - 1) % takes + 1), 1 + math.min(i - 1, 4) * 0.05)
		end)
		after(0.35 + (i - 1) * 0.09, function()
			tmpl(if set == "A" then "GrabClink" else ("GrabClink" .. set .. ((i - 1) % (if set == "C" then 3 else 2) + 1)), 2 ^ (LADDER[i] / 12))
			if set == "C" and i % 2 == 1 then
				local step = (i + 1) // 2
				tmpl("GrabRiseC", 2 ^ (({ 0, 2, 4 })[step] / 12), (0.35 + 0.65 * step / 8) / CASH_GAIN * CASH_GAIN)
			end
		end)
	end
end
local function series(n: number, gap: number, f: (i: number) -> ())
	for i = 1, n do
		after((i - 1) * gap, function()
			f(i)
		end)
	end
end
local CHING, CASCADE = 131274456707506, 95449607399192
local T = 0.5 -- ToolController's TOOL_SOUND_GAIN

-- music preview: the game's music group is muted while a preview plays, then restored
local musicGroup = SoundService:FindFirstChild("Music") :: SoundGroup?
local savedMusic: number? = nil
local musicSound: Sound? = nil
local musicTurn = 0
local function stopMusic()
	musicTurn += 1
	if musicSound then
		musicSound:Stop()
	end
	musicSound = nil
	if savedMusic and musicGroup then
		musicGroup.Volume = savedMusic
	end
	savedMusic = nil
end
local function previewMusic(id: number, gain: number)
	stopMusic()
	if musicGroup and musicGroup:IsA("SoundGroup") then
		savedMusic = musicGroup.Volume
		musicGroup.Volume = 0
	end
	local sfx = SoundService:FindFirstChild("SFX")
	local sfxVol = if sfx and sfx:IsA("SoundGroup") and sfx.Volume > 0 then sfx.Volume else 1
	local level = 0.2 * gain * (savedMusic or 0.5) / sfxVol -- GameplayMusic's MUSIC_VOLUME x gain x Music group
	local s = Instance.new("Sound")
	s.Name = "WH_SoundLabMusic"
	s.SoundId = rid(id)
	s.Volume = level
	s.SoundGroup = Feedback.groupFor(nil)
	s.Parent = SoundService
	musicSound = s
	musicTurn += 1
	local turn = musicTurn
	task.spawn(function()
		if not s.IsLoaded then
			s.Loaded:Wait()
		end
		if musicTurn ~= turn then
			s:Destroy()
			return
		end
		s.TimePosition = math.min(30, s.TimeLength * 0.2)
		s:Play()
	end)
	task.delay(20, function()
		if musicTurn == turn then
			stopMusic()
		end
		task.delay(0.1, function()
			s:Destroy()
		end)
	end)
end
local function stopAll()
	stopMusic()
	for _, s in playing do
		s:Stop()
	end
	table.clear(playing)
end
local function reviveHold()
	local s = Feedback.playId(rid(9125605298), 0.18, 0.85, 0, 2.2)
	if s then
		track(s)
		TweenService:Create(s, TweenInfo.new(2, Enum.EasingStyle.Linear), { PlaybackSpeed = 1.3 }):Play()
	end
end

-- rows ---------------------------------------------------------------------------------------------------
type Row = { Name: string, Note: string?, Old: (() -> ())?, New: (() -> ())?, Toggle: boolean?, GoldToggle: boolean? }
type Section = { Title: string, Rows: { Row } }
local SECTIONS: { Section } = {
	{ Title = "BANCONOTE", Rows = {
		{ Name = "Presa di 5 banconote (C, profondo)", Note = "A vecchio -> C nuovo: carta ravvicinata, piu' calda e grave", Old = function() grabBurst("A") end, New = function() grabBurst("C") end, Toggle = true },
		{ Name = "Presa di 5 banconote (B)", Note = "il primo set licenziato, per confronto", New = function() grabBurst("B") end },
		{ Name = "Effetto crescente: 30 banconote", Note = "tocchi morbidi + nota di moneta che sale piano (set C)", New = function()
			local semis = { 0, 2, 4, 7, 9, 12 }
			for i = 1, 30 do
				after((i - 1) * 0.05, function()
					local sm = if i <= #semis then semis[i] else ({ 9, 12, 14 })[math.random(1, 3)]
					tmpl("GrabClinkC" .. ((i - 1) % 3 + 1), 2 ^ (sm / 12))
				end)
			end
			local rise = { 0, 2, 4, 7, 9, 12, 14 }
			for k = 1, 10 do
				after((k - 1) * 0.16, function()
					local semi = if k <= #rise then rise[k] else rise[#rise - (k % 2)]
					tmpl("GrabRiseC", 2 ^ (semi / 12), 0.35 + 0.65 * math.min(k / 8, 1))
				end)
			end
		end },
		{ Name = "Atterraggio: 10 banconote di fila", Note = "clink di moneta (maracas) -> tocco morbido di carta/stoffa", Old = function()
			local semis = { 0, 2, 4, 7, 9, 12, 9, 12, 14, 12 }
			series(10, 0.04, function(i)
				if i % 2 == 1 then
					snd(9113848943, 0.27 * CASH_GAIN, 2 ^ (semis[i] / 12), 0, 0.2)
				else
					snd(9113849011, 0.21 * CASH_GAIN, 2 ^ (semis[i] / 12), 0, 0.12)
				end
			end)
		end, New = function()
			local semis = { 0, 2, 4, 7, 9, 12, 9, 12, 14, 12 }
			series(10, 0.04, function(i)
				tmpl("GrabClinkC" .. ((i - 1) % 3 + 1), 2 ^ (semis[i] / 12))
			end)
		end },
		{ Name = "Lingotto d'oro", Note = "clink grave -> chime metallico", Old = function() tmpl("GrabClink", 0.72); snd(CASCADE, 0.4) end, New = function() tmpl("GoldChimeB", 0.9, 1 / CASH_GAIN); snd(CASCADE, 0.4) end },
		{ Name = "Diamante", Note = "due clink -> due chime che salgono", Old = function() tmpl("GrabClink", 1.5); after(0.07, function() tmpl("GrabClink", 2.0) end); snd(CASCADE, 0.4) end, New = function() tmpl("DiamondChimeB", 1.12, 1 / CASH_GAIN); after(0.08, function() tmpl("DiamondChimeB", 1.5, 1 / CASH_GAIN) end); snd(CASCADE, 0.4) end },
		{ Name = "Traguardi combo 25 / 50 / 100", Note = "nuovo: ding sempre piu' alto", New = function() series(3, 0.55, function(i) cue("Milestone", { speed = ({ 1.0, 1.12, 1.26 })[i] }) end) end },
	} },
	{ Title = "ORO (lingotto preso)", Rows = {
		{ Name = "Originale (riferimento)", Note = "clink ElevenLabs a 0.72 + cascata: non licenziato, non usabile", Old = function() tmpl("GrabClink", 0.72); snd(CASCADE, 0.4) end, GoldToggle = true },
		{ Name = "Classic: originale rifatto", Note = "stessa ricetta con una moneta licenziata (scelto, default)", New = function() tmpl("GrabRiseC", 0.72 / 0.8); snd(CASCADE, 0.4) end },
		{ Name = "New1: cassetto di metallo", Note = "clunk profondo e pesante", New = function() tmpl("GoldC1", 1, 1 / CASH_GAIN); snd(CASCADE, 0.4) end },
		{ Name = "New2: grossa lattina", Note = "bong metallico basso, piu' risonante", New = function() tmpl("GoldC2", 1, 1 / CASH_GAIN); snd(CASCADE, 0.4) end },
		{ Name = "New3: cassetta di metallo", Note = "clunk pesante, attacco piu' morbido", New = function() tmpl("GoldC3", 1, 1 / CASH_GAIN); snd(CASCADE, 0.4) end },
		{ Name = "Chime (primo passaggio)", Note = "medaglione, quello che volevi cambiare", New = function() tmpl("GoldChimeB", 0.9, 1 / CASH_GAIN); snd(CASCADE, 0.4) end },
	} },
	{ Title = "ATTREZZI (solo lo strato cambiato)", Rows = {
		{ Name = "Magnete", Note = "carica da astronave + zap -> clack di fiches", Old = function() snd(9125980435, 1.0 * T, 1.3, 0.75, 0.18); after(0.18, function() snd(9116274415, 0.4 * T, 1, 0, 0.3) end) end, New = function() snd(9114126100, 0.4 * T, 0.75); after(0.18, function() snd(9114551884, 1.2 * T) end) end },
		{ Name = "Guanto jackpot", Note = "servomotore -> cricchetto della leva", Old = function() snd(9118984798, 0.3 * T, 1.2, 0.3, 0.15) end, New = function() snd(9120956051, 0.35 * T, 1, 0.12, 0.45) end },
		{ Name = "Secchio", Note = "padella metallica -> fiches", Old = function() snd(9117197405, 0.32 * T) end, New = function() snd(9114551970, 0.8 * T, 0.85) end },
		{ Name = "Rastrello", Note = "sedia trascinata -> fruscio di banconote", Old = function() snd(9113776610, 0.5 * T, 1, 0, 0.32) end, New = function() snd(9113728057, 1.2 * T, 1, 0.43, 0.35) end },
		{ Name = "Mano (3 prese)", Note = "sempre la stessa fiche -> due fiche alternate", Old = function() series(3, 0.3, function() snd(9114551970, 1.0 * T, 1.1) end) end, New = function() series(3, 0.3, function(i) snd(if i % 2 == 1 then 9114551884 else 9114551970, 1.0 * T, 1.1) end) end },
		{ Name = "Aspirapolvere industriale (4 s)", Note = "stesso loop, piu' basso", Old = function() snd(9119414091, 0.5 * T, 0.92, 5, 4) end, New = function() snd(9119414091, 0.35 * T, 0.92, 5, 4) end },
		{ Name = "Ronzio del guanto (4 s)", Note = "stesso loop, meta' volume", Old = function() snd(9125674114, 0.16, 1, 0, 4) end, New = function() snd(9125674114, 0.08, 1, 0, 4) end },
	} },
	{ Title = "MACCHINE E PAGAMENTI", Rows = {
		{ Name = "Fine bruciatura PICCOLA", Note = "prima finiva sempre col jackpot", Old = function() snd(9119221465, 0.5, 1, 0.2, 2.7) end, New = function() snd(9119220620, 0.55, 1.12, 0.1); cue("Ching") end },
		{ Name = "Fine bruciatura GRANDE", Old = function() snd(9119221465, 0.5, 1, 0.2, 2.7) end, New = function() snd(9119221465, 0.5, 1, 0.2, 1.4) end },
		{ Name = "Fine bruciatura JACKPOT", Note = "+ sting, monete, musica abbassata", Old = function() snd(9119221465, 0.5, 1, 0.2, 2.7) end, New = function() snd(9119221465, 0.5, 1, 0.2, 2.7); snd(9119221750, 1.0, 1, 0.6, 2.0); cue("Cascade"); Feedback.duck(0.5, 2.5) end },
		{ Name = "Batch completati (3)", Note = "stesso tono -> sale di un semitono", Old = function() series(3, 0.9, function() snd(9119220620, 0.55, 1, 0.1) end) end, New = function() series(3, 0.9, function(i) snd(9119220620, 0.55, 2 ^ ((i - 1) / 12), 0.1) end) end },
		{ Name = "Fornace (6 mazzette)", Note = "stesso tono -> sale mentre la riempi", Old = function() series(6, 0.13, function() snd(9114446852, 0.55, 1, 0, 0.42) end) end, New = function() series(6, 0.13, function(i) snd(9114446852, 0.55, 2 ^ ((i - 1) / 12), 0, 0.42) end) end },
		{ Name = "Upgrade (1 e 12 + traguardo)", Note = "uguale sempre -> sale col livello", Old = function() snd(9119220836, 0.6, 1, 0.25) end, New = function() snd(9119220836, 0.6, 0.925, 0.25); after(2.2, function() snd(9119220836, 0.6, 1.2, 0.25); snd(9119222499, 1.0, 1, 0.62) end) end },
		{ Name = "Pagamento token grande", Note = "un ching -> conteggio che accelera", Old = function() snd(CHING, 0.225, 1, 0.04) end, New = function() Feedback.countUp(8) end },
		{ Name = "Sacca piena", Note = "tonfo di un corpo -> sacco di carta + moneta", Old = function() snd(9113480917, 0.42, 1.08, 0.12) end, New = function() cue("BagFull") end },
		{ Name = "Sacca quasi piena (85%)", New = function() Feedback.bagNear() end },
		{ Name = "Gemme (3 di fila)", New = function() series(3, 0.18, function(i) cue("Gem", { speed = 1 + 0.05 * (i - 1) }) end) end },
	} },
	{ Title = "MENU E LOBBY", Rows = {
		{ Name = "Hover sui pulsanti (solo mouse)", New = function() cue("Hover") end },
		{ Name = "Acquisto riuscito", Note = "Robux shop, revive", New = function() cue("Purchase") end },
		{ Name = "Quest completata", Note = "jingle del jackpot -> chime", Old = function() snd(9119220836, 0.41, 1, 0.3) end, New = function() cue("Success"); cue("Ching", { speed = 1.15 }) end },
		{ Name = "Daily: apertura", Note = "whoosh -> click di apertura", Old = function() snd(9120972444, 0.5) end, New = function() cue("Open") end },
		{ Name = "Daily: giorno 1 poi giorno 6", Note = "uguale ogni giorno -> sale col giorno", Old = function() snd(CHING, 0.7); after(0.8, function() snd(CHING, 0.7) end) end, New = function() snd(CHING, 0.7, 1.0); after(0.8, function() snd(CHING, 0.7, 1.2); snd(CASCADE, 0.35) end) end },
		{ Name = "Ambiente casino' in lobby (10 s)", Note = "nuovo, molto basso", New = function() snd(9112817712, 0.12, 1, 20, 10) end },
	} },
	{ Title = "EVENTI", Rows = {
		{ Name = "Inizio evento buono", Note = "jingle del jackpot -> ding", Old = function() snd(9119220836, 0.45, 1, 0.3) end, New = function() snd(9119222212, 0.9, 1, 0.53) end },
		{ Name = "Sirena (avviso)", Note = "piu' bassa, solo all'avviso", Old = function() snd(9114024787, 0.3, 1, 0, 3.6) end, New = function() snd(9114024787, 0.22, 1, 0, 3.6) end },
		{ Name = "Fischietto delle guardie", Note = "piu' basso e corto", Old = function() snd(9125775930, 0.6) end, New = function() snd(9125775930, 0.45, 1, 0, 1.0) end },
		{ Name = "Monete della pioggia (6)", Note = "stesso tono -> scala che sale", Old = function() series(6, 0.12, function() snd(CHING, 0.4, 1, 0.04) end) end, New = function() series(6, 0.12, function(i) snd(CHING, 0.4, 1 + 0.05 * (i - 1), 0.04) end) end },
		{ Name = "Fine pioggia (incasso)", Note = "click -> monete + conteggio", Old = function() cue("Good") end, New = function() cue("Cascade"); Feedback.countUp(6) end },
		{ Name = "Raid perso", New = function() cue("EventLost") end },
		{ Name = "Boss al 20%", New = function() cue("BossLow") end },
		{ Name = "Furto delle guardie", Note = "ElevenLabs -> Pro Sound Effects", Old = function() snd(103708510171982, 0.6) end, New = function() snd(9113727630, 2.8, 1, 0, 0.22) end },
	} },
	{ Title = "ARMI, KO E REVIVE", Rows = {
		{ Name = "Royal Flush (ogni 5 colpi)", Note = "jingle -> blip corto", Old = function() snd(9119220620, 0.45, 1, 0.12) end, New = function() snd(9119220470, 0.5, 1, 0.1) end },
		{ Name = "Kill", Note = "tick -> ching acuto", Old = function() snd(9114126496, 0.55) end, New = function() cue("Kill"); snd(9114126496, 0.25, 1.2) end },
		{ Name = "Messo KO", Note = "tick di domino -> bonk + corno", Old = function() cue("RefuseKnock") end, New = function() cue("KO") end },
		{ Name = "Compagno a terra", New = function() cue("CrewDown") end },
		{ Name = "Rianimazione (tenuta 2 s)", Note = "nuovo: tono vetroso che sale", New = reviveHold },
		{ Name = "Rianimato", Note = "due click -> anello + monete", Old = function() cue("Good"); after(0.06, function() snd(9119717529, 0.26, 1.42) end) end, New = function() cue("Revived") end },
	} },
	{ Title = "FINE PARTITA", Rows = {
		{ Name = "Vittoria", Note = "jingle -> jingle + fanfara", Old = function() snd(9119220836, 0.8, 1, 0.3) end, New = function() stopMusic(); snd(9119220836, 0.8, 1, 0.3); after(1.2, function() cue("Victory") end) end },
		{ Name = "Game over", Note = "sting doppio -> tag comico", Old = function() snd(115055593775910, 0.5); after(0.02, function() snd(115055593775910, 0.5) end) end, New = function() stopMusic(); cue("Defeat") end },
		{ Name = "Conteggio risultati", New = function() Feedback.countUp(6) end },
		{ Name = "NEW BEST TIME", New = function() cue("NewBest") end },
	} },
	{ Title = "MUSICA (20 s; la musica del gioco si ferma)", Rows = {
		{ Name = "Lounge (rotazione, invariata)", Note = "Smooth Lounge Jazz, uno dei 5 brani originali", Old = function() previewMusic(83790710295419, 1) end },
		{ Name = "Get Out Of Town", Note = "fase finale (caveau sotto il 30%)", New = function() previewMusic(1839929823, 0.65 * 1.15) end },
		{ Name = "Freeway Shuffle (A)", Note = "fase finale", New = function() previewMusic(1840285743, 1.33 * 1.15) end },
		{ Name = "Doll's Boogie", Note = "fase finale", New = function() previewMusic(9039799667, 1.13 * 1.15) end },
	} },
}

-- UI -----------------------------------------------------------------------------------------------------
local FONT = Enum.Font.GothamBold
local function corner(parent: Instance, r: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = parent
end
local function label(parent: Instance, text: string, size: number, colour: Color3, font: Enum.Font?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Text = text
	l.TextSize = size
	l.TextColor3 = colour
	l.Font = font or FONT
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextTruncate = Enum.TextTruncate.AtEnd
	l.Parent = parent
	return l
end
local function button(parent: Instance, text: string, colour: Color3, width: number): TextButton
	local b = Instance.new("TextButton")
	b.AutoButtonColor = true
	b.BackgroundColor3 = colour
	b.Text = text
	b.TextColor3 = Color3.new(1, 1, 1)
	b.TextSize = 13
	b.Font = FONT
	b.Size = UDim2.fromOffset(width, 26)
	corner(b, 7)
	b.Parent = parent
	return b
end
local function flash(b: TextButton)
	local base = b.BackgroundColor3
	b.BackgroundColor3 = base:Lerp(Color3.new(1, 1, 1), 0.45)
	TweenService:Create(b, TweenInfo.new(0.35), { BackgroundColor3 = base }):Play()
end

local gui = Instance.new("ScreenGui")
gui.Name = "WH_SoundLab"
gui.ResetOnSpawn = false
gui.DisplayOrder = 60
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

local openButton = button(gui, "SOUND LAB (vecchio / nuovo)", Color3.fromRGB(20, 20, 24), 230)
openButton.AnchorPoint = Vector2.new(1, 1)
openButton.Position = UDim2.new(1, -8, 1, -40)
openButton.BackgroundTransparency = 0.15

local panel = Instance.new("Frame")
panel.Name = "Panel"
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.Position = UDim2.fromScale(0.5, 0.5)
panel.Size = UDim2.new(0, 680, 0.86, 0)
panel.BackgroundColor3 = Color3.fromRGB(22, 22, 28)
panel.Visible = false
corner(panel, 14)
local stroke = Instance.new("UIStroke")
stroke.Color = Color3.fromRGB(255, 210, 40)
stroke.Thickness = 2
stroke.Parent = panel
panel.Parent = gui

local title = label(panel, "SOUND LAB: confronta i suoni vecchi e nuovi", 20, Color3.fromRGB(255, 225, 60))
title.Position = UDim2.fromOffset(16, 10)
title.Size = UDim2.new(1, -220, 0, 26)
local sub = label(panel, "VECCHIO = prima del 29/11   NUOVO = ora nel gioco   - = prima non c'era", 13, Color3.fromRGB(190, 190, 200), Enum.Font.Gotham)
sub.Position = UDim2.fromOffset(16, 38)
sub.Size = UDim2.new(1, -32, 0, 18)

local closeButton = button(panel, "CHIUDI", Color3.fromRGB(70, 70, 80), 80)
closeButton.AnchorPoint = Vector2.new(1, 0)
closeButton.Position = UDim2.new(1, -12, 0, 12)
closeButton.Modal = true -- frees the first-person mouse while the panel is open
local stopButton = button(panel, "STOP", Color3.fromRGB(150, 40, 40), 80)
stopButton.AnchorPoint = Vector2.new(1, 0)
stopButton.Position = UDim2.new(1, -100, 0, 12)

local list = Instance.new("ScrollingFrame")
list.Position = UDim2.fromOffset(10, 64)
list.Size = UDim2.new(1, -20, 1, -74)
list.BackgroundTransparency = 1
list.BorderSizePixel = 0
list.ScrollBarThickness = 8
list.CanvasSize = UDim2.new()
list.AutomaticCanvasSize = Enum.AutomaticSize.Y
list.ScrollingDirection = Enum.ScrollingDirection.Y
list.Parent = panel
local layout = Instance.new("UIListLayout")
layout.Padding = UDim.new(0, 4)
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Parent = list

local OLD_COLOUR = Color3.fromRGB(140, 60, 60)
local NEW_COLOUR = Color3.fromRGB(40, 140, 70)
local OFF_COLOUR = Color3.fromRGB(55, 55, 62)
local order = 0
local toggleButtons: { TextButton } = {}
local function setLabel(b: TextButton)
	local v = ReplicatedStorage:GetAttribute("GrabSoundSet")
	b.Text = "IN GIOCO: " .. (if v == "A" or v == "B" then v else "C")
end
local function hook(b: TextButton, f: (() -> ())?)
	if f then
		local run = f
		b.Activated:Connect(function()
			flash(b)
			run()
		end)
	end
end
for _, section in SECTIONS do
	order += 1
	local head = label(list, section.Title, 15, Color3.fromRGB(255, 210, 40))
	head.Size = UDim2.new(1, -12, 0, 26)
	head.LayoutOrder = order
	for _, row in section.Rows do
		order += 1
		local frame = Instance.new("Frame")
		frame.Size = UDim2.new(1, -12, 0, 40)
		frame.BackgroundColor3 = Color3.fromRGB(32, 32, 40)
		frame.LayoutOrder = order
		corner(frame, 8)
		frame.Parent = list
		local name = label(frame, row.Name, 14, Color3.new(1, 1, 1))
		name.Position = UDim2.fromOffset(10, 3)
		name.Size = UDim2.new(1, -330, 0, 18)
		if row.Note then
			local note = label(frame, row.Note, 11, Color3.fromRGB(170, 170, 180), Enum.Font.Gotham)
			note.Position = UDim2.fromOffset(10, 21)
			note.Size = UDim2.new(1, -330, 0, 15)
		end
		local oldB = button(frame, if row.Old then "VECCHIO" else "-", if row.Old then OLD_COLOUR else OFF_COLOUR, 96)
		oldB.AnchorPoint = Vector2.new(1, 0.5)
		oldB.Position = UDim2.new(1, -112, 0.5, 0)
		oldB.AutoButtonColor = row.Old ~= nil
		local newB = button(frame, if row.New then "NUOVO" else "-", if row.New then NEW_COLOUR else OFF_COLOUR, 96)
		newB.AnchorPoint = Vector2.new(1, 0.5)
		newB.Position = UDim2.new(1, -8, 0.5, 0)
		newB.AutoButtonColor = row.New ~= nil
		hook(oldB, row.Old)
		hook(newB, row.New)
		if row.GoldToggle then
			local g = button(frame, "", Color3.fromRGB(150, 120, 30), 100)
			g.AnchorPoint = Vector2.new(1, 0.5)
			g.Position = UDim2.new(1, -216, 0.5, 0)
			local ORDER = { "Classic", "New1", "New2", "New3", "Chime" }
			local function current(): string
				local v = ReplicatedStorage:GetAttribute("GoldSound")
				return if typeof(v) == "string" then v else "Classic"
			end
			local function paint()
				g.Text = "ORO: " .. current()
			end
			paint()
			ReplicatedStorage:GetAttributeChangedSignal("GoldSound"):Connect(paint)
			g.Activated:Connect(function()
				flash(g)
				local i = table.find(ORDER, current()) or 1
				ReplicatedStorage:SetAttribute("GoldSound", ORDER[i % #ORDER + 1])
			end)
		end
		if row.Toggle then
			local t = button(frame, "", Color3.fromRGB(60, 80, 150), 100)
			t.AnchorPoint = Vector2.new(1, 0.5)
			t.Position = UDim2.new(1, -216, 0.5, 0)
			setLabel(t)
			table.insert(toggleButtons, t)
			t.Activated:Connect(function()
				flash(t)
				local v = ReplicatedStorage:GetAttribute("GrabSoundSet")
				ReplicatedStorage:SetAttribute("GrabSoundSet", if v == "A" then "B" elseif v == "B" then "C" else "A")
			end)
		end
	end
end
ReplicatedStorage:GetAttributeChangedSignal("GrabSoundSet"):Connect(function()
	for _, b in toggleButtons do
		setLabel(b)
	end
end)

local preloaded = false
local function setOpen(open: boolean)
	panel.Visible = open
	if open then
		list.CanvasPosition = Vector2.zero
	end
	openButton.Text = if open then "SOUND LAB (chiudi)" else "SOUND LAB (vecchio / nuovo)"
	if not open then
		stopAll()
	elseif not preloaded then
		preloaded = true
		task.spawn(function()
			local ids = { 9125980435, 9116274415, 9118984798, 9120956051, 9117197405, 9113776610, 9113728057, 9119414091, 9125674114,
				9119221465, 9119220620, 9119221750, 9114446852, 9119220836, 9119222499, 9113480917, 9120972444, 9112817712, 9119222212,
				9114024787, 9125775930, 103708510171982, 9113727630, 9119220470, 9114126496, 9125605298, 115055593775910 }
			local sounds = {}
			for _, id in ids do
				local s = Instance.new("Sound")
				s.SoundId = rid(id)
				table.insert(sounds, s)
			end
			pcall(function()
				ContentProvider:PreloadAsync(sounds)
			end)
		end)
	end
end
openButton.Activated:Connect(function()
	setOpen(not panel.Visible)
end)
closeButton.Activated:Connect(function()
	setOpen(false)
end)
stopButton.Activated:Connect(function()
	flash(stopButton)
	stopAll()
end)

local function showLab()
	local on = ReplicatedStorage:GetAttribute("DevSoundLab") == true
	gui.Enabled = on
	if not on and panel.Visible then
		setOpen(false)
	end
end
showLab()
ReplicatedStorage:GetAttributeChangedSignal("DevSoundLab"):Connect(showLab)

gui.Parent = player:WaitForChild("PlayerGui")
