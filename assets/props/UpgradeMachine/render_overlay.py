"""Front and side renders at the reference sheet's exact pixel scale, for overlay checks (Agent A, 2026-11-14).
    blender -b UpgradeMachine.blend --python render_overlay.py -- <out_dir>
Front: 648 x 848 px = the sheet crop (10, 18, 658, 866). Side: 371 x 848 px = crop (679, 18, 1050, 866).
1 render px = 1 sheet px (S studs). Transparent background, soft even light, glow on."""
import bpy, os, sys
from mathutils import Vector

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = ARGV[0] if ARGV else os.path.join(os.path.dirname(bpy.data.filepath), "review")
os.makedirs(OUT, exist_ok=True)
S = 10.5 / 839.0
D_CENTRE = 181.0
sc = bpy.context.scene
sc.frame_set(1)
for ob in bpy.data.collections["Scale_Reference"].objects:
    ob.hide_render = True
fl = bpy.data.objects.get("ShadowFloor")
if fl:
    fl.hide_render = True
sc.render.film_transparent = True
sc.render.resolution_percentage = 100


def cam(name, loc, rot_target, ortho):
    cd = bpy.data.cameras.new(name)
    cd.type = "ORTHO"
    cd.ortho_scale = ortho
    co = bpy.data.objects.new(name, cd)
    co.location = loc
    co.rotation_euler = (Vector(rot_target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    sc.collection.objects.link(co)
    return co


# front: crop x 0..648 <-> sheet x 10..658; machine centre at sheet x 333.5 -> crop 323.5 (render centre 324)
#        crop y 0..848 <-> sheet y 18..866; floor at sheet y 861 -> z = 861 - y; render centre y 424 -> z 419
zc = (861 - (18 + 424)) * S
xc = (324 - 323.5) * S
front = cam("Ov_Front", (xc, -40, zc), (xc, 0, zc), 848 * S)
# side: crop x 0..371 <-> sheet x 679..1050; d = sheet x - 683; render centre x 185.5 -> d 181.5
yc = (679 + 185.5 - 683 - D_CENTRE) * S
side = cam("Ov_Side", (40, yc, zc), (0, yc, zc), 848 * S)
for name, c, w in (("ov_front", front, 648), ("ov_side", side, 371)):
    sc.camera = c
    sc.render.resolution_x, sc.render.resolution_y = w, 848
    sc.render.filepath = os.path.join(OUT, name + ".png")
    bpy.ops.render.render(write_still=True)
    print("RENDERED", sc.render.filepath)
