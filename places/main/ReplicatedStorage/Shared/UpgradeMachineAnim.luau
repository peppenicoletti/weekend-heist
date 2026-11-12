--!strict
-- UpgradeMachineAnim (Agent B): the upgrade machine's baked animations (Data, generated from upgrade_machine_animated.glb
-- by WeekendHeist/tools/glb_bake.ps1). Evaluation lives in GltfNodeAnim.
local GltfNodeAnim = require(script.Parent:WaitForChild("GltfNodeAnim"))

export type Pose = GltfNodeAnim.Pose
export type Rig = GltfNodeAnim.Rig

return GltfNodeAnim.new(script:WaitForChild("Data"))
