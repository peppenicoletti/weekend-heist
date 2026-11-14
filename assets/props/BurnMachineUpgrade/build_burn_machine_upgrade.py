"""Upgraded BURN slot machine for Weekend Heist (Agent A, 2026-11-14).

Builds the whole machine from the user's six-view reference sheet, in Blender 5.2, 1 unit = 1 stud:
    blender -b --factory-startup --python build_burn_machine_upgrade.py -- [out.blend]

Layout is written in reference-sheet pixels (front view: x from the centre, z up from the floor; side views: y from the
centre, front = -Y) and scaled by S, so the whole model resizes uniformly from TOTAL_HEIGHT.
Colours are vertex colours (one byte "Col" attribute per mesh, written the way this project's Roblox imports need,
see the note in vertex_colour()). Glowing parts read an object property "glow" for their emission, which the VFX
preview animates. Preview-only things (lights, particles, the bounce empty, cameras) live in their own collections.
"""
import bpy, bmesh, math, os, sys, random
from mathutils import Vector, Matrix

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
HERE = os.path.dirname(os.path.abspath(__file__)) if "__file__" in globals() else os.getcwd()
OUT_BLEND = ARGV[0] if ARGV else os.path.join(HERE, "BurnMachineUpgrade.blend")

# ------------------------------------------------------------------------------------------------ size
TOTAL_HEIGHT = 10.5          # studs, floor to the top of the flame emblem (original machine: 7.96)
REF_HEIGHT_PX = 429.0        # the same height on the reference sheet's front view
S = TOTAL_HEIGHT / REF_HEIGHT_PX

# ------------------------------------------------------------------------------------------------ VFX timing
FPS = 24
IDLE_FRAMES = 48             # idle loop shown first
BURN_FRAMES = 96             # active burning; set this to the gameplay burn length (frames) to preview it
FLARE_FRAMES = 18            # finish flare
RETURN_FRAMES = 30           # back to idle

def hx(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4))

PAL = {
    "dark": hx("3A2727"), "ledge": hx("5E4A47"), "red": hx("E21B1B"), "darkred": hx("8E1616"),
    "gold": hx("FFC20D"), "golddk": hx("D99500"), "white": hx("F4F0E6"), "slot": hx("1C1212"),
    "orange": hx("FF7410"), "yellow": hx("FFD43A"), "pale": hx("FFF6C2"), "bulb": hx("FFE04A"),
    "grill": hx("6B5A57"), "fireback": hx("C2380C"), "outline": hx("B3120F"), "black": hx("140C0C"),
}

# ------------------------------------------------------------------------------------------------ mesh building
FACE_IDX = {"bottom": (0, 3, 2, 1), "top": (4, 5, 6, 7), "front": (0, 1, 5, 4), "back": (2, 3, 7, 6),
            "left": (3, 0, 4, 7), "right": (1, 2, 6, 5)}


class MB:
    """Collects boxes (in reference px) and turns them into one vertex-coloured mesh object."""

    def __init__(self, name):
        self.name, self.verts, self.faces, self.cols = name, [], [], []

    def box(self, x0, x1, y0, y1, z0, z1, col, skip=()):
        x0, x1 = sorted((x0, x1)); y0, y1 = sorted((y0, y1)); z0, z1 = sorted((z0, z1))
        if x1 - x0 < 1e-6 or y1 - y0 < 1e-6 or z1 - z0 < 1e-6:
            return
        pts = [(x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0), (x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)]
        b = len(self.verts)
        self.verts += [Vector(p) * S for p in pts]
        for k, idx in FACE_IDX.items():
            if k in skip:
                continue
            self.faces.append(tuple(b + i for i in idx))
            self.cols.append(PAL[col[k]] if isinstance(col, dict) else PAL[col])

    def boxm(self, x0, x1, y0, y1, z0, z1, col):
        """a box and its mirror across x = 0"""
        self.box(x0, x1, y0, y1, z0, z1, col)
        self.box(-x1, -x0, y0, y1, z0, z1, col)

    def raw(self, verts, faces, cols):
        b = len(self.verts)
        self.verts += [Vector(v) for v in verts]
        for f, c in zip(faces, cols):
            self.faces.append(tuple(b + i for i in f)); self.cols.append(PAL[c] if isinstance(c, str) else c)

    def build(self, collection, material, origin=(0, 0, 0)):
        """origin in px; the mesh is stored relative to it and the object placed there"""
        o = Vector(origin) * S
        me = bpy.data.meshes.new(self.name)
        me.from_pydata([v - o for v in self.verts], [], self.faces)
        me.update()
        vertex_colour(me, self.cols)
        ob = bpy.data.objects.new(self.name, me)
        ob.location = o
        collection.objects.link(ob)
        me.materials.append(material)
        for p in me.polygons:
            p.use_smooth = False
        return ob


def vertex_colour(me, face_cols):
    """One BYTE_COLOR corner attribute "Col". Project convention (measured on the GoldBar import, 2026-11-11):
    Roblox reads glTF COLOR_0 as sRGB, so the sRGB value is written through .color (as if it were linear). The
    preview materials undo that with a 2.2 gamma so Blender renders the same colours."""
    att = me.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
    for p, c in zip(me.polygons, face_cols):
        for li in p.loop_indices:
            att.data[li].color = (c[0], c[1], c[2], 1.0)
    me.color_attributes.active_color = att
    me.color_attributes.render_color_index = me.color_attributes.active_color_index


