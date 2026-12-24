--!strict
-- Burn machines: the "Deposit" action (bag -> machine queue) and processing.
-- A machine is a Model with a PrimaryPart under Workspace.Casino.BurnMachines. Its PrimaryPart holds a
-- ProximityPrompt with attribute Action = "Deposit" and a BillboardGui "Status" with a TextLabel "Label".
-- Every deposit is one batch. Batches burn one at a time (always consumed: no wins, no stake), each at its own even
-- money rate so that it lasts batchSeconds (Agent B, user 2026-11-15: more items take longer, but not in proportion).
-- Tokens are paid every second for what burned (payBurned).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LoopConfig = require(ReplicatedStorage.Shared.LoopConfig)
local LoopState = require(script.Parent.LoopState)
-- Fornace turbo (talent, Agent B 2026-11-18, record B-2026-11-18-gem-skill-tree): a deposit's rate goes through TalentSystem
local TalentSystem = require(script.Parent.TalentSystem)
-- the tutorial's faster burns (A, 2026-11-22): TutorialSystem is required on first use
local tutorialConfig = require(ReplicatedStorage.Shared.TutorialConfig)
local tutorialSystem: any = nil

local MachineSystem = {}

type Batch = { Size: number, Remaining: number, Rate: number, Speed: number, Values: { number }, Into: number, Count: number?, Owner: Player?, Extra: number?, Instant: boolean? } -- Rate: the depositor's BurnSpeed (HOT MACHINES x); Speed: money burned per second
-- Robux passes (Agent B, 2026-11-21, record B-2026-11-21-robux-shop-prices-perks; hooks set by Systems/ShopPerks):
--   Owner / Extra: 2x MONEY pays the depositor their own deposit again (Extra = 1), on top of everybody's share.
--   Instant: INSTANT BURN puts the deposit first and burns it in INSTANT_SECONDS; the queue's re-timing leaves it alone.
local INSTANT_SECONDS = 0.6
-- (B, 2026-12-17, record B-2026-12-17-classes-stronger) the extra-pay hook also gets the deposit's item count and the bag
-- spots it took: TalentService sets it to ShopPerks.ExtraPay + TalentSystem.ClassDeposit (HOT DROP counts deposits of a
-- quarter bag, in spots; GETAWAY sees the bag emptied)
local extraPayHook: ((Player, number, number) -> number)? = nil
local instantHook: ((Player) -> boolean)? = nil
function MachineSystem.SetPerkHooks(extraPay: (Player, number, number) -> number, instant: (Player) -> boolean)
	extraPayHook = extraPay
	instantHook = instant
end
-- Values: the value of every item still unburned in this batch (in burn order); Into: money already burned of Values[1].
-- The machine publishes how many items are still inside as the model attribute ItemsLeft (shown above it).
-- Economy v5 (Agent A, 2026-11-16): every item kind's value, cash packs included (Shared.Economy.Kinds)
local Economy = require(ReplicatedStorage.Shared.Economy)
local ITEM_VALUE: { [string]: number } = {}
for kind, def in Economy.Kinds do
	ITEM_VALUE[kind] = def.Value
end

-- Burn time (Agent B, user 2026-11-15): a deposit of n items burns in (BURN_BASE + BURN_PER_SQRT x sqrt(n)) seconds,
-- divided by sqrt(HOT MACHINES x). More items take longer, but not in proportion (1000 items ~42 s at x1, ~24 s at x3,
-- not minutes); a small bag lasts long enough to see the machine's animations (10 items ~6.5 s at x1, ~3.7 s at x3).
-- The conveyor (DepositFx) lasts exactly as long, through BurnTimeLeft. Tokens are unchanged, only spread over it.
-- User 2026-11-17 (Agent A, record A-2026-11-17-glow-tool-rhythm-furnace): the numbers and the formula moved to
-- Shared.Economy (Economy.Burn, Economy.BurnSeconds). The furnace is slower at x1 (time is now divided by the x itself,
-- not by its square root) and as fast as before at x3: 200 items ~35 s at x1, ~11.6 s at x3.
local function batchSeconds(items: number, rate: number): number
	return Economy.BurnSeconds(items, rate)
