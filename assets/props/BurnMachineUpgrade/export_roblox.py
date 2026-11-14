"""Roblox exports of the upgraded BURN machine (Agent A, 2026-11-14).
    blender -b BurnMachineUpgrade.blend --python export_roblox.py -- <export_dir>
Exports only the model (collections Cabinet, Moving, Glow), at rest (frame 1), parents cleared, rotation/scale applied,
each object's origin kept at its pivot. GLB (the project's tested path: vertex colours as COLOR_0) and an FBX copy.
Writes BurnMachineUpgrade_parts.json (names, pivots, sizes, tris, suggested Studio settings) and runs the LihFolk gate."""
import bpy, json, math, os, sys
from mathutils import Vector

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = ARGV[0] if ARGV else r"D:\RobloxProjects\weekend-heist\exports\props\BurnMachineUpgrade"
SKILL = r"C:\Users\krist\.claude\plugins\cache\lihfolk\lihfolk\2.5.0\skills\roblox-blender-modeling\scripts"
sys.path.append(SKILL)
import lihfolk_bpy as lf

os.makedirs(OUT, exist_ok=True)
sc = bpy.context.scene
sc.frame_set(1)
model_cols = ("Cabinet", "Moving", "Glow")
src = [ob for ob in bpy.data.objects if ob.type == "MESH" and any(c.name in model_cols for c in ob.users_collection)]

exp_col = bpy.data.collections.new("Export_Tmp")
sc.collection.children.link(exp_col)
dg = bpy.context.evaluated_depsgraph_get()
copies = []
for ob in src:
    me = ob.data.copy()
    cp = bpy.data.objects.new(ob.name, None) if False else bpy.data.objects.new(ob.name + "__x", me)
    mw = ob.matrix_world.copy()
    loc, rot, scl = mw.decompose()
    # bake rotation and scale into the mesh, keep the origin (pivot) as the object location
    me.transform(rot.to_matrix().to_4x4() @ __import__("mathutils").Matrix.Diagonal((*scl, 1)))
    cp.location = loc
    exp_col.objects.link(cp)
    copies.append((ob, cp))
for ob, cp in copies:
    name = ob.name
    ob.name = name + "__src"
    cp.name = name
bpy.context.view_layer.update()

parts, total, gate = [], 0, {}
for ob, cp in copies:
    tris = sum(len(p.vertices) - 2 for p in cp.data.polygons)
    total += tris
    pts = [cp.matrix_world @ Vector(c) for c in cp.bound_box]
    mn = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    mx = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    glow = cp.name.startswith(("Bulb_", "Furnace_", "Emblem_", "SideFlame_", "Marquee_Letters"))
    kind = ("moving" if cp.name.startswith(("Lever", "Reel_", "Button_")) else "glow" if glow else "static")
    pivot = cp.location
    parts.append({
        "name": cp.name, "kind": kind, "tris": tris,
        "pivot_blender": [round(v, 4) for v in pivot],
        "pivot_roblox": [round(pivot.x, 4), round(pivot.z, 4), round(-pivot.y, 4)],
        "size": [round(v, 4) for v in (mx - mn)],
        "studio": ("Material Neon, Color white, CanCollide off" if glow else
                   "Color white, CanCollide off (decoration)" if kind == "moving" else
                   "Color white; collision: Box/Hull on Cabinet_Base + Cabinet_Body only"),
    })
    if cp.name in ("Cabinet_Body", "Cabinet_Base", "Lever", "Reel_1"):
        ok, fails, rep = lf.gate(cp, "hero" if cp.name == "Cabinet_Body" else "medium", surface_checks=True)
        gate[cp.name] = {"passed": ok, "fails": fails, "tris": rep.get("tris"),
                         "cross_shell_overlaps": rep.get("cross_shell_overlaps"), "cap_overlaps": rep.get("cap_overlaps")}

bpy.ops.object.select_all(action="DESELECT")
for _, cp in copies:
    cp.select_set(True)
bpy.context.view_layer.objects.active = copies[0][1]
glb = os.path.join(OUT, "BurnMachineUpgrade.glb")
bpy.ops.export_scene.gltf(filepath=glb, export_format="GLB", use_selection=True, export_apply=True, export_yup=True,
                          export_normals=True, export_vertex_color="ACTIVE", export_draco_mesh_compression_enable=False,
                          export_animations=False, export_extras=False)
fbx = os.path.join(OUT, "BurnMachineUpgrade.fbx")
bpy.ops.export_scene.fbx(filepath=fbx, use_selection=True, apply_scale_options="FBX_SCALE_UNITS", axis_forward="Z",
                         axis_up="Y", add_leaf_bones=False, bake_anim=False, use_mesh_modifiers=True,
                         colors_type="LINEAR", mesh_smooth_type="FACE")
pts = [cp.matrix_world @ Vector(c) for _, cp in copies for c in cp.bound_box]
size = [max(p[i] for p in pts) - min(p[i] for p in pts) for i in range(3)]
manifest = {
    "model": "BurnMachineUpgrade", "units": "1 Blender unit = 1 stud", "total_tris": total,
    "size_studs_blender_xyz": [round(v, 3) for v in size],
    "size_studs_roblox_xyz": [round(size[0], 3), round(size[2], 3), round(size[1], 3)],
    "front": "Blender -Y (Roblox: check after import; the current machine faces -Z)",
    "parts": sorted(parts, key=lambda p: (p["kind"], p["name"])), "gate": gate,
}
with open(os.path.join(OUT, "BurnMachineUpgrade_parts.json"), "w") as fh:
    json.dump(manifest, fh, indent=1)
print("EXPORT_OK", glb, fbx, "parts=%d tris=%d size=%s" % (len(parts), total, [round(v, 2) for v in size]))
print("GATE", json.dumps(gate))
