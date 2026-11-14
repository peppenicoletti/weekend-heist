"""Demo frames of the UPGRADE machine's idle and confirmation (Agent A, 2026-11-14). Blender preview only.
    blender -b UpgradeMachine.blend --python render_demo.py -- <frames_dir> [step] [width]
EEVEE, three-quarter view on the sheet's navy; make_demo_gif.py labels the phases and builds the GIF."""
import bpy, os, sys
from mathutils import Vector

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = ARGV[0] if ARGV else os.path.join(os.path.dirname(bpy.data.filepath), "review", "demo_frames")
STEP = int(ARGV[1]) if len(ARGV) > 1 else 2
W = int(ARGV[2]) if len(ARGV) > 2 else 480
os.makedirs(OUT, exist_ok=True)
sc = bpy.context.scene
try:
    sc.render.engine = "BLENDER_EEVEE"
except TypeError:
    sc.render.engine = "BLENDER_EEVEE_NEXT"
try:
    sc.eevee.taa_render_samples = 16
except AttributeError:
    pass
sc.render.resolution_x, sc.render.resolution_y = W, int(W * 1.25)
sc.render.film_transparent = False
sc.render.image_settings.file_format = "PNG"
sc.render.image_settings.color_mode = "RGB"
bg = sc.world.node_tree.nodes.get("Background")
if bg:
    bg.inputs["Color"].default_value = (0.0045, 0.005, 0.024, 1)
    bg.inputs["Strength"].default_value = 1.0
fl = bpy.data.objects.get("ShadowFloor")
if fl:
    fl.hide_render = True
for ob in bpy.data.collections["Scale_Reference"].objects:
    ob.hide_render = True
cd = bpy.data.cameras.new("Cam_Demo")
cd.lens = 50
cam = bpy.data.objects.new("Cam_Demo", cd)
cam.location = (13.5, -20.5, 9.2)
cam.rotation_euler = (Vector((0.3, 0, 5.0)) - cam.location).to_track_quat("-Z", "Y").to_euler()
sc.collection.objects.link(cam)
sc.camera = cam
for f in range(sc.frame_start, sc.frame_end + 1, STEP):
    sc.frame_set(f)
    sc.render.filepath = os.path.join(OUT, "frame_%04d.png" % f)
    bpy.ops.render.render(write_still=True)
print("DEMO_OK", OUT)