end
-- Deposits that arrive while the machine burns join one burn (Agent B, user 2026-11-15, co-op balance): if burning
-- everything still inside as ONE deposit (batchSeconds of all its items, at their mean HOT MACHINES x) is quicker than
-- one batch after the other, the whole queue is re-timed to that and burns evenly from then on. So several players'
-- bags take about as long as one big bag (no long wait at the end of a co-op game). A lone deposit burns as before, and
-- a deposit never slows down what is already burning.
local function retime(machine: any)
	if #machine.Queue < 2 then
		return
	end
	local items, money, rated, current = 0, 0, 0, 0
	for _, b in machine.Queue do
		if b.Instant then
			continue -- INSTANT BURN (B, 2026-11-21) keeps its own speed
		end
		local n = (b.Count or #b.Values) * (if b.Size > 0 then b.Remaining / b.Size else 0)
		items += n
		money += b.Remaining
		rated += n * b.Rate
		current += b.Remaining / b.Speed
	end
	if items <= 0 or money <= 0 then
		return
	end
	local merged = batchSeconds(items, rated / items)
	if merged >= current then
		return
	end
	local speed = math.max(0.01, money / merged)
	for _, b in machine.Queue do
		if not b.Instant then
			b.Speed = speed
		end
	end
end

-- Shown count = each batch's items scaled by the share of its money still unburned (rounded up). It counts down
-- steadily and never stalls on a gold bar or diamond (user 2026-11-12: the exact per-item count looked stuck).
local function itemsLeft(machine: any): number
	local n = 0
	for _, batch in machine.Queue do
		local count = batch.Count or #batch.Values
		if batch.Size > 0 and batch.Remaining > 0 then
			n += math.ceil(count * batch.Remaining / batch.Size - 1e-6)
		end
	end
	return n
end
type Machine = {
	Model: Model,
	Queue: { Batch },
	Unpaid: number?, -- money burned since the last payout (tokens are paid every second while burning)
	PayTimer: number?,
	Queued: number, -- total money still in this machine
	QueuedItems: number, -- items still in this machine (its capacity is counted in items, user 2026-11-13)
	BurnCarry: number, -- fractional money not yet burned (only whole units are burned)
	TokenCarry: number, -- money not yet converted into a whole token
	Label: TextLabel?,
	LabelTimer: number,
}

local machines: { [Model]: Machine } = {}

-- Seconds of burning still to go and the speed of the batch burning now, on the model (Agent A, user 2026-11-14): every
-- client runs the conveyor animation for exactly that long, paced by that speed, so the cash on the belts never goes on
-- after the burn (and the money) is done.
local function publishBurn(machine: Machine)
	local t = 0
	for _, batch in machine.Queue do
		t += batch.Remaining / batch.Speed
	end
	local head = machine.Queue[1]
	if head then
		t = math.max(0, t - machine.BurnCarry / head.Speed) -- the fraction already under way
	end
	machine.Model:SetAttribute("BurnTimeLeft", t)
	machine.Model:SetAttribute("BurnSpeed", if head then head.Rate else 1)
end

-- what all machines show above them (ItemsLeft), summed for the vault bar, which counts items (Agent A, 2026-11-13)
local function pushItemsInMachines()
	local n = 0
	for _, m in machines do
		n += (m.Model:GetAttribute("ItemsLeft") :: number?) or 0
	end
	LoopState.SetItemsInMachines(n)
end

local function formatNumber(n: number): string
	local s = tostring(math.floor(n))
	local formatted = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (formatted:gsub("^,", ""))
end

local function refreshLabel(machine: Machine)
	local label = machine.Label
	if not label then
		return
	end
	if machine.Queued <= 0 then
		label.Text = string.format("IDLE\n0 / %s ITEMS", formatNumber(LoopConfig.MachineCapacity))
	else
		label.Text = string.format(
			"BURNING\n%s / %s ITEMS",
			formatNumber(machine.QueuedItems),
			formatNumber(LoopConfig.MachineCapacity)
		)
	end
end

function MachineSystem.Init(casino: Folder)
	local folder = casino:WaitForChild("BurnMachines")
	for _, model in folder:GetChildren() do
		if model:IsA("Model") and model.PrimaryPart then
			local status = model.PrimaryPart:FindFirstChild("Status")
			local label = if status then status:FindFirstChild("Label") else nil
			local machine: Machine = {
				Model = model,
				Queue = {},
				Queued = 0,
				QueuedItems = 0,
				BurnCarry = 0,
				TokenCarry = 0,
				Label = if label and label:IsA("TextLabel") then label else nil,
				LabelTimer = 0,
			}
			machines[model] = machine
			model:SetAttribute("Burning", false) -- read by clients for machine sounds (Agent A)
		model:SetAttribute("ItemsLeft", 0) -- items still inside, shown above the machine (Agent A)
			model:SetAttribute("BatchesCompleted", 0) -- read by clients for machine animations (Agent B)
			model:SetAttribute("BurnTimeLeft", 0) -- read by clients for the conveyor animation (Agent A)
			model:SetAttribute("BurnSpeed", 1)
			refreshLabel(machine)
		end
	end
end

local fullNoticeAt: { [Player]: number } = {} -- the last "machine full" notice per player (cleared on leave)
game:GetService("Players").PlayerRemoving:Connect(function(p) fullNoticeAt[p] = nil end)
-- Bag -> machine. `quiet` skips the notices (auto-deposit runs every few frames while a player stands on the dais).
-- Returns the money moved and the items moved by kind.
function MachineSystem.DepositInto(player: Player, model: Model, quiet: boolean?): (number, { [string]: number }?)
	if LoopState.IsCompleted() then
		return 0, nil
	end
	local machine = machines[model]
	local data = LoopState.GetPlayer(player)
	if not machine or not data then
		return 0, nil
	end
	if data.Bag <= 0 then
		if not quiet then LoopState.Notify(player, "Your bag is empty: grab cash in the vault", "bad:empty") end
		return 0, nil
	end
	local free = LoopConfig.MachineCapacity - machine.QueuedItems -- room in items: a diamond takes one place, like a bundle
	if free <= 0 then
		-- on the pad (quiet) too, at most once every 4 s per player (Agent A, 2026-11-21: the belts just stopped, with no reason shown)
		local now = os.clock()
		if not quiet or now - (fullNoticeAt[player] or -math.huge) >= 4 then
			fullNoticeAt[player] = now
			LoopState.Notify(player, "This machine is full: wait for it to burn", "bad:machine")
		end
		return 0, nil
	end
	local moved, items = LoopState.MoveBagToMachine(player, free)
	if moved > 0 then
		local values = {}
		local spots = 0 -- (B, 2026-12-17) the bag spots this deposit took (a pack of 5 / 25 / 100 takes 3 / 8 / 20)
		for kind, n in items or {} do
			spots += n * LoopState.ItemSpots(kind)
			for _ = 1, n do
				table.insert(values, ITEM_VALUE[kind] or LoopConfig.BundleValue)
			end
		end
		for i = #values, 2, -1 do
			local j = math.random(1, i)
			values[i], values[j] = values[j], values[i]
		end
		local rate = TalentSystem.DepositRate(player, LoopState.GetStat(player, "BurnSpeed", 1), #values)
		-- (Agent A, 2026-11-22, user: "in the tutorial make the burn go faster", answer x3) a player in the tutorial burns faster
		tutorialSystem = tutorialSystem or require(script.Parent:WaitForChild("TutorialSystem") :: ModuleScript)
		if tutorialSystem.IsActive(player) then
			rate *= tutorialConfig.BurnSpeed or 1
		end
		local speed = math.max(0.01, moved / batchSeconds(#values, rate))
		local extraFn, instantFn = extraPayHook, instantHook
		local extra = if extraFn then extraFn(player, #values, spots) else 0
		local instant = instantFn ~= nil and instantFn(player)
		local batch: Batch = { Size = moved, Remaining = moved, Rate = rate, Speed = speed, Values = values, Into = 0, Count = #values,
			Owner = if extra > 0 then player else nil, Extra = if extra > 0 then extra else nil, Instant = if instant then true else nil }
		if instant then
			batch.Speed = math.max(0.01, moved / INSTANT_SECONDS)
			table.insert(machine.Queue, 1, batch) -- burns first, at once
		else
			table.insert(machine.Queue, batch)
			retime(machine)
		end
		machine.Queued += moved
		machine.QueuedItems += #values
		machine.Model:SetAttribute("ItemsLeft", itemsLeft(machine))
		machine.Model:SetAttribute("Burning", true)
		publishBurn(machine)
		refreshLabel(machine)
		pushItemsInMachines()
	end
	return moved, items
end

function MachineSystem.Deposit(player: Player, prompt: ProximityPrompt)
	local model = prompt:FindFirstAncestorOfClass("Model")
	if model then
		MachineSystem.DepositInto(player, model)
	end
end

-- Tokens are credited every second for what burned in that second (user 2026-11-12), not at the end of a batch.
local PAY_EVERY = 1
local function payBurned(machine: Machine)
	local money = (machine.Unpaid or 0) + machine.TokenCarry
	local tokens = math.floor(money / LoopConfig.MoneyPerToken)
	machine.TokenCarry = money - tokens * LoopConfig.MoneyPerToken
	machine.Unpaid = 0
	machine.PayTimer = 0
	if tokens > 0 then
		LoopState.GiveTokensToAll(tokens)
	end
	-- 2x MONEY (B, 2026-11-21): the depositor's own burned money again, to them only
	local extra = (machine :: any).ExtraMoney :: { [Player]: number }?
	if extra then
		for owner, m in extra do
			local t = math.floor(m / LoopConfig.MoneyPerToken)
			extra[owner] = m - t * LoopConfig.MoneyPerToken
			if t > 0 and owner.Parent then
				LoopState.GiveTokensTo(owner, t)
			end
			if not owner.Parent then
				extra[owner] = nil
			end
		end
	end
end

local function finishBatch(machine: Machine, batch: Batch)
	local model = machine.Model -- one-shot Complete/Jackpot animation on clients (Agent B)
	model:SetAttribute("BatchesCompleted", ((model:GetAttribute("BatchesCompleted") :: number?) or 0) + 1)
end

function MachineSystem.Step(dt: number)
	for _, machine in machines do
		if machine.Queued > 0 then
			local head = machine.Queue[1]
			machine.BurnCarry += (if head then head.Speed else LoopConfig.BurnRate) * dt
			local budget = math.floor(machine.BurnCarry)
			machine.BurnCarry -= budget
			while budget > 0 and #machine.Queue > 0 do
				local batch = machine.Queue[1]
				local take = math.min(budget, batch.Remaining)
				batch.Remaining -= take
				machine.Queued -= take
				budget -= take
				LoopState.Burn(take)
				machine.Unpaid = (machine.Unpaid or 0) + take
				if batch.Owner and batch.Extra then
					local m = machine :: any
					m.ExtraMoney = m.ExtraMoney or {}
					m.ExtraMoney[batch.Owner] = (m.ExtraMoney[batch.Owner] or 0) + take * batch.Extra
				end
				-- an item is gone once its whole value has burned
				batch.Into += take
				local before = #batch.Values
				while #batch.Values > 0 and batch.Into >= batch.Values[1] do
					batch.Into -= batch.Values[1]
					table.remove(batch.Values, 1)
				end
				if batch.Remaining <= 0 then
					table.clear(batch.Values)
				end
				machine.QueuedItems -= before - #batch.Values
				if #batch.Values ~= before then
					machine.Model:SetAttribute("ItemsLeft", itemsLeft(machine))
				end
				if batch.Remaining <= 0 then
					table.remove(machine.Queue, 1)
					finishBatch(machine, batch)
					publishBurn(machine) -- the next batch may burn at another speed
				end
			end
			local shown = itemsLeft(machine)
			if shown ~= machine.Model:GetAttribute("ItemsLeft") then
				machine.Model:SetAttribute("ItemsLeft", shown)
			end
			machine.PayTimer = (machine.PayTimer or 0) + dt
			if machine.PayTimer >= PAY_EVERY or machine.Queued <= 0 then
				payBurned(machine)
			end
			if machine.Queued <= 0 then
				machine.QueuedItems = 0
				machine.Model:SetAttribute("ItemsLeft", 0)
				machine.BurnCarry = 0
				machine.Model:SetAttribute("Burning", false)
			end
			machine.LabelTimer += dt
			if machine.LabelTimer >= 0.2 or machine.Queued <= 0 then
				machine.LabelTimer = 0
				refreshLabel(machine)
				publishBurn(machine) -- 5 times a second; clients count it down in between
			end
		end
	end
	pushItemsInMachines()
end

-- (A, 2026-11-28, record A-2026-11-28-test-heist) the test heist's RESET: every machine empty and idle; LoopState.TestRestore
-- drops their money at the same time
function MachineSystem.ResetAll()
	for _, machine in machines do
		table.clear(machine.Queue)
		machine.Queued = 0
		machine.QueuedItems = 0
		machine.BurnCarry = 0
		machine.Unpaid = 0
		machine.PayTimer = 0
		;(machine :: any).ExtraMoney = nil
		machine.Model:SetAttribute("ItemsLeft", 0)
		machine.Model:SetAttribute("Burning", false)
		refreshLabel(machine)
		publishBurn(machine)
	end
	pushItemsInMachines()
end

-- (Agent A, 2026-11-30, record A-2026-11-30-quit-points-data-safety, heist save slots): Systems/HeistSave only (read only). The money still to burn or to pay in every
-- machine: a saved heist counts it as tokens already paid, since a furnace's queue is not saved.
function MachineSystem.PendingMoney(): number
	local money = 0
	for _, machine in machines do
		money += machine.Queued + (machine.Unpaid or 0) + machine.TokenCarry
	end
	return money
end

return MachineSystem
