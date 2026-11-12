--!strict
-- BurnMachineAnim (Agent B): the burn machine's baked animations (Data, generated from burn-machine-animated.glb).
-- Evaluation lives in GltfNodeAnim; this module only binds it to this asset's data.
local GltfNodeAnim = require(script.Parent:WaitForChild("GltfNodeAnim"))

export type Pose = GltfNodeAnim.Pose
export type Rig = GltfNodeAnim.Rig

return GltfNodeAnim.new(script:WaitForChild("Data"))
