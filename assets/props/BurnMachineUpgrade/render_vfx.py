"""Idle / burning / finish-flare preview frames of the upgraded BURN machine (Agent A, 2026-11-14). Blender preview only.
    blender -b BurnMachineUpgrade.blend --python render_vfx.py -- <frames_dir> [step] [size]
EEVEE, a seamless studio backdrop behind the preview camera; make_gifs.py turns the frames into GIFs."""
import bpy, bmesh, math, os, sys
from mathutils import Vector

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = ARGV[0] if ARGV else os.path.join(os.path.dirname(bpy.data.filepath), "review", "vfx_frames")
STEP = int(ARGV[1]) if len(ARGV) > 1 else 2
SIZE = int(ARGV[2]) if len(ARGV) > 2 else 540
os.makedirs(OUT, exist_ok=True)

sc = bpy.context.scene
try:
    sc.render.engine = "BLENDER_EEVEE"
except TypeError:
    sc.render.engine = "BLENDER_EEVEE_NEXT"
sc.eevee.taa_render_samples = 24
sc.render.resolution_x = sc.render.resolution_y = SIZE
sc.render.film_transparent = False
sc.render.image_settings.file_format = "PNG"
sc.render.image_settings.color_mode = "RGB"
bg = sc.world.node_tree.nodes.get("Background")
if bg:
    bg.inputs["Color"].default_value = (0.7, 0.64, 0.63, 1)
    bg.inputs["Strength"].default_value = 0.95

AZ, EL = 25.0, 9.0
# seamless backdrop (floor curving up into a wall) turned to face the preview camera
me = bpy.data.meshes.new("Preview_Backdrop")
bm = bmesh.new()
prof = [(-40.0, 0.0), (14.0, 0.0)]
R = 10.0
for k in range(1, 13):
    t = math.radians(90 * k / 12)
    prof.append((14.0 + R * math.sin(t), R - R * math.cos(t)))
prof.append((14.0 + R, 60.0))
rows = []
for x in (-60.0, 60.0):
    rows.append([bm.verts.new((x, y, z)) for (y, z) in prof])
for i in range(len(prof) - 1):
    bm.faces.new((rows[0][i], rows[1][i], rows[1][i + 1], rows[0][i + 1]))
bm.to_mesh(me); bm.free()
backdrop = bpy.data.objects.new("Preview_Backdrop", me)
backdrop.rotation_euler = (0, 0, math.radians(AZ))
backdrop.location = (0, 0, -0.002)
mat = bpy.data.materials.get("Studio_Floor_Mat")
me.materials.append(mat)
for p in me.polygons:
    p.use_smooth = True
sc.collection.objects.link(backdrop)
floor = bpy.data.objects.get("Studio_Floor")
if floor:
    floor.hide_render = True

cam = sc.camera
cam.data.type = "PERSP"
a, e = math.radians(AZ), math.radians(EL)
d = Vector((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e))).normalized()
target = Vector((0.2, 0.0, 5.6))
cam.location = target + d * 30.0
cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()

for name, energy in (("Studio_Key", 1700), ("Studio_Fill", 900), ("Studio_Rim", 1000), ("Studio_Back", 450)):
    ob = bpy.data.objects.get(name)
    if ob:
        ob.data.energy = energy

try:
    bpy.ops.ptcache.bake_all(bake=True)
    print("PARTICLES_BAKED")
except Exception as ex:
    print("PARTICLES_NOT_BAKED", ex)

for f in range(sc.frame_start, sc.frame_end + 1, STEP):
    sc.frame_set(f)
    sc.render.filepath = os.path.join(OUT, "frame_%04d.png" % f)
    bpy.ops.render.render(write_still=True)
print("VFX_OK", OUT, sc.frame_start, sc.frame_end, STEP)
