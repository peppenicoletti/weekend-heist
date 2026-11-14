"""Idle and confirmation animations of the UPGRADE machine, keyed in the .blend (Agent A, 2026-11-14).
    blender -b UpgradeMachine.blend --python animate_preview.py -- [out.blend]
The same curves as the game (StarterPlayerScripts.UpgradeMachine), so the preview matches Roblox:
    frames 1-90 idle, 91-159 confirmation (2.3 s at 30 fps), 160-220 idle again.
In game the parts are moved by code (the GLB carries no animation); these actions are the reference and the demo.
"""
import bpy, math, os, random, sys
from mathutils import Vector

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = ARGV[0] if ARGV else bpy.data.filepath
FPS = 30
IDLE_PERIOD = 3.6
LENGTH = 2.3
C0 = 91                      # first confirmation frame
END = 220
PULL = math.radians(110)
REST = (18 / 255, 205 / 255, 82 / 255)
BRIGHT = (70 / 255, 255 / 255, 95 / 255)
S = 10.5 / 839.0

sc = bpy.context.scene
sc.render.fps = FPS
sc.frame_start, sc.frame_end = 1, END


def smooth(x):
    x = max(0.0, min(1.0, x))
    return x * x * (3 - 2 * x)


def ease(x):
    x = max(0.0, min(1.0, x))
    return 2 * x * x if x < 0.5 else 1 - (-2 * x + 2) ** 2 / 2


def bump(t, c, h):
    d = abs(t - c) / h
    return 0.0 if d >= 1 else 0.5 + 0.5 * math.cos(d * math.pi)


def lever(t):
    if t < 0.55:
        return PULL * ease(t / 0.55)
    if t < 1.35:
        return PULL
    if t < 2.05:
        return PULL * (1 - ease((t - 1.35) / 0.7))
    return 0.0


def lit(i, t):
    return smooth((t - (0.12 + (i - 1) * 0.085)) / 0.12) * (1 - smooth((t - 1.4) / 0.5))


def pulses(t):
    return max(bump(t, 0.38, 0.17), bump(t, 0.78, 0.17), bump(t, 1.18, 0.17))


def lift(t):
    return smooth((t - 0.5) / 0.35) * (1 - smooth((t - 1.25) / 0.45))


def frame_glow(t):
    return max(pulses(t), 0.7 * smooth((t - 0.45) / 0.2) * (1 - smooth((t - 1.25) / 0.3)))


def mix(a, b, k):
    return tuple(a[i] + (b[i] - a[i]) * k for i in range(3))


def scaled(c, k):
    return tuple(min(1.0, v * k) for v in c)


