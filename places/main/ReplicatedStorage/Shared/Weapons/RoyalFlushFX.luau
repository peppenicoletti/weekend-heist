--!strict
-- RoyalFlushFX (Agent B, 2026-11-20, record B-2026-11-20-black-market-gear): the Royal Flush's own baked clips (the user's
-- royal-flush.glb: Idle, Fire, Penetration, FiveCardFlush, Reload; data in Shared/GearData/RoyalFlush) on a model, with
-- Shared/GltfNodeAnim. WeaponController uses it for the own viewmodel: Idle loops, Fire on a shot, FiveCardFlush on the
-- flush, Reload on a reload; a clip that ends crossfades back to Idle.
--   local r = RoyalFlushFX.new(model)  -- after the model was scaled (its AnimScale follows model:GetScale())
--   RoyalFlushFX.play(r, "Fire")
--   RoyalFlushFX.step(r)                -- every frame, after the model's PrimaryPart is placed

local Shared = script.Parent.Parent
local GltfNodeAnim = require(Shared:WaitForChild("GltfNodeAnim"))
local anim = GltfNodeAnim.new(Shared:WaitForChild("GearData"):WaitForChild("RoyalFlush"))

local LOOP = { Idle = true }
local FADE = 0.12

export type Rig = { Rig: any, Pose: any, A: any, B: any, Clip: string, T: number, Prev: string?, PrevT: number, Fade: number, Last: number }

local RoyalFlushFX = {}

function RoyalFlushFX.new(model: Model): Rig?
	local base = model:GetAttribute("AnimScaleBase")
	if typeof(base) ~= "number" then
		base = model:GetAttribute("AnimScale")
	end
	if typeof(base) ~= "number" then
		return nil
	end
	model:SetAttribute("AnimScaleBase", base)
	model:SetAttribute("AnimScale", base * model:GetScale())
	local rig = anim.BuildRig(model)
	if not rig then
		return nil
	end
	return { Rig = rig, Pose = anim.NewPose(), A = anim.NewPose(), B = anim.NewPose(), Clip = "Idle", T = 0, Prev = nil, PrevT = 0, Fade = 1, Last = os.clock() }
end

function RoyalFlushFX.play(r: Rig?, clip: string)
	if not r or not anim.Clips[clip] then
		return
	end
	r.Prev, r.PrevT = r.Clip, r.T
	r.Clip, r.T = clip, 0
	r.Fade = 0
end

function RoyalFlushFX.step(r: Rig?)
	if not r then
		return
	end
	local now = os.clock()
	local dt = math.min(now - r.Last, 0.1)
	r.Last = now
	local c = anim.Clips[r.Clip]
	r.T += dt
	if c and r.T >= c.Duration then
		if LOOP[r.Clip] then
			r.T %= math.max(c.Duration, 0.01)
		else
			r.Prev, r.PrevT = r.Clip, c.Duration
			r.Clip, r.T = "Idle", 0
			r.Fade = 0
		end
	end
	anim.Sample(r.A, r.Clip, r.T, r.Rig)
	if r.Prev and r.Fade < 1 then
		r.Fade = math.min(1, r.Fade + dt / FADE)
		anim.Sample(r.B, r.Prev, r.PrevT, r.Rig)
		anim.Blend(r.B, r.A, r.Fade, r.Pose)
		anim.Apply(r.Rig, r.Pose)
	else
		anim.Apply(r.Rig, r.A)
	end
end

return RoyalFlushFX
