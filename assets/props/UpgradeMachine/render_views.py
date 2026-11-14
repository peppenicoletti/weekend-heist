"""Review renders of the UPGRADE machine (Agent A, 2026-11-14): front and right side (orthographic, like the sheet),
three-quarter (perspective), plus the same three with the scale figure.
    blender -b UpgradeMachine.blend --python render_views.py -- <out_dir> [frame] [prefix]
"""
import bpy, math, os, sys
from mathutils import Vector

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = ARGV[0] if ARGV else os.path.join(os.path.dirname(bpy.data.filepath), "review")
FRAME = int(ARGV[1]) if len(ARGV) > 1 else 1
PREFIX = ARGV[2] if len(ARGV) > 2 else "view"
os.makedirs(OUT, exist_ok=True)
sc = bpy.context.scene
sc.frame_set(FRAME)
H = 10.5


def camera(name, loc, look, ortho=None, lens=50):
    cd = bpy.data.cameras.new(name)
    if ortho:
        cd.type = "ORTHO"
        cd.ortho_scale = ortho
    else:
        cd.lens = lens
    co = bpy.data.objects.new(name, cd)
    co.location = loc
    d = Vector(look) - Vector(loc)
    co.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
    sc.collection.objects.link(co)
    return co


def show_figure(on):
    for ob in bpy.data.collections["Scale_Reference"].objects:
        ob.hide_render = not on


views = [
    ("front", camera("Cam_Front", (0, -40, H / 2), (0, 0, H / 2), ortho=11.4), 640, 800, False),
    ("side", camera("Cam_Side", (40, 0, H / 2), (0, 0, H / 2), ortho=11.4), 440, 800, False),
    ("threequarter", camera("Cam_34", (15.5, -19.5, 10.0), (0, 0, 4.9), lens=50), 640, 800, False),
    ("scale_front", camera("Cam_ScaleFront", (-2.4, -40, H / 2), (-2.4, 0, H / 2), ortho=15.5), 900, 800, True),
]
for name, cam, w, h, fig in views:
    show_figure(fig)
    sc.camera = cam
    sc.render.resolution_x, sc.render.resolution_y = w, h
    sc.render.resolution_percentage = 100
    sc.render.filepath = os.path.join(OUT, f"{PREFIX}_{name}.png")
    bpy.ops.render.render(write_still=True)
    print("RENDERED", sc.render.filepath)
show_figure(False)