def glow_material(name, from_vertex):
    """vertex colour (or rgb property) + emission x the object's glow property"""
    mat = bpy.data.materials.new(name)
    try:
        mat.use_nodes = True
    except (AttributeError, TypeError):
        pass
    nt = mat.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    if from_vertex:
        src = nt.nodes.new("ShaderNodeVertexColor"); src.layer_name = "Col"
    else:
        src = nt.nodes.new("ShaderNodeAttribute"); src.attribute_type = "OBJECT"; src.attribute_name = "rgb"
    gm = nt.nodes.new("ShaderNodeGamma"); gm.inputs["Gamma"].default_value = 2.2
    at = nt.nodes.new("ShaderNodeAttribute"); at.attribute_type = "OBJECT"; at.attribute_name = "glow"
    nt.links.new(src.outputs["Color"], gm.inputs["Color"])
    nt.links.new(gm.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(gm.outputs["Color"], bsdf.inputs["Emission Color"])
    nt.links.new(at.outputs["Fac"], bsdf.inputs["Emission Strength"])
    return mat


ob = bpy.data.objects
letters = [ob[f"Glow_Letter{i}_{c}"] for i, c in enumerate("UPGRADE", start=1)]
lev, arrow, strips, gem, button = ob["Lever"], ob["Glow_Arrow"], ob["Glow_BaseStrips"], ob["Glow_Gem"], ob["Button_Center"]
bezel, screen = ob["Screen_Bezel"], ob["Screen_Panel"]
# the frame and the display need an emission for the preview (the game uses Neon / colour instead)
bezel.data.materials[0] = glow_material("UM_BezelGlow", True)
screen.data.materials[0] = glow_material("UM_ScreenGlow", True)
bezel["glow"] = 0.0
screen["glow"] = 0.4
arrow_z0, arrow_s0 = arrow.location.z, arrow.scale.copy()
for o in [lev, arrow, strips, gem, button, bezel, screen] + letters:
    o.animation_data_clear()

# sparks (a few emissive cubes) for the preview; the game spawns its own
spark_col = bpy.data.collections.get("Render_Setup")
spark_mat = glow_material("UM_Spark", False)
random.seed(4)
sparks = []
for i in range(10):
    me = bpy.data.meshes.new(f"Spark{i}")
    s = (0.18 + random.random() * 0.1) / 2
    v = [(-s, -s, -s), (s, -s, -s), (s, s, -s), (-s, s, -s), (-s, -s, s), (s, -s, s), (s, s, s), (-s, s, s)]
    f = [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]
    me.from_pydata(v, [], f)
    me.materials.append(spark_mat)
    so = bpy.data.objects.new(f"Preview_Spark{i}", me)
    so["rgb"] = [60 / 255, 1.0, 130 / 255] if i % 2 else [1.0, 205 / 255, 60 / 255]
    so["glow"] = 4.0
    x = (random.random() * 2 - 1) * 2.6
    start = Vector((x, -(1.0 + random.random() * 0.4), 9.1 + random.random() * 0.4))
    vel = Vector((x * 0.18, -(0.5 + random.random() * 0.4), 2.3 + random.random() * 1.0))
    life = 0.75 + random.random() * 0.25
    spark_col.objects.link(so)
    sparks.append((so, start, vel, life))

for f in range(1, END + 1):
    tt = (f - 1) / FPS
    s1 = 0.5 - 0.5 * math.cos(tt / IDLE_PERIOD * math.pi * 2)
    s2 = 0.5 - 0.5 * math.cos(tt / IDLE_PERIOD * math.pi * 2 - 1.9)
    t = (f - C0) / FPS if C0 <= f < C0 + round(LENGTH * FPS) else None
    p = pulses(t) if t is not None else 0.0
    lev.rotation_euler.x = lever(t) if t is not None else 0.0
    lev.keyframe_insert("rotation_euler", index=0, frame=f)
    k = lift(t) if t is not None else 0.0
    arrow.location.z = arrow_z0 + 0.2 * k
    arrow.scale = arrow_s0 * (1 + 0.08 * k)
    arrow.keyframe_insert("location", index=2, frame=f)
    arrow.keyframe_insert("scale", frame=f)
    strips["rgb"] = list(mix(scaled(REST, 0.72 + 0.38 * s1), BRIGHT, p))
    strips["glow"] = 2.0 + 1.6 * s1 + 2.5 * p
    gem["rgb"] = list(mix(scaled(REST, 0.85 + 0.25 * s2), BRIGHT, p))
    gem["glow"] = 2.5 + 1.0 * s2 + 2.0 * p
    button["rgb"] = list(mix(REST, BRIGHT, p))
    button["glow"] = 2.0 + 2.5 * p
    screen["glow"] = 0.35 + 0.25 * s2 + 0.9 * p
    bezel["glow"] = 2.2 * frame_glow(t) if t is not None and 0.36 < t < 1.6 else 0.0
    for i, L in enumerate(letters, start=1):
        w = lit(i, t) if t is not None else 0.0
        L["rgb"] = list(mix(scaled(REST, 0.92 + 0.12 * s2), BRIGHT, w))
        L["glow"] = 2.2 + 0.4 * s2 + 2.8 * w
    for o in (strips, gem, button, screen, bezel, *letters):
        if "rgb" in o.keys():
            o.keyframe_insert('["rgb"]', frame=f)
        o.keyframe_insert('["glow"]', frame=f)
    for so, start, vel, life in sparks:
        age = (tt - (C0 - 1) / FPS) - 0.9
        if 0 <= age < life:
            kk = age / life
            so.location = start + vel * age - Vector((0, 0, 1.2 * age * age))
            sz = 1.0 - smooth((kk - 0.35) / 0.65)
            so.scale = (sz, sz, sz)
        else:
            so.location = start
            so.scale = (0, 0, 0)
        so.keyframe_insert("location", frame=f)
        so.keyframe_insert("scale", frame=f)

for o in bpy.data.objects:
    ad = o.animation_data
    if ad and ad.action:
        ad.action.name = f"UM_{o.name}_IdleConfirm"
bpy.ops.wm.save_as_mainfile(filepath=OUT)
print("ANIM_OK", OUT, "frames", END)
