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

local MachineSystem = {}

type Batch = { Size: number, Remaining: number, Rate: number, Speed: number, Values: { number }, Into: number, Count: number? } -- Rate: the depositor's BurnSpeed (HOT MACHINES x); Speed: money burned per second
-- Values: the value of every item still unburned in this batch (in burn order); Into: money already burned of Values[1].
-- The machine publishes how many items are still inside as the model attribute ItemsLeft (shown above it).
local ITEM_VALUE = { Cash = LoopConfig.BundleValue, Gold = LoopConfig.Gold.Value, Diamond = LoopConfig.Diamond.Value }

-- Burn time (Agent B, user 2026-11-15): a deposit of n items burns in (BURN_BASE + BURN_PER_SQRT x sqrt(n)) seconds,
-- divided by sqrt(HOT MACHINES x). More items take longer, but not in proportion (1000 items ~42 s at x1, ~24 s at x3,
-- not minutes); a small bag lasts long enough to see the machine's animations (10 items ~6.5 s at x1, ~3.7 s at x3).
-- The conveyor (DepositFx) lasts exactly as long, through BurnTimeLeft. Tokens are unchanged, only spread over it.
local BURN_BASE = 2.5
local BURN_PER_SQRT = 1.25
local function batchSeconds(items: number, rate: number): number
	return (BURN_BASE + BURN_PER_SQRT * math.sqrt(math.max(1, items))) / math.sqrt(math.max(0.1, rate))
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
		b.Speed = speed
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
		if not quiet then LoopState.Notify(player, "Your bag is empty: grab cash in the vault") end
		return 0, nil
	end
	local free = LoopConfig.MachineCapacity - machine.QueuedItems -- room in items: a diamond takes one place, like a bundle
	if free <= 0 then
		if not quiet then LoopState.Notify(player, "This machine is full: wait for it to burn") end
		return 0, nil
	end
	local moved, items = LoopState.MoveBagToMachine(player, free)
	if moved > 0 then
		local values = {}
		for kind, n in items or {} do
			for _ = 1, n do
				table.insert(values, ITEM_VALUE[kind] or LoopConfig.BundleValue)
			end
		end
		for i = #values, 2, -1 do
			local j = math.random(1, i)
			values[i], values[j] = values[j], values[i]
		end
		local rate = LoopState.GetStat(player, "BurnSpeed", 1)
		local speed = math.max(0.01, moved / batchSeconds(#values, rate))
		table.insert(machine.Queue, { Size = moved, Remaining = moved, Rate = rate, Speed = speed, Values = values, Into = 0, Count = #values })
		retime(machine)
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

return MachineSystem