def greedy(rows):
    """rows (top first) of characters ('.' = empty) -> rectangles (r0, r1, c0, c1, ch), merged along rows then columns"""
    runs = []
    for r, line in enumerate(rows):
        c = 0
        while c < len(line):
            ch = line[c]
            if ch == ".":
                c += 1; continue
            c1 = c
            while c1 + 1 < len(line) and line[c1 + 1] == ch:
                c1 += 1
            runs.append([r, r, c, c1, ch]); c = c1 + 1
    merged = []
    for run in runs:
        for m in merged:
            if m[1] == run[0] - 1 and m[2] == run[2] and m[3] == run[3] and m[4] == run[4]:
                m[1] = run[0]; break
        else:
            merged.append(run)
    return merged


def pixels(mb, rows, cmap, plane, cu, cv, p, t0, t1):
    """pixel art on a face. plane: front (-Y), back (+Y), right (+X), left (-X); (cu, cv) centre, p pixel size,
    [t0, t1] its extent along the face normal axis. All in px."""
    n, m = len(rows[0]), len(rows)
    u0, vtop = cu - n * p / 2.0, cv + m * p / 2.0
    for r0, r1, c0, c1, ch in greedy(rows):
        ua, ub = u0 + c0 * p, u0 + (c1 + 1) * p
        va, vb = vtop - (r1 + 1) * p, vtop - r0 * p
        col = cmap[ch]
        if plane == "front":
            mb.box(ua, ub, t0, t1, va, vb, col)
        elif plane == "back":
            mb.box(-ub, -ua, t0, t1, va, vb, col)
        elif plane == "right":
            mb.box(t0, t1, ua, ub, va, vb, col)
        elif plane == "left":
            mb.box(t0, t1, -ub, -ua, va, vb, col)


# ------------------------------------------------------------------------------------------------ pixel art
GLYPHS = {
    "B": ["####.", "#...#", "####.", "#...#", "####."],
    "U": ["#...#", "#...#", "#...#", "#...#", ".###."],
    "R": ["####.", "#...#", "####.", "#..#.", "#...#"],
    "N": ["#...#", "##..#", "#.#.#", "#..##", "#...#"],
}
# flame for the reels (9 x 9): o outline, r red, a orange, y yellow, w pale core
REEL_FLAME = [
    "....r....",
    "...rr....",
    "...rar...",
    "..rraar..",
    "..rayar..",
    ".rayyyar.",
    ".raywyar.",
    ".rayyyar.",
    "..rrrrr..",
]
# big flame for the emblem and the side panels (11 x 13)
BIG_FLAME = [
    ".....a.....",
    ".....aa....",
    "....aya....",
    "....ayya...",
    "...aayya...",
    "...ayyyaa..",
    "..aayywya..",
    "..ayywwya..",
    ".aayywwyaa.",
    ".ayywwwwya.",
    ".ayywwwwya.",
    "..ayywwya..",
    "...aaaaa...",
]
FLAME_COLS = {"r": "red", "a": "orange", "y": "yellow", "w": "pale", "o": "outline"}


# ------------------------------------------------------------------------------------------------ scene
def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.unit_settings.system = "NONE"
    sc.render.fps = FPS
    return sc


def coll(name, parent=None):
    c = bpy.data.collections.new(name)
    (parent or bpy.context.scene.collection).children.link(c)
    return c


def use_nodes(idb):
    try:
        idb.use_nodes = True
    except (AttributeError, TypeError):
        pass  # Blender 5: always node based


