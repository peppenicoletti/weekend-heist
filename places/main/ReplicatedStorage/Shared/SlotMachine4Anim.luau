--!strict
-- SlotMachine4Anim (Agent B): the decorative 4-colour slot machines' baked clip (SlotIdle, 13 s), generated from
-- SlotMachine_4Colorazioni_Animated.glb (skinned, made rigid by WeekendHeist/tools/glb_rigidify.ps1, baked by
-- glb_bake.ps1). Evaluation lives in GltfNodeAnim.
local GltfNodeAnim = require(script.Parent:WaitForChild("GltfNodeAnim"))

export type Pose = GltfNodeAnim.Pose
export type Rig = GltfNodeAnim.Rig

return GltfNodeAnim.new(script:WaitForChild("Data"))
