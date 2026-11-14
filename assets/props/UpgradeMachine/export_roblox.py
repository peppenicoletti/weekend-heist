"""Roblox exports of the UPGRADE machine (Agent A, 2026-11-14).
    blender -b UpgradeMachine.blend --python export_roblox.py -- <export_dir>
Exports the model (collections Cabinet, Moving, Glow) at rest: GLB (vertex colours as COLOR_0, the project's tested
path) and an FBX copy. Writes UpgradeMachine_parts.json: every part (kind, tris, origin, size, Studio settings, rest
glow colour) and the helper points (lever pivot, effect points, prompt spot) in Blender and glTF coordinates
(glTF: x = X, y = Z, z = -Y). Runs the LihFolk gate on the main pieces.
"""
import bpy, json, os, sys
from mathutils import Vector

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = ARGV[0] if ARGV else r"D:\RobloxProjects\weekend-heist\exports\props\UpgradeMachine"
SKILL = r"C:\Users\krist\.claude\plugins\cache\lihfolk\lihfolk\2.5.0\skills\roblox-blender-modeling\scripts"
sys.path.append(SKILL)
import lihfolk_bpy as lf  # noqa: E402

os.makedirs(OUT, exist_ok=True)
sc = bpy.context.scene
sc.frame_set(1)
MODEL = ("Cabinet", "Moving", "Glow")
objs = [ob for ob in bpy.data.objects if ob.type == "MESH" and any(c.name in MODEL for c in ob.users_collection)]


def gltf(v):
    return [round(v.x, 4), round(v.z, 4), round(-v.y, 4)]


parts, total = [], 0
for ob in objs:
    tris = sum(len(p.vertices) - 2 for p in ob.data.polygons)
    total += tris
    pts = [ob.matrix_world @ Vector(c) for c in ob.bound_box]
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    glow = ob.name.startswith("Glow_") or ob.name == "Button_Center"
    kind = "glow" if glow else ("moving" if ob.name in ("Lever", "Button_Left", "Button_Right", "Screen_Bezel") else "static")
    entry = {
        "name": ob.name, "kind": kind, "tris": tris,
        "origin_blender": [round(v, 4) for v in ob.location], "origin_gltf": gltf(ob.location),
        "bbox_centre_gltf": gltf((lo + hi) / 2), "size_gltf": [round(hi.x - lo.x, 4), round(hi.z - lo.z, 4), round(hi.y - lo.y, 4)],
        "studio": ("Material Neon, Color = rest glow colour, CanCollide off" if glow else
                   "Color white (vertex colours), CanCollide off, CanQuery off, CanTouch off"),
    }
    if glow:
        entry["rest_rgb"] = [round(c * 255) for c in ob["rgb"]]
    parts.append(entry)

helpers = {}
for name in ("Pivot_Lever", "Fx_Sign", "Fx_Screen", "Fx_Base", "Prompt_Spot"):
    e = bpy.data.objects.get(name)
    if e:
        helpers[name] = {"blender": [round(v, 4) for v in e.location], "gltf": gltf(e.location)}

gate = {}
for name, cls in (("Body_Main", "hero"), ("Body_Upper", "medium"), ("Lever", "medium"), ("Sign_Frame", "medium")):
    ob = bpy.data.objects[name]
    try:
        ok, fails, rep = lf.gate(ob, cls, surface_checks=True)
        gate[name] = {"passed": ok, "fails": fails, "tris": rep.get("tris")}
    except Exception as e:  # noqa: BLE001
        gate[name] = {"error": str(e)}

bpy.ops.object.select_all(action="DESELECT")
for ob in objs:
    ob.select_set(True)
bpy.context.view_layer.objects.active = objs[0]
glb = os.path.join(OUT, "UpgradeMachine.glb")
bpy.ops.export_scene.gltf(filepath=glb, export_format="GLB", use_selection=True, export_apply=True, export_yup=True,
                          export_normals=True, export_vertex_color="ACTIVE", export_draco_mesh_compression_enable=False,
                          export_animations=False, export_extras=False)
fbx = os.path.join(OUT, "UpgradeMachine.fbx")
bpy.ops.export_scene.fbx(filepath=fbx, use_selection=True, apply_scale_options="FBX_SCALE_UNITS", axis_forward="Z",
                         axis_up="Y", add_leaf_bones=False, bake_anim=False, use_mesh_modifiers=True,
                         colors_type="SRGB", mesh_smooth_type="FACE")
allpts = [ob.matrix_world @ Vector(c) for ob in objs for c in ob.bound_box]
size = [max(p[i] for p in allpts) - min(p[i] for p in allpts) for i in range(3)]
manifest = {
    "model": "UpgradeMachine", "units": "1 Blender unit = 1 stud", "total_tris": total,
    "size_studs_gltf_xyz": [round(size[0], 3), round(size[2], 3), round(size[1], 3)],
    "front": "Blender -Y = glTF +Z", "lever_pull_deg": 110, "lever_axis": "Blender +X (pull: knob forward and down)",
    "parts": sorted(parts, key=lambda p: (p["kind"], p["name"])), "helpers": helpers, "gate": gate,
}
with open(os.path.join(OUT, "UpgradeMachine_parts.json"), "w") as fh:
    json.dump(manifest, fh, indent=1)
print("EXPORT_OK", glb, "parts=%d tris=%d size=%s" % (len(parts), total, [round(v, 2) for v in size]))
print("GATE", json.dumps(gate))