def material_opaque():
    mat = bpy.data.materials.new("BM_VertexColour")
    use_nodes(mat)
    nt = mat.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    vc = nt.nodes.new("ShaderNodeVertexColor"); vc.layer_name = "Col"
    gm = nt.nodes.new("ShaderNodeGamma"); gm.inputs["Gamma"].default_value = 2.2
    nt.links.new(vc.outputs["Color"], gm.inputs["Color"])
    nt.links.new(gm.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.55
    mat.use_backface_culling = True
    return mat


def material_glow():
    """same colours, plus emission = colour x the object's "glow" property (animated by the VFX preview)"""
    mat = bpy.data.materials.new("BM_Glow")
    use_nodes(mat)
    nt = mat.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    vc = nt.nodes.new("ShaderNodeVertexColor"); vc.layer_name = "Col"
    gm = nt.nodes.new("ShaderNodeGamma"); gm.inputs["Gamma"].default_value = 2.2
    at = nt.nodes.new("ShaderNodeAttribute"); at.attribute_type = "OBJECT"; at.attribute_name = "glow"
    nt.links.new(vc.outputs["Color"], gm.inputs["Color"])
    nt.links.new(gm.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(gm.outputs["Color"], bsdf.inputs["Emission Color"])
    nt.links.new(at.outputs["Fac"], bsdf.inputs["Emission Strength"])
    bsdf.inputs["Roughness"].default_value = 0.4
    mat.use_backface_culling = True
    return mat


def material_fx(name, rgb, strength):
    mat = bpy.data.materials.new(name)
    use_nodes(mat)
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    lin = tuple(c ** 2.2 for c in rgb)
    bsdf.inputs["Base Color"].default_value = (*lin, 1)
    bsdf.inputs["Emission Color"].default_value = (*lin, 1)
    bsdf.inputs["Emission Strength"].default_value = strength
    return mat


# ------------------------------------------------------------------------------------------------ the machine
def build():
    sc = reset()
    root = coll("BurnMachineUpgrade")
    c_static = coll("Cabinet", root)
    c_move = coll("Moving", root)
    c_glow = coll("Glow", root)
    c_vfx = coll("VFX_Preview_Only", root)
    c_render = coll("Render_Setup", root)
    m_op, m_glow = material_opaque(), material_glow()
    glow_objects = {}

    # ---- base (stays on the floor) --------------------------------------------------------------------------
    base = MB("Cabinet_Base")
    base.box(-140, 140, -104, 104, 0, 26, "red")                                    # red band
    base.box(-136, 136, -102, 102, 26, 48, "dark")                                  # dark plate
    for sx in (-1, 1):
        for sy in (-1, 1):
            base.box(sx * 110, sx * 148, sy * 74, sy * 113, 0, 36, "gold")         # chunky corner caps
            base.box(sx * 102, sx * 134, sy * 68, sy * 100, 48, 57, "gold")        # small top corner blocks
    base_ob = base.build(c_static, m_op)

    # ---- body (everything above the base; it bounces while burning) ----------------------------------------
    body = MB("Cabinet_Body")
    # plinth: red band under the lower cabinet, dark on top where the furnace floor shows
    body.box(-120, 120, -92, 92, 48, 62, {"bottom": "dark", "top": "slot", "front": "red", "back": "red", "left": "red", "right": "red"})

    # lower cabinet with the furnace cavity (x +-53, z 62-110, 32 px deep)
    D = "dark"
    body.box(-121, -53, -87, 87, 62, 130, {"right": "slot", "left": D, "front": D, "back": D, "top": D, "bottom": D})
    body.box(53, 121, -87, 87, 62, 130, {"left": "slot", "right": D, "front": D, "back": D, "top": D, "bottom": D})
    body.box(-53, 53, -87, 87, 110, 130, {"bottom": "slot", "top": D, "front": D, "back": D, "left": D, "right": D})
    body.box(-53, 53, -55, 87, 62, 110, {"front": "slot", "back": D, "top": D, "bottom": D, "left": D, "right": D})
    # furnace gold frame, notched top corners
    body.box(-63, 63, -95, -86, 47, 62, "gold")
    body.boxm(53, 63, -95, -86, 62, 110, "gold")
    body.box(-53, 53, -95, -86, 110, 120, "gold")
    # red front panels with three recessed vent slots each
    for sx in (-1, 1):
        xa, xb = sx * 68, sx * 114
        x0, x1 = sorted((xa, xb))
        sl0, sl1 = sorted((sx * 78, sx * 102))
        zs = [(74, 80), (85, 91), (96, 102)]
        zcuts = [58] + [z for pair in zs for z in pair] + [120]
        for i in range(0, len(zcuts) - 1):
            za, zb = zcuts[i], zcuts[i + 1]
            if i % 2 == 0:
                body.box(x0, x1, -91, -86, za, zb, "red")
            else:
                body.box(x0, sl0, -91, -86, za, zb, "red")
                body.box(sl1, x1, -91, -86, za, zb, "red")
                body.box(sl0, sl1, -88, -86, za, zb, "slot")          # recessed slot back
    # side vents on the lower cabinet (gold plate, 3 slots)
    for sx in (-1, 1):
        t0, t1 = sorted((sx * 121, sx * 124))
        tb0, tb1 = sorted((sx * 121, sx * 122))
        zc = [74, 80, 85, 91, 96, 102, 107, 113]
        for i in range(len(zc) - 1):
            za, zb = zc[i], zc[i + 1]
            if i % 2 == 0:
                body.box(t0, t1, -28, 28, za, zb, "gold")
            else:
                body.box(t0, t1, -28, -22, za, zb, "gold")
                body.box(t0, t1, 22, 28, za, zb, "gold")
                body.box(tb0, tb1, -22, 22, za, zb, "slot")
    # back vents on the lower cabinet: two gold plates with 3 slots
    for xa, xb in ((-70, -10), (10, 70)):
        zc = [77, 83, 89, 95, 101, 107, 113]
        for i in range(len(zc) - 1):
            za, zb = zc[i], zc[i + 1]
            if i % 2 == 0:
                body.box(xa, xb, 87, 90, za, zb, "gold")
            else:
                body.box(xa, xa + 6, 87, 90, za, zb, "gold")
                body.box(xb - 6, xb, 87, 90, za, zb, "gold")
                body.box(xa + 6, xb - 6, 87, 88, za, zb, "slot")

    # ledge band + gold corner blocks + the projecting control ledge
    body.box(-133, 133, -93, 93, 130, 152, "ledge")
    for sx in (-1, 1):
        for sy in (-1, 1):
            body.box(sx * 98, sx * 137, sy * 60, sy * 97, 128, 154, "gold")
    body.box(-94, 94, -121, -93, 132, 154, "ledge")                   # projecting control ledge (bulbs in front, buttons on top)

    # upper cabinet with the reel window (x +-72, z 183-237)
    body.box(-113, -72, -82, 82, 152, 264, D)
    body.box(72, 113, -82, 82, 152, 264, D)
    body.box(-72, 72, -82, 82, 152, 183, D)
    body.box(-72, 72, -82, 82, 237, 264, D)
    body.box(-72, 72, 6, 82, 183, 237, {"front": "slot", "back": D, "top": D, "bottom": D, "left": D, "right": D})
    # red front face around the window
    body.box(-95, -72, -86, -82, 156, 262, "red")
    body.box(72, 95, -86, -82, 156, 262, "red")
    body.box(-72, 72, -86, -82, 156, 183, "red")
    body.box(-72, 72, -86, -82, 237, 262, "red")
    # gold reel frame
    body.box(-85, 85, -91, -85, 169, 183, "gold")
    body.box(-85, 85, -91, -85, 237, 249, "gold")
    body.boxm(72, 85, -91, -85, 183, 237, "gold")
    # dark dividers between the reels
    body.boxm(22, 26, -80, 6, 183, 237, "slot")
    # side flame panels: gold frame with notched corners, red field (the flame itself is a glow object)
    for sx in (-1, 1):
        t0, t1 = sorted((sx * 113, sx * 117))
        r0, r1 = sorted((sx * 113, sx * 115))
        ya, yb, za, zb, f = -24, 62, 158, 256, 8
        body.box(t0, t1, ya + f, yb - f, za, za + f, "gold")          # bottom
        body.box(t0, t1, ya + f, yb - f, zb - f, zb, "gold")          # top
        body.box(t0, t1, ya, ya + f, za + f, zb - f, "gold")          # sides
        body.box(t0, t1, yb - f, yb, za + f, zb - f, "gold")
        body.box(r0, r1, ya + f, yb - f, za + f, zb - f, "red")       # field
    # back service panel with four gold screws, and a vent above it
    body.box(-70, 70, 82, 86, 158, 240, "red")
    for sx in (-1, 1):
        for zz in (166, 226):
            body.box(sx * 52, sx * 62, 86, 88, zz, zz + 10, "gold")
    zc = [244, 250, 255, 261]
    for i in range(len(zc) - 1):
        za, zb = zc[i], zc[i + 1]
        if i % 2 == 0:
            body.box(-36, 36, 82, 85, za, zb, "gold")
        else:
            body.box(-36, -30, 82, 85, za, zb, "gold"); body.box(30, 36, 82, 85, za, zb, "gold")
            body.box(-30, 30, 82, 83, za, zb, "slot")

    # lever mount (gold block on the machine's right, +X)
    body.box(113, 131, -64, -30, 159, 197, "gold")

    # bulb beam + gold corner blocks
    body.box(-124, 124, -88, 88, 264, 286, D)
    for sx in (-1, 1):
        body.box(sx * 90, sx * 126, 58, 90, 262, 288, "gold")       # gold blocks on the back corners only (front stays dark)

    # marquee section (set back): dark body, gold frame, red panel, letter shadows, side grills, back panel
    body.box(-116, 116, -62, 86, 286, 341, D)
    body.box(-85, 85, -72, -62, 287, 294, "gold")
    body.box(-85, 85, -72, -62, 336, 351, "gold")
    body.boxm(80, 85, -72, -62, 294, 336, "gold")
    body.box(-80, 80, -69, -62, 294, 336, "red")
    word = "BURN"
    unit = 6.0
    gx0 = -(len(word) * 5 + (len(word) - 1)) * unit / 2.0
    for i, ch in enumerate(word):
        g = GLYPHS[ch]
        cu = gx0 + (i * 6 + 2.5) * unit
        pixels(body, g, {"#": "darkred"}, "front", cu + 3.0, 315 - 3.0, unit, -71, -69)   # drop shadow
    for sx in (-1, 1):
        t0, t1 = sorted((sx * 116, sx * 118))
        tb0, tb1 = sorted((sx * 116, sx * 117))
        body.box(t0, t1, -8, 60, 296, 300, "grill")
        body.box(t0, t1, -8, 60, 322, 326, "grill")
        for ya, yb in ((-8, -3), (23, 30), (55, 60)):
            body.box(t0, t1, ya, yb, 300, 322, "grill")
        for ya, yb in ((-3, 23), (30, 55)):
            for za, zb, slot in ((300, 305, True), (305, 309, False), (309, 314, True), (314, 318, False), (318, 322, True)):
                if slot:
                    body.box(tb0, tb1, ya, yb, za, zb, "slot")
                else:
                    body.box(t0, t1, ya, yb, za, zb, "grill")
    body.box(-113, 113, 86, 89, 294, 338, "darkred")

    # crown: stepped gold layers with a red stripe, then the red emblem block (notched)
    body.box(-87, 87, -60, 84, 341, 353, "gold")
    body.box(-64, 64, -46, 66, 353, 366, "gold")
    body.box(-47, 47, -48, -46, 355, 364, "red")
    body.box(-46, 46, -34, 50, 366, 377, "gold")
    body.box(-30, 30, -24, 24, 377, 425, "red")
    body.box(-26, 26, -24, 24, 425, 429, "red")
    # darker red border around the emblem's front face
    body.box(-30, 30, -25.5, -24, 377, 380, "darkred")
    body.box(-30, 30, -25.5, -24, 422, 425, "darkred")
    body.boxm(27, 30, -25.5, -24, 380, 422, "darkred")
    body_ob = body.build(c_static, m_op, origin=(0, 0, 48))

    # ---- glow parts ------------------------------------------------------------------------------------------
    def glow_ob(mb, origin, base_glow, group):
        ob = mb.build(c_glow, m_glow, origin)
        ob["glow"] = base_glow
        glow_objects.setdefault(group, []).append(ob)
        return ob

    letters = MB("Marquee_Letters")
    for i, ch in enumerate(word):
        cu = gx0 + (i * 6 + 2.5) * unit
        pixels(letters, GLYPHS[ch], {"#": "yellow"}, "front", cu, 315, unit, -73, -69)
    glow_ob(letters, (0, -71, 315), 0.6, "marquee")

    emblem = MB("Emblem_Flame")
    pixels(emblem, BIG_FLAME, FLAME_COLS, "front", 0, 402, 4.0, -27.5, -24)
    glow_ob(emblem, (0, -25.5, 402), 1.0, "flames")

    for side, sx in (("R", 1), ("L", -1)):
        sf = MB(f"SideFlame_{side}")
        t0, t1 = sorted((sx * 115, sx * 118))
        pixels(sf, BIG_FLAME, FLAME_COLS, "right" if sx > 0 else "left", 19 if sx > 0 else -19, 207, 5.4, t0, t1)
        glow_ob(sf, (sx * 116, 19, 207), 0.8, "flames")

    furnace = MB("Furnace_Glow")
    furnace.box(-51, 51, -57, -55.5, 63, 109, "fireback")
    glow_ob(furnace, (0, -56, 86), 0.45, "furnace")

    bar_x = [-42, -28, -14, 0, 14, 28, 42]
    bar_h = [28, 36, 42, 46, 42, 36, 28]
    for i, (bx, bh) in enumerate(zip(bar_x, bar_h)):
        bar = MB(f"Furnace_Bar_{i + 1}")
        z1, z2, top = 62 + bh * 0.45, 62 + bh * 0.82, 62 + bh
        bar.box(bx - 3.5, bx + 3.5, -80, -73, 62, z1, "orange")      # orange root, yellow body, pale tip
        bar.box(bx - 3.5, bx + 3.5, -80, -73, z1, z2, "yellow")
        bar.box(bx - 3.5, bx + 3.5, -80, -73, z2, top, "pale")
        glow_ob(bar, (bx, -76.5, 62), 0.9, "bars")

    bulbs = []
    def bulb(name, x0, x1, y0, y1, z0, z1):
        b = MB(name)
        b.box(x0, x1, y0, y1, z0, z1, "bulb")
        ob = glow_ob(b, ((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2), 2.2, "bulbs")
        bulbs.append(ob)
        return ob
    for i, bx in enumerate((-68, -34, 0, 34, 68)):
        bulb(f"Bulb_Beam_{i + 1}", bx - 6.5, bx + 6.5, -92, -88, 269, 282)
    bulb("Bulb_Beam_L", -108, -99, -91, -88, 271, 280)
    bulb("Bulb_Beam_R", 99, 108, -91, -88, 271, 280)
    for side, sx in (("L", -1), ("R", 1)):
        bulb(f"Bulb_Pillar_{side}1", sx * 95, sx * 107, -66, -62, 290, 302)
        bulb(f"Bulb_Pillar_{side}2", sx * 97, sx * 105, -65, -62, 316, 324)
    for i, bx in enumerate((-46, 0, 46)):
        bulb(f"Bulb_Ledge_{i + 1}", bx - 4, bx + 4, -124, -121, 139, 147)

    # ---- moving parts ------------------------------------------------------------------------------------------
    for name, x0, x1, col in (("Button_L", -58, -30, "gold"), ("Button_C", -14, 14, "red"), ("Button_R", 30, 58, "gold")):
        bt = MB(name)
        bt.box(x0, x1, -116, -98, 154, 161, col)
        bt.build(c_move, m_op, origin=((x0 + x1) / 2, -107, 154))

    reels = []
    R = 40.0
    a = R * math.cos(math.radians(22.5))
    yc, zc = -76 + a, 210.0
    for i, (x0, x1) in enumerate(((-70, -26), (-22, 22), (26, 70))):
        rb = MB(f"Reel_{i + 1}")
        verts, faces, cols = [], [], []
        angs = [math.radians(157.5 + 45 * j) for j in range(8)]
        ring = [(R * math.cos(t), R * math.sin(t)) for t in angs]
        for xx in (x0, x1):
            for (yy, zz) in ring:
                verts.append(Vector((xx, yc + yy, zc + zz)) * S)
        for j in range(8):
            k = (j + 1) % 8
            faces.append((j, k, 8 + k, 8 + j)); cols.append("white")
        for j in range(1, 7):                                     # end caps as fans (no n-gons)
            faces.append((0, j + 1, j)); cols.append("white")
            faces.append((8, 8 + j, 8 + j + 1)); cols.append("white")
        rb.raw(verts, faces, cols)
        # flames on every other face; built on the front face, then turned about the reel axis
        sym = MB("tmp")
        pixels(sym, REEL_FLAME, FLAME_COLS, "front", (x0 + x1) / 2, zc, 3.2, -a - 3, -a + 0.5)
        for face in range(0, 8, 2):
            ang = math.radians(45 * face)
            rot = Matrix.Rotation(ang, 4, "X")
            pivot = Vector((0, yc, zc)) * S
            vv = [rot @ (Vector((v.x, v.y - yc * S + 0 * S, v.z - zc * S))) + Vector((0, yc * S, zc * S))
                  for v in [Vector((v.x, v.y + yc * S, v.z)) for v in sym.verts]]
            rb.raw(vv, sym.faces, sym.cols)
        ob = rb.build(c_move, m_op, origin=((x0 + x1) / 2, yc, zc))
        reels.append(ob)

    lever = MB("Lever")
    hinge = Vector((123.0, -47.0, 184.0))
    grip = Vector((139.0, -36.0, 268.0))
    d = (grip - hinge)
    L = d.length
    q = d.normalized().to_track_quat("Z", "Y")
    arm = MB("tmp")
    arm.box(-5, 5, -5, 5, 0, L - 12, "gold")
    cube = MB("tmp2")
    cube.box(-16, 16, -16, 16, -16, 16, "red")
    m_arm = Matrix.Translation(hinge * S) @ q.to_matrix().to_4x4()
    m_cube = Matrix.Translation(grip * S) @ (Matrix.Rotation(math.radians(18), 4, "Y") @ Matrix.Rotation(math.radians(-12), 4, "X"))
    lever.raw([m_arm @ v for v in arm.verts], arm.faces, arm.cols)
    lever.raw([m_cube @ v for v in cube.verts], cube.faces, cube.cols)
    lever_ob = lever.build(c_move, m_op, origin=tuple(hinge))

    # ---- hierarchy for the preview: everything above the base hangs from Body_Bounce --------------------------
    bounce = bpy.data.objects.new("Body_Bounce", None)
    bounce.empty_display_type = "ARROWS"; bounce.empty_display_size = 1.0
    bounce.location = (0, 0, 48 * S)
    c_vfx.objects.link(bounce)
    bpy.context.view_layer.update()
    for ob in list(c_static.objects) + list(c_move.objects) + list(c_glow.objects):
        if ob is base_ob:
            continue
        mw = ob.matrix_world.copy()
        ob.parent = bounce
        ob.matrix_parent_inverse = bounce.matrix_world.inverted()
        ob.matrix_world = mw

    meta = {"S": S, "height": TOTAL_HEIGHT, "hinge": tuple(hinge * S), "reel_axis_y": yc * S, "reel_axis_z": zc * S}
    sc["burn_machine_meta"] = str(meta)
    return sc, dict(root=root, c_static=c_static, c_move=c_move, c_glow=c_glow, c_vfx=c_vfx, c_render=c_render,
                    glow=glow_objects, bulbs=bulbs, reels=reels, lever=lever_ob, bounce=bounce, base=base_ob, body=body_ob)


# ------------------------------------------------------------------------------------------------ VFX preview
def key(ob, path, value, frame, interp=None):
    if path.startswith("["):
        ob[path[2:-2]] = value
    else:
        setattr(ob, path, value)
    ob.keyframe_insert(data_path=path, frame=frame)
    if interp:
        fc = None
        ad = ob.animation_data
        if ad and ad.action:
            fc = find_fcurve(ad.action, path)
        if fc:
            fc.keyframe_points[-1].interpolation = interp


def find_fcurve(action, path, index=0):
    try:
        for fc in action.fcurves:
            if fc.data_path == path and fc.array_index == index:
                return fc
    except AttributeError:
        pass
    # Blender 5 layered actions
    try:
        for layer in action.layers:
            for strip in layer.strips:
                for cb in strip.channelbags:
                    for fc in cb.fcurves:
                        if fc.data_path == path and fc.array_index == index:
                            return fc
    except AttributeError:
        pass
    return None


def all_fcurves(idblock):
    ad = idblock.animation_data
    out = []
    if not ad or not ad.action:
        return out
    try:
        out = list(ad.action.fcurves)
    except AttributeError:
        for layer in ad.action.layers:
            for strip in layer.strips:
                for cb in strip.channelbags:
                    out += list(cb.fcurves)
    return out


def add_point_light(name, coll_, loc, rgb, radius=0.3):
    ld = bpy.data.lights.new(name, "POINT")
    ld.color = rgb
    ld.shadow_soft_size = radius
    ld.energy = 0
    ob = bpy.data.objects.new(name, ld)
    ob.location = loc
    coll_.objects.link(ob)
    return ob


def ember_system(emitter, name, inst, start, end, count, life, vel, rnd, size, seed):
    mod = emitter.modifiers.new(name, "PARTICLE_SYSTEM")
    psys = emitter.particle_systems[mod.name] if mod.name in emitter.particle_systems else emitter.particle_systems[-1]
    ps = psys.settings
    ps.name = name
    psys.seed = seed
    ps.count = count
    ps.frame_start, ps.frame_end = start, end
    ps.lifetime = life
    ps.lifetime_random = 0.35
    ps.emit_from = "FACE"
    ps.distribution = "RAND"
    ps.physics_type = "NEWTON"
    ps.normal_factor = 0.0
    ps.object_align_factor = vel
    ps.factor_random = rnd
    ps.brownian_factor = 0.15
    ps.effector_weights.gravity = 0.0
    ps.render_type = "OBJECT"
    ps.instance_object = inst
    ps.particle_size = size
    ps.size_random = 0.45
    ps.use_rotations = False
    ps.display_method = "RENDER"
    return psys


def build_vfx(sc, parts):
    c_vfx = parts["c_vfx"]
    f_idle0 = 1
    f_burn0 = IDLE_FRAMES + 1
    f_flare0 = f_burn0 + BURN_FRAMES
    f_ret0 = f_flare0 + FLARE_FRAMES
    f_end = f_ret0 + RETURN_FRAMES
    sc.frame_start, sc.frame_end = 1, f_end
    ctrl = bpy.data.objects.new("BurnFX_Controller", None)
    c_vfx.objects.link(ctrl)
    for k, v in (("idle_frames", IDLE_FRAMES), ("burn_frames", BURN_FRAMES), ("flare_frames", FLARE_FRAMES),
                 ("return_frames", RETURN_FRAMES), ("fps", FPS)):
        ctrl[k] = v
    rnd = random.Random(7)
    hz = S  # px -> studs helper

    def phase(f):
        if f < f_burn0:
            return "idle"
        if f < f_flare0:
            return "burn"
        if f < f_ret0:
            return "flare"
        return "return"

    # ---- glow strengths -----------------------------------------------------------------------------------------
    for group, obs in parts["glow"].items():
        for ob in obs:
            base = ob["glow"]
            for f in range(1, f_end + 1, 3):
                ph = phase(f)
                if group == "bulbs":
                    continue
                if ph == "idle" or ph == "return":
                    if group in ("bars", "furnace"):
                        v = base * (0.85 + 0.3 * rnd.random())
                    else:
                        v = base * (0.9 + 0.15 * math.sin(f / 48 * 2 * math.pi))
                    if ph == "return":
                        k = (f - f_ret0) / RETURN_FRAMES
                        peak = {"bars": 4.0, "furnace": 5.0}.get(group, 2.0)
                        v = v + (peak - v) * max(0.0, 1 - k) ** 2
                elif ph == "burn":
                    if group in ("bars", "furnace"):
                        v = (4.0 if group == "bars" else 8.0) * (0.75 + 0.5 * rnd.random())
                    else:
                        v = 2.4 + 0.9 * math.sin((f - f_burn0) / 12 * 2 * math.pi)
                else:  # flare
                    k = (f - f_flare0) / FLARE_FRAMES
                    v = (12.0 if group in ("bars", "furnace") else 6.0) * (1 - 0.5 * k)
                key(ob, '["glow"]', v, f)
    # bulbs: soft idle glow; a chase while burning; all flash at the flare
    order = [b for b in parts["bulbs"] if b.name.startswith("Bulb_Beam_")]
    order = sorted([b for b in order if b.name[-1].isdigit()], key=lambda b: b.name)
    others = [b for b in parts["bulbs"] if b not in order]
    for f in range(1, f_end + 1):
        ph = phase(f)
        for i, b in enumerate(parts["bulbs"]):
            if ph in ("idle", "return"):
                v = 2.2
            elif ph == "burn":
                step = (f - f_burn0) // 3
                if b in order:
                    v = 9.0 if order.index(b) == step % len(order) else 0.25
                else:
                    v = 7.0 if (step + others.index(b)) % 2 == 0 else 0.3
            else:
                v = 11.0 if ((f - f_flare0) // 3) % 2 == 0 else 1.0
            if f == 1 or ph != "idle" or f in (f_burn0 - 1,):
                key(b, '["glow"]', v, f, "CONSTANT")

    # ---- lights ----------------------------------------------------------------------------------------------------
    furn = add_point_light("FX_FurnaceLight", c_vfx, (0, -100 * hz, 88 * hz), (1.0, 0.45, 0.12), 0.4)
    marq = add_point_light("FX_MarqueeLight", c_vfx, (0, -95 * hz, 318 * hz), (1.0, 0.8, 0.35), 0.5)
    sideL = add_point_light("FX_SideLight_L", c_vfx, (-150 * hz, 19 * hz, 207 * hz), (1.0, 0.5, 0.15), 0.4)
    sideR = add_point_light("FX_SideLight_R", c_vfx, (150 * hz, 19 * hz, 207 * hz), (1.0, 0.5, 0.15), 0.4)
    flare = add_point_light("FX_FlareLight", c_vfx, (0, -140 * hz, 120 * hz), (1.0, 0.7, 0.3), 0.8)
    for f in range(1, f_end + 1, 2):
        ph = phase(f)
        if ph == "idle":
            e_f = 18 * (0.8 + 0.4 * rnd.random()); e_m = 0; e_s = 0; e_x = 0
        elif ph == "burn":
            e_f = 110 * (0.75 + 0.5 * rnd.random())
            puls = 0.5 + 0.5 * math.sin((f - f_burn0) / 12 * 2 * math.pi)
            e_m = 15 + 75 * puls; e_s = 10 + 50 * (1 - puls); e_x = 0
        elif ph == "flare":
            k = (f - f_flare0) / FLARE_FRAMES
            e_f = 160 * (1 - k) + 40; e_m = 60 * (1 - k); e_s = 40 * (1 - k); e_x = 900 * (1 - k) ** 2
        else:
            k = (f - f_ret0) / RETURN_FRAMES
            e_f = 18 + 40 * (1 - k) ** 2; e_m = 0; e_s = 0; e_x = 0
        for ob, e in ((furn, e_f), (marq, e_m), (sideL, e_s), (sideR, e_s), (flare, e_x)):
            ob.data.energy = e
            ob.data.keyframe_insert("energy", frame=f)

    # ---- particles (square embers and blocky fire) -----------------------------------------------------------------
    def cube(name, rgb, strength):
        me = bpy.data.meshes.new(name)
        bm = bmesh.new(); bmesh.ops.create_cube(bm, size=1.0); bm.to_mesh(me); bm.free()
        ob = bpy.data.objects.new(name, me)
        me.materials.append(material_fx(name + "_Mat", rgb, strength))
        ob.location = (0, 0, -50)
        c_vfx.objects.link(ob)
        ob.hide_render = False
        return ob
    ember = cube("FX_EmberCube", hx("FF8A1E"), 6.0)
    fire = cube("FX_FireCube", hx("FFC23A"), 11.0)
    fire2 = cube("FX_FireCubeHot", hx("FF5A10"), 9.0)

    def plane(name, loc, sx, sy, rot=(0, 0, 0)):
        me = bpy.data.meshes.new(name)
        bm = bmesh.new()
        bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=0.5)
        bm.to_mesh(me); bm.free()
        ob = bpy.data.objects.new(name, me)
        ob.location = loc; ob.scale = (sx, sy, 1); ob.rotation_euler = rot
        c_vfx.objects.link(ob)
        ob.show_instancer_for_render = False
        ob.show_instancer_for_viewport = False
        ob.parent = parts["bounce"]
        ob.matrix_parent_inverse = parts["bounce"].matrix_world.inverted()
        return ob

    # idle embers drift out of the furnace mouth and up the front; active ones are many more
    e_mouth = plane("FX_EmberEmitter", (0, -100 * hz, 112 * hz), 90 * hz, 14 * hz)
    ember_system(e_mouth, "Embers_Idle", ember, 1, f_end, max(4, int(f_end / FPS * 3)), 34, (0, -0.25, 1.4), 0.5, 0.07, 3)
    ember_system(e_mouth, "Embers_Burn", ember, f_burn0, f_flare0, max(10, int(BURN_FRAMES / FPS * 22)), 40, (0, -0.4, 2.4), 0.8, 0.085, 5)
    # blocky fire rising behind the bars while burning
    e_fire = plane("FX_FireEmitter", (0, -68 * hz, 63 * hz), 100 * hz, 16 * hz)
    ember_system(e_fire, "Fire_Burn", fire, f_burn0, f_flare0, max(20, int(BURN_FRAMES / FPS * 75)), 12, (0, 0, 2.6), 0.5, 0.24, 9)
    ember_system(e_fire, "Fire_BurnHot", fire2, f_burn0, f_flare0, max(20, int(BURN_FRAMES / FPS * 50)), 10, (0, 0, 2.0), 0.4, 0.27, 11)
    ember_system(e_fire, "Fire_Idle", fire2, 1, f_end, max(6, int(f_end / FPS * 6)), 8, (0, 0, 1.0), 0.3, 0.11, 13)
    # a few embers always drift off the flame emblem (as on the reference sheet), more while burning
    e_top = plane("FX_EmblemEmberEmitter", (0, -10 * hz, 432 * hz), 70 * hz, 40 * hz)
    ember_system(e_top, "Embers_Emblem", ember, 1, f_end, max(6, int(f_end / FPS * 2.5)), 40, (0, 0, 0.7), 0.9, 0.06, 21)
    ember_system(e_top, "Embers_EmblemBurn", ember, f_burn0, f_flare0, max(6, int(BURN_FRAMES / FPS * 8)), 36, (0, -0.2, 1.2), 1.0, 0.07, 23)
    # the finish: a short burst of embers out of the furnace
    e_burst = plane("FX_BurstEmitter", (0, -104 * hz, 100 * hz), 80 * hz, 20 * hz)
    ember_system(e_burst, "Embers_FinishBurst", ember, f_flare0, f_flare0 + 2, 45, 26, (0, -2.2, 3.0), 1.4, 0.1, 17)

    # ---- body bounce while burning (the base stays on the floor) ---------------------------------------------------
    bounce = parts["bounce"]
    for f in range(1, f_end + 1):
        ph = phase(f)
        if ph == "burn":
            t = (f - f_burn0) % 8
            sz = {0: 1.0, 2: 1.016, 4: 0.99, 6: 1.004}.get(t)
            if sz is None:
                continue
            sxy = 1 + (1 - sz) * 0.4
            bounce.scale = (sxy, sxy, sz)
            bounce.keyframe_insert("scale", frame=f)
        elif f in (1, f_burn0 - 1, f_flare0, f_flare0 + 3, f_flare0 + 7, f_ret0):
            s = {f_flare0 + 3: (0.985, 0.985, 1.03)}.get(f, (1, 1, 1))
            bounce.scale = s
            bounce.keyframe_insert("scale", frame=f)

    # ---- lever pull at the start, reels spin while burning and stop one by one on a flame ------------------------
    lever = parts["lever"]
    for f, ang in ((1, 0), (f_burn0 - 1, 0), (f_burn0 + 4, -38), (f_burn0 + 14, 0)):
        lever.rotation_euler = (math.radians(ang), 0, 0)
        lever.keyframe_insert("rotation_euler", index=0, frame=f)
    for i, reel in enumerate(parts["reels"]):
        stop = f_flare0 - 18 + i * 6
        spins = 4 + i
        for f, ang in ((1, 0), (f_burn0 + 2, 0), (stop, -360 * spins)):
            reel.rotation_euler = (math.radians(ang), 0, 0)
            reel.keyframe_insert("rotation_euler", index=0, frame=f)
        for fc in all_fcurves(reel):
            for kp in fc.keyframe_points:
                kp.interpolation = "SINE"
                kp.easing = "EASE_OUT"
    return dict(burn_start=f_burn0, flare_start=f_flare0, return_start=f_ret0, end=f_end)


# ------------------------------------------------------------------------------------------------ render setup
def build_render_setup(sc, parts):
    c = parts["c_render"]
    try:
        sc.render.engine = "BLENDER_EEVEE"
    except TypeError:
        sc.render.engine = "BLENDER_EEVEE_NEXT"
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.look = "None"
    world = bpy.data.worlds.new("Studio")
    sc.world = world
    use_nodes(world)
    bg = world.node_tree.nodes.get("Background") or world.node_tree.nodes.new("ShaderNodeBackground")
    if not bg.outputs[0].links:
        out = world.node_tree.nodes.get("World Output") or world.node_tree.nodes.new("ShaderNodeOutputWorld")
        world.node_tree.links.new(bg.outputs[0], out.inputs[0])
    bg.inputs["Color"].default_value = (0.62, 0.56, 0.55, 1)
    bg.inputs["Strength"].default_value = 0.55
    floor_me = bpy.data.meshes.new("Studio_Floor")
    bm = bmesh.new(); bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=40); bm.to_mesh(floor_me); bm.free()
    floor = bpy.data.objects.new("Studio_Floor", floor_me)
    fm = bpy.data.materials.new("Studio_Floor_Mat")
    use_nodes(fm)
    fb = fm.node_tree.nodes["Principled BSDF"]
    fb.inputs["Base Color"].default_value = (0.66, 0.6, 0.59, 1)
    fb.inputs["Roughness"].default_value = 0.9
    floor_me.materials.append(fm)
    c.objects.link(floor)
    h = TOTAL_HEIGHT
    for name, loc, energy, size in (("Studio_Key", (-9, -12, h * 1.4), 2600, 9), ("Studio_Fill", (11, -9, h * 0.8), 1100, 9),
                                    ("Studio_Rim", (4, 14, h * 1.5), 1500, 8), ("Studio_Back", (-10, 12, h * 0.6), 700, 8)):
        ld = bpy.data.lights.new(name, "AREA")
        ld.energy = energy; ld.size = size
        ob = bpy.data.objects.new(name, ld)
        ob.location = loc
        direction = Vector((0, 0, h * 0.45)) - Vector(loc)
        ob.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
        c.objects.link(ob)
    cam_d = bpy.data.cameras.new("View_Camera")
    cam_d.lens = 70
    cam = bpy.data.objects.new("View_Camera", cam_d)
    c.objects.link(cam)
    sc.camera = cam
    sc.render.resolution_x = sc.render.resolution_y = 512
    try:
        sc.eevee.taa_render_samples = 48
    except AttributeError:
        pass
    return cam


if __name__ == "__main__":
    sc, parts = build()
    timing = build_vfx(sc, parts)
    build_render_setup(sc, parts)
    sc.frame_set(1)
    os.makedirs(os.path.dirname(OUT_BLEND), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=OUT_BLEND, compress=True)
    tris = 0
    for ob in bpy.data.objects:
        if ob.type == "MESH" and not ob.name.startswith(("FX_", "Studio_")):
            tris += sum(len(p.vertices) - 2 for p in ob.data.polygons)
    print("BUILD_OK", OUT_BLEND, "S=%.5f" % S, "tris=%d" % tris, timing)
