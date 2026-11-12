--!strict
-- Burn machines: the "Deposit" action (bag -> machine queue) and processing.
-- A machine is a Model with a PrimaryPart under Workspace.Casino.BurnMachines. Its PrimaryPart holds a
-- ProximityPrompt with attribute Action = "Deposit" and a BillboardGui "Status" with a TextLabel "Label".
-- Every deposit is one batch. Batches burn one at a time at BurnRate money/s (always consumed: no wins,
-- no stake). When a batch finishes, every player in the server receives batch / MoneyPerToken tokens.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LoopConfig = require(ReplicatedStorage.Shared.LoopConfig)
local LoopState = require(script.Parent.LoopState)

local MachineSystem = {}

type Batch = { Size: number, Remaining: number, Rate: number } -- Rate: the depositor's BurnSpeed
type Machine = {
	Model: Model,
	Queue: { Batch },
	Queued: number, -- total money still in this machine
	BurnCarry: number, -- fractional money not yet burned (only whole units are burned)
	TokenCarry: number, -- money not yet converted into a whole token
	Label: TextLabel?,
	LabelTimer: number,
}

local machines: { [Model]: Machine } = {}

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
		label.Text = string.format("IDLE\n0 / %s", formatNumber(LoopConfig.MachineCapacity))
	else
		label.Text = string.format(
			"BURNING\n%s / %s",
			formatNumber(machine.Queued),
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
				BurnCarry = 0,
				TokenCarry = 0,
				Label = if label and label:IsA("TextLabel") then label else nil,
				LabelTimer = 0,
			}
			machines[model] = machine
			model:SetAttribute("Burning", false) -- read by clients for machine sounds (Agent A)
			model:SetAttribute("BatchesCompleted", 0) -- read by clients for machine animations (Agent B)
			refreshLabel(machine)
		end
	end
end

function MachineSystem.Deposit(player: Player, prompt: ProximityPrompt)
	if LoopState.IsCompleted() then
		return
	end
	local model = prompt:FindFirstAncestorOfClass("Model")
	local machine = if model then machines[model] else nil
	local data = LoopState.GetPlayer(player)
	if not machine or not data then
		return
	end
	if data.Bag <= 0 then
		LoopState.Notify(player, "Your bag is empty: grab cash in the vault")
		return
	end
	local free = LoopConfig.MachineCapacity - machine.Queued
	if free <= 0 then
		LoopState.Notify(player, "This machine is full: wait for it to burn")
		return
	end
	local moved = LoopState.MoveBagToMachine(player, free)
	if moved > 0 then
		table.insert(machine.Queue, { Size = moved, Remaining = moved, Rate = LoopState.GetStat(player, "BurnSpeed", 1) })
		machine.Queued += moved
		machine.Model:SetAttribute("Burning", true)
		refreshLabel(machine)
	end
end

local function finishBatch(machine: Machine, batch: Batch)
	local money = batch.Size + machine.TokenCarry
	local tokens = math.floor(money / LoopConfig.MoneyPerToken)
	machine.TokenCarry = money - tokens * LoopConfig.MoneyPerToken
	LoopState.GiveTokensToAll(tokens)
	local model = machine.Model -- one-shot Complete/Jackpot animation on clients (Agent B)
	model:SetAttribute("BatchesCompleted", ((model:GetAttribute("BatchesCompleted") :: number?) or 0) + 1)
end

function MachineSystem.Step(dt: number)
	for _, machine in machines do
		if machine.Queued > 0 then
			local head = machine.Queue[1]
			machine.BurnCarry += LoopConfig.BurnRate * (if head then head.Rate else 1) * dt
			local budget = math.floor(machine.BurnCarry)
			machine.BurnCarry -= budget
			while budget > 0 and #machine.Queue > 0 do
				local batch = machine.Queue[1]
				local take = math.min(budget, batch.Remaining)
				batch.Remaining -= take
				machine.Queued -= take
				budget -= take
				LoopState.Burn(take)
				if batch.Remaining <= 0 then
					table.remove(machine.Queue, 1)
					finishBatch(machine, batch)
				end
			end
			if machine.Queued <= 0 then
				machine.BurnCarry = 0
				machine.Model:SetAttribute("Burning", false)
			end
			machine.LabelTimer += dt
			if machine.LabelTimer >= 0.2 or machine.Queued <= 0 then
				machine.LabelTimer = 0
				refreshLabel(machine)
			end
		end
	end
end

return MachineSystem
