"""Six reference views of the upgraded BURN machine (Agent A, 2026-11-14).
    blender -b BurnMachineUpgrade.blend --python render_views.py -- <out_dir> [frame] [size] [samples]
Cycles, transparent film with a shadow-catcher floor (compose_sheet.py puts them on the studio colour). The machine is
fitted the same way in every view; the top view is orthographic like the reference's."""
import bpy, math, os, sys
from mathutils import Vector

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = ARGV[0] if ARGV else os.path.join(os.path.dirname(bpy.data.filepath), "review", "views")
FRAME = int(ARGV[1]) if len(ARGV) > 1 else 30
SIZE = int(ARGV[2]) if len(ARGV) > 2 else 512
SAMPLES = int(ARGV[3]) if len(ARGV) > 3 else 64
os.makedirs(OUT, exist_ok=True)

sc = bpy.context.scene
sc.frame_set(FRAME)
sc.render.engine = "CYCLES"
sc.cycles.samples = SAMPLES
sc.cycles.use_denoising = True
sc.render.film_transparent = True
sc.render.resolution_x = sc.render.resolution_y = SIZE
sc.render.image_settings.file_format = "PNG"
sc.render.image_settings.color_mode = "RGBA"
try:
    prefs = bpy.context.preferences.addons["cycles"].preferences
    for kind in ("OPTIX", "CUDA", "HIP", "ONEAPI"):
        try:
            prefs.compute_device_type = kind
            prefs.get_devices()
            if any(d.type == kind for d in prefs.devices):
                for d in prefs.devices:
                    d.use = d.type == kind
                sc.cycles.device = "GPU"
                print("CYCLES_DEVICE", kind)
                break
        except TypeError:
            continue
except Exception as e:
    print("CYCLES_DEVICE cpu", e)

floor = bpy.data.objects.get("Studio_Floor")
if floor:
    floor.is_shadow_catcher = True
world = sc.world
bg = world.node_tree.nodes.get("Background")
if bg:
    bg.inputs["Color"].default_value = (0.78, 0.75, 0.74, 1)
    bg.inputs["Strength"].default_value = 0.9
for name, energy in (("Studio_Key", 1600), ("Studio_Fill", 950), ("Studio_Rim", 900), ("Studio_Back", 500)):
    ob = bpy.data.objects.get(name)
    if ob:
        ob.data.energy = energy

cam = sc.camera
model_cols = {"Cabinet", "Moving", "Glow"}
pts = []
for ob in bpy.data.objects:
    if ob.type == "MESH" and any(c.name in model_cols for c in ob.users_collection):
        pts += [ob.matrix_world @ Vector(c) for c in ob.bound_box]
mn = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
mx = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
centre = (mn + mx) / 2
corners = [Vector((x, y, z)) for x in (mn.x, mx.x) for y in (mn.y, mx.y) for z in (mn.z, mx.z)]
print("BBOX", tuple(round(v, 3) for v in mn), tuple(round(v, 3) for v in mx), "size", tuple(round(v, 3) for v in (mx - mn)))

VIEWS = {  # name: (azimuth deg from the front towards +X, elevation deg)
    "front": (0, 8), "three_quarter": (40, 18), "right": (90, 6), "back": (180, 8), "left": (-90, 6), "top": (0, 90),
}
FILL = 0.85
TOP_FILL = 0.60
tan_half = math.tan(math.atan(cam.data.sensor_width / 2 / cam.data.lens))
for name, (az, el) in VIEWS.items():
    if name == "top":
        cam.data.type = "ORTHO"
        cam.data.ortho_scale = max(mx.x - mn.x, mx.y - mn.y) / TOP_FILL
        cam.location = (centre.x, centre.y, mx.z + 30)
        cam.rotation_euler = (0, 0, 0)
    else:
        cam.data.type = "PERSP"
        a, e = math.radians(az), math.radians(el)
        d = Vector((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e))).normalized()
        lo, hi = 5.0, 200.0
        for _ in range(40):                       # fit: the projected box fills FILL of the frame
            mid = (lo + hi) / 2
            loc = centre + d * mid
            inv = (centre - loc).to_track_quat("-Z", "Y").to_matrix().inverted()
            worst = 0.0
            for c in corners:
                v = inv @ (c - loc)
                worst = max(worst, abs(v.x / -v.z), abs(v.y / -v.z))
            if worst > tan_half * FILL:
                lo = mid
            else:
                hi = mid
        cam.location = centre + d * hi
        cam.rotation_euler = (centre - cam.location).to_track_quat("-Z", "Y").to_euler()
    sc.render.filepath = os.path.join(OUT, name + ".png")
    bpy.ops.render.render(write_still=True)
    print("VIEW", name)
print("VIEWS_OK", OUT)
