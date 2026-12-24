--!strict
-- Burn machine sounds (client). While a machine burns money (Model attribute "Burning" set by
-- MachineSystem), a 3D loop of coins pouring plays from it, fading in and out.
-- Works for every Model under Workspace.Casino.BurnMachines, including ones added later.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local loopSource = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Sounds"):WaitForChild("MachineCoinsLoop") :: Sound
local machinesFolder = workspace:WaitForChild("Casino"):WaitForChild("BurnMachines")

local FADE = 0.35

local function attach(model: Instance)
	if not model:IsA("Model") then
		return
	end
	-- the model's parts can replicate after the model itself: wait (up to 15 s) for a part to attach to
	local anchor: BasePart? = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true)
	local deadline = os.clock() + 15
	while not anchor and os.clock() < deadline do
		task.wait(0.2)
		anchor = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true)
	end
	if not anchor or loopSource.SoundId == "" then
		return
	end
	local sound = loopSource:Clone()
	sound.Name = "CoinsLoop"
	sound.Looped = true
	sound.Volume = 0
	sound.SoundGroup = game:GetService("SoundService"):FindFirstChild("SFX") :: SoundGroup? -- (A, 2026-11-29 sound pass) clone had no group
	sound.RollOffMode = Enum.RollOffMode.InverseTapered
	sound.RollOffMinDistance = 8
	sound.RollOffMaxDistance = 70
	sound.Parent = anchor
	local target = loopSource.Volume
	local tween: Tween? = nil
	local function update()
		local burning = model:GetAttribute("Burning") == true
		if tween then
			tween:Cancel()
		end
		if burning then
			if not sound.IsPlaying then
				sound.TimePosition = math.random() * math.max(sound.TimeLength - 0.1, 0)
				sound:Play()
			end
			tween = TweenService:Create(sound, TweenInfo.new(FADE), { Volume = target })
			tween:Play()
		else
			local fade = TweenService:Create(sound, TweenInfo.new(FADE), { Volume = 0 })
			tween = fade
			fade.Completed:Once(function(state)
				if state == Enum.PlaybackState.Completed then
					sound:Stop()
				end
			end)
			fade:Play()
		end
	end
	model:GetAttributeChangedSignal("Burning"):Connect(update)
	update()
end

for _, child in machinesFolder:GetChildren() do
	task.spawn(attach, child)
end
machinesFolder.ChildAdded:Connect(function(child)
	task.spawn(attach, child)
end)
