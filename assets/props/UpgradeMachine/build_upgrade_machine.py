"""UPGRADE slot machine for Weekend Heist (Agent A, 2026-11-14).

Built from the user's three-view sheet (reference/three_views.webp), in Blender 5.2, 1 unit = 1 stud:
    blender -b --factory-startup --python build_upgrade_machine.py -- [out.blend]

Layout is written in reference-sheet pixels and scaled by S:
    x = across, from the machine's centre (front view), right = +X
    d = depth from the plinth's front edge (side view), front = small d; Blender Y = (d - D_CENTRE), front = -Y
    z = height from the floor (front view: floor at sheet y 861)
Colours are vertex colours (one byte "Col" attribute per mesh, sRGB written as is: the project's tested convention).
Parts that move or glow in game are separate objects with their origin at their pivot or centre:
    Lever (pivot at the hub), Glow_Letter1_U .. Glow_Letter7_E, Glow_Arrow, Glow_BaseStrips, Glow_Gem,
    Button_Left / Button_Center / Button_Right, Screen_Bezel.
Glow objects carry white vertex colours: the colour (and its brightness) is set in Roblox (Neon + Color) and here by
the object properties "rgb" and "glow", which the preview animation keys.
"""
import bpy, bmesh, math, os, sys
from mathutils import Vector, Matrix

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
HERE = os.path.dirname(os.path.abspath(__file__)) if "__file__" in globals() else os.getcwd()
OUT_BLEND = ARGV[0] if ARGV else os.path.join(HERE, "UpgradeMachine.blend")

# ------------------------------------------------------------------------------------------------ size
TOTAL_HEIGHT = 10.5          # studs, floor to the crown's top (about 1.7x the project's avatar, ~6.2 studs)
REF_HEIGHT_PX = 839.0        # the same height on the sheet's front view
S = TOTAL_HEIGHT / REF_HEIGHT_PX
D_CENTRE = 181.0             # half the plinth depth (side view px)
LEVER_PIVOT = (280.0, 145.0, 341.0)   # x, d, z of the lever hub's centre (side view hub, front view x)
LEVER_PULL_DEG = 115.0                # how far the confirmation pulls it (knob forward and down)
AVATAR_HEIGHT = 6.2          # scale reference figure (studs), not exported


def hx(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4))


# sRGB palette (sampled from the sheet, a little brighter for Roblox's lighting)
PAL = {
    "purple": hx("70149E"), "purple_top": hx("8C28C8"), "purple_side": hx("560E7D"), "purple_bottom": hx("3C0A5A"),
    "purple_back": hx("4E0C70"),
    "deep": hx("500C73"), "deep_top": hx("641290"), "deep_side": hx("420A62"), "deep_bottom": hx("300848"),
    "deep_back": hx("3A0858"),
    "plum": hx("8A1CBE"), "plum_top": hx("A537DC"), "plum_side": hx("6E149B"), "plum_bottom": hx("520E74"),
    "plum_back": hx("5E1186"),
    "gold": hx("F6BE32"), "gold_top": hx("FFD75A"), "gold_side": hx("DC9619"), "gold_bottom": hx("B4730F"),
    "gold_back": hx("C88214"),
    "dark": hx("1E1C24"), "dark_top": hx("2A2832"), "dark_side": hx("17151C"),
    "slate": hx("3C3B44"), "slate_top": hx("4A4952"), "slate_side": hx("2E2D35"),
    "knob": hx("8C16BE"), "knob_top": hx("A632DC"), "knob_side": hx("700F9C"),
    "button_purple": hx("BA3AF0"), "button_purple_top": hx("CF62FF"), "button_purple_side": hx("9A28CC"),
    "button_rim": hx("10251A"),
    "screen_edge": hx("063212"), "screen_mid": hx("118A32"), "screen_core": hx("2ED25A"),
    "hole": hx("0A0A0E"),
    "white": (1.0, 1.0, 1.0),
    "mannequin": hx("8A8A92"),
}
FACES6 = ("top", "bottom", "front", "back", "left", "right")


def shade(col):
    """a palette name -> per-face colours (top lighter, sides darker) when the variants exist"""
    if isinstance(col, dict):
        return {k: PAL[col.get(k, col.get("all", "white"))] for k in FACES6}
    if isinstance(col, tuple):
        return {k: col for k in FACES6}
    base = PAL[col]
    return {
        "top": PAL.get(col + "_top", base), "bottom": PAL.get(col + "_bottom", PAL.get(col + "_side", base)),
        "front": base, "back": PAL.get(col + "_back", PAL.get(col + "_side", base)),
        "left": PAL.get(col + "_side", base), "right": PAL.get(col + "_side", base),
    }


def face_kind(n):
    """which of the 6 directions a (Blender) normal mostly faces; chamfers lean to the top, then to the front"""
    if n.z > 0.45:
        return "top"
    if n.z < -0.6:
        return "bottom"
    if abs(n.y) >= abs(n.x) - 1e-6:
        return "front" if n.y < 0 else "back"
    return "right" if n.x > 0 else "left"


def chamfered_box(hx_, hy_, hz_, c):
    """a box centred on the origin with half sizes (px) and every edge chamfered by c (px): verts, faces"""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=2.0)
    for v in bm.verts:
        v.co = Vector((v.co.x * hx_, v.co.y * hy_, v.co.z * hz_))
    if c > 0:
        c = min(c, 0.45 * min(hx_, hy_, hz_) * 2)
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=c, segments=1, profile=0.5, affect="EDGES",
                        clamp_overlap=True)
    bm.verts.index_update()
    verts = [v.co.copy() for v in bm.verts]
    faces = [[v.index for v in f.verts] for f in bm.faces]
    bm.free()
    return verts, faces


class MB:
    """Collects geometry (in sheet px) and turns it into one vertex-coloured mesh object."""

    def __init__(self, name):
        self.name, self.verts, self.faces, self.cols = name, [], [], []

    # -- low level -------------------------------------------------------------------------------
    def add(self, verts_px, faces, colour_of_face):
        """verts in px (x, Y px, z); colour_of_face(normal, face index) -> rgb or a list of rgb per corner"""
        b = len(self.verts)
        pts = [Vector(v) for v in verts_px]
        for f in faces:
            a, bb, c = pts[f[0]], pts[f[1]], pts[f[2]]
            n = (bb - a).cross(c - a)
            n = n.normalized() if n.length > 1e-9 else Vector((0, 0, 1))
            self.faces.append(tuple(b + i for i in f))
            self.cols.append(colour_of_face(n, f))
        self.verts += [p * S for p in pts]

    # -- boxes -----------------------------------------------------------------------------------
    def box(self, x0, x1, d0, d1, z0, z1, col, c=0.0):
        """axis-aligned box in px (x, depth d, height z); c = edge chamfer (px)"""
        x0, x1 = sorted((x0, x1)); d0, d1 = sorted((d0, d1)); z0, z1 = sorted((z0, z1))
        if x1 - x0 < 1e-6 or d1 - d0 < 1e-6 or z1 - z0 < 1e-6:
            return
        centre = Vector(((x0 + x1) / 2, (d0 + d1) / 2 - D_CENTRE, (z0 + z1) / 2))
        self.obox(centre, (Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))),
                  ((x1 - x0) / 2, (d1 - d0) / 2, (z1 - z0) / 2), col, c)

    def boxm(self, x0, x1, d0, d1, z0, z1, col, c=0.0):
        """a box and its mirror across x = 0"""
        self.box(x0, x1, d0, d1, z0, z1, col, c)
        self.box(-x1, -x0, d0, d1, z0, z1, col, c)

    def obox(self, centre, axes, half, col, c=0.0):
        """oriented box: centre (px, Blender Y in px), 3 unit axes, half sizes (px)"""
        verts, faces = chamfered_box(half[0], half[1], half[2], c)
        ax, ay, az = axes
        world = [centre + ax * v.x + ay * v.y + az * v.z for v in verts]
        cols = shade(col)
        self.add([tuple(w) for w in world], faces, lambda n, f: cols[face_kind(n)])

    def prism(self, poly, z0, z1, col):
        """a convex footprint poly [(x, d)...] extruded from z0 to z1 (any winding)"""
        poly = ccw(poly)
        cols = shade(col)
        n = len(poly)
        verts = [(x, d - D_CENTRE, z0) for x, d in poly] + [(x, d - D_CENTRE, z1) for x, d in poly]
        faces = caps(list(range(n))[::-1]) + caps([n + i for i in range(n)])
        for i in range(n):
            j = (i + 1) % n
            faces.append([i, j, n + j, n + i])
        self.add(verts, faces, lambda nn, f: cols[face_kind(nn)])

    def xprism(self, profile, x0, x1, col):
        """a convex side profile [(d, z)...] extruded across x from x0 to x1 (any winding)"""
        profile = ccw(profile)[::-1]          # clockwise in (Y, Z): caps and sides come out facing outwards
        cols = shade(col)
        n = len(profile)
        verts = [(x0, d - D_CENTRE, z) for d, z in profile] + [(x1, d - D_CENTRE, z) for d, z in profile]
        faces = caps(list(range(n))) + caps([n + i for i in range(n)][::-1])
        for i in range(n):
            j = (i + 1) % n
            faces.append([i, n + i, n + j, j])
        self.add(verts, faces, lambda nn, f: cols[face_kind(nn)])

    def yprism(self, poly_xz, d0, d1, col):
        """a convex front shape [(x, z)...] extruded along the depth from d0 to d1 (any winding)"""
        poly_xz = ccw(poly_xz)
        cols = shade(col)
        n = len(poly_xz)
        y0, y1 = d0 - D_CENTRE, d1 - D_CENTRE
        verts = [(x, y0, z) for x, z in poly_xz] + [(x, y1, z) for x, z in poly_xz]
        faces = caps(list(range(n))) + caps([n + i for i in range(n)][::-1])
        for i in range(n):
            j = (i + 1) % n
            faces.append([i, n + i, n + j, j])
        self.add(verts, faces, lambda nn, f: cols[face_kind(nn)])

    # -- frames and pixel art --------------------------------------------------------------------
    def frame(self, cx, cz, w, h, t, d0, d1, col, c=0.0):
        """a rectangular frame (front view) with stepped corners: outer w x h, bar thickness t"""
        x0, x1, z0, z1 = cx - w / 2, cx + w / 2, cz - h / 2, cz + h / 2
        self.box(x0 + t, x1 - t, d0, d1, z1 - t, z1, col, c)          # top
        self.box(x0 + t, x1 - t, d0, d1, z0, z0 + t, col, c)          # bottom
        self.box(x0, x0 + t, d0, d1, z0 + t, z1 - t, col, c)          # left
        self.box(x1 - t, x1, d0, d1, z0 + t, z1 - t, col, c)          # right
        for sx, sz in ((1, 1), (1, -1), (-1, 1), (-1, -1)):           # inner corner steps
            ix = x0 + t if sx < 0 else x1 - 2 * t
            iz = z0 + t if sz < 0 else z1 - 2 * t
            self.box(ix, ix + t, d0, d1, iz, iz + t, col, c)

    def pixels(self, rows, cmap, cx, cz, p, d0, d1, c=0.0, pv=None):
        """pixel art on the front plane: rows (top first) of characters, '.' empty; centred on (cx, cz);
        p = pixel width, pv = pixel height (default p)"""
        pv = pv or p
        n, m = len(rows[0]), len(rows)
        u0, vtop = cx - n * p / 2.0, cz + m * pv / 2.0
        for r0, r1, c0, c1, ch in greedy(rows):
            self.box(u0 + c0 * p, u0 + (c1 + 1) * p, d0, d1, vtop - (r1 + 1) * pv, vtop - r0 * pv, cmap[ch], c)

    def tilt_x(self, deg, d_pivot, z_pivot):
        """rotate everything collected so far about a lateral axis through (d, z) px; negative = top leans back"""
        a = math.radians(deg)
        py, pz = (d_pivot - D_CENTRE) * S, z_pivot * S
        ca, sa = math.cos(a), math.sin(a)
        for v in self.verts:
            y, z = v.y - py, v.z - pz
            v.y, v.z = py + y * ca - z * sa, pz + y * sa + z * ca

    def side_pixels(self, rows, cmap, x0, x1, cd, cz, p, mirror_front):
        """pixel art on a side plane (x0..x1 thick): columns run along the depth; front of the art toward small d"""
        n, m = len(rows[0]), len(rows)
        d_start, vtop = cd - n * p / 2.0, cz + m * p / 2.0
        for r0, r1, c0, c1, ch in greedy(rows):
            if mirror_front:
                da, db = d_start + c0 * p, d_start + (c1 + 1) * p
            else:
                da, db = cd + n * p / 2.0 - (c1 + 1) * p, cd + n * p / 2.0 - c0 * p
            self.box(x0, x1, da, db, vtop - (r1 + 1) * p, vtop - r0 * p, cmap[ch])

    # -- build -----------------------------------------------------------------------------------
    def build(self, collection, material, origin_px=None, props=None):
        """origin in px (x, d, z); the mesh is stored relative to it and the object placed there"""
        if origin_px is None:
            lo = Vector((min(v.x for v in self.verts), min(v.y for v in self.verts), min(v.z for v in self.verts)))
            hi = Vector((max(v.x for v in self.verts), max(v.y for v in self.verts), max(v.z for v in self.verts)))
            o = (lo + hi) / 2
        else:
            o = Vector((origin_px[0], origin_px[1] - D_CENTRE, origin_px[2])) * S
        me = bpy.data.meshes.new(self.name)
        me.from_pydata([v - o for v in self.verts], [], self.faces)
        me.validate(clean_customdata=False)
        me.update()
        vertex_colour(me, self.cols)
        ob = bpy.data.objects.new(self.name, me)
        ob.location = o
        collection.objects.link(ob)
        me.materials.append(material)
        for poly in me.polygons:
            poly.use_smooth = False
        for k, v in (props or {}).items():
            ob[k] = v
        return ob


def vertex_colour(me, face_cols):
    """One BYTE_COLOR corner attribute "Col" (project convention: the sRGB value written through .color).
    face_cols: one rgb per face, or a list of rgb per corner."""
    att = me.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
    for poly, c in zip(me.polygons, face_cols):
        for k, li in enumerate(poly.loop_indices):
            cc = c[k] if isinstance(c, list) else c
            att.data[li].color = (cc[0], cc[1], cc[2], 1.0)
    me.color_attributes.active_color = att
    me.color_attributes.render_color_index = me.color_attributes.active_color_index


def caps(loop):
    """a convex cap as one face (up to 4 corners) or a fan of triangles (no n-gons for the gate and the importer)"""
    if len(loop) <= 4:
        return [loop]
    return [[loop[0], loop[i], loop[i + 1]] for i in range(1, len(loop) - 1)]


def ccw(pts):
    """a 2D polygon in counter-clockwise order (first axis right, second axis up)"""
    area = sum(pts[i][0] * pts[(i + 1) % len(pts)][1] - pts[(i + 1) % len(pts)][0] * pts[i][1] for i in range(len(pts)))
    return list(pts) if area > 0 else list(pts)[::-1]


def greedy(rows):
    """rows (top first) of characters ('.' = empty) -> rectangles (r0, r1, c0, c1, ch)"""
    runs = []
    for r, line in enumerate(rows):
        c = 0
        while c < len(line):
            ch = line[c]
            if ch == ".":
                c += 1
                continue
            c1 = c
            while c1 + 1 < len(line) and line[c1 + 1] == ch:
                c1 += 1
            runs.append([r, r, c, c1, ch])
            c = c1 + 1
    merged = []
    for run in runs:
        for mm in merged:
            if mm[1] == run[0] - 1 and mm[2] == run[2] and mm[3] == run[3] and mm[4] == run[4]:
                mm[1] = run[0]
                break
        else:
            merged.append(run)
    return merged


# ------------------------------------------------------------------------------------------------ pixel art
GLYPHS = {   # 6 x 8, chunky, notched corners like the sheet's sign
    "U": ["##..##", "##..##", "##..##", "##..##", "##..##", "##..##", "######", ".####."],
    "P": ["#####.", "######", "##..##", "##..##", "######", "#####.", "##....", "##...."],
    "G": [".####.", "######", "##....", "##.###", "##.###", "##..##", "######", ".####."],
    "R": ["#####.", "######", "##..##", "##..##", "#####.", "####..", "##.##.", "##..##"],
    "A": [".####.", "######", "##..##", "##..##", "######", "######", "##..##", "##..##"],
    "D": ["#####.", "######", "##..##", "##..##", "##..##", "##..##", "######", "#####."],
    "E": ["######", "######", "##....", "#####.", "#####.", "##....", "######", "######"],
}
SPADE_BIG = [   # 11 x 12
    ".....#.....",
    "....###....",
    "...#####...",
    "..#######..",
    ".#########.",
    "###########",
    "###########",
    "###########",
    ".####.####.",
    ".....#.....",
    "....###....",
    "..#######..",
]
SPADE_SMALL = [  # 7 x 8
    "...#...",
    "..###..",
    ".#####.",
    "#######",
    "#######",
    ".##.##.",
    "...#...",
    "..###..",
]
CHEVRON = [      # 9 x 5, thick
    "....#....",
    "...###...",
    "..#####..",
    ".###.###.",
    "###...###",
]


# ------------------------------------------------------------------------------------------------ scene
def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.unit_settings.system = "NONE"
    sc.render.fps = 30
    return sc


def coll(name, parent=None):
    c = bpy.data.collections.new(name)
    (parent or bpy.context.scene.collection).children.link(c)
    return c


def use_nodes(idb):
    try:
        idb.use_nodes = True
    except (AttributeError, TypeError):
        pass


def material_opaque():
    mat = bpy.data.materials.new("UM_VertexColour")
    use_nodes(mat)
    nt = mat.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    vc = nt.nodes.new("ShaderNodeVertexColor"); vc.layer_name = "Col"
    gm = nt.nodes.new("ShaderNodeGamma"); gm.inputs["Gamma"].default_value = 2.2
    nt.links.new(vc.outputs["Color"], gm.inputs["Color"])
    nt.links.new(gm.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.5
    mat.use_backface_culling = True
    return mat


def material_glow():
    """colour = object property rgb (sRGB, undone with a 2.2 gamma), emission = rgb x object property glow"""
    mat = bpy.data.materials.new("UM_Glow")
    use_nodes(mat)
    nt = mat.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    at_c = nt.nodes.new("ShaderNodeAttribute"); at_c.attribute_type = "OBJECT"; at_c.attribute_name = "rgb"
    gm = nt.nodes.new("ShaderNodeGamma"); gm.inputs["Gamma"].default_value = 2.2
    at_g = nt.nodes.new("ShaderNodeAttribute"); at_g.attribute_type = "OBJECT"; at_g.attribute_name = "glow"
    nt.links.new(at_c.outputs["Color"], gm.inputs["Color"])
    nt.links.new(gm.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(gm.outputs["Color"], bsdf.inputs["Emission Color"])
    nt.links.new(at_g.outputs["Fac"], bsdf.inputs["Emission Strength"])
    bsdf.inputs["Roughness"].default_value = 0.35
    mat.use_backface_culling = True
    return mat


def glow_props(rgb_hex, glow):
    return {"rgb": list(hx(rgb_hex)), "glow": glow}


GREEN = "2BF06E"        # emerald glow (letters, arrow, strips, gem, centre button) at rest


# ------------------------------------------------------------------------------------------------ the machine
def build():
    sc = reset()
    root = coll("UpgradeMachine")
    c_static = coll("Cabinet", root)
    c_move = coll("Moving", root)
    c_glow = coll("Glow", root)
    c_ref = coll("Scale_Reference", root)
    c_render = coll("Render_Setup", root)
    m_op, m_glow = material_opaque(), material_glow()
    made = {}

    # ---- base (v2, measured on the sheet row by row): plinth with a bottom bevel, gold trim, first purple step ----
    mb = MB("Body_Base")
    def octo(w, d0, d1, ch):
        return [(-w + ch, d0), (w - ch, d0), (w, d0 + ch), (w, d1 - ch), (w - ch, d1), (-w + ch, d1), (-w, d1 - ch),
                (-w, d0 + ch)]
    mb.prism(octo(300, 6, 356, 26), 0, 6, "deep")                 # the sheet's plinth narrows at the floor
    mb.prism(octo(319, 0, 362, 30), 6, 14, "deep")
    mb.prism(octo(312, 7, 355, 28), 14, 32, "dark")               # recess band for the light strips
    mb.prism(octo(319, 0, 362, 30), 32, 55, "deep")
    mb.prism(octo(309, 7, 356, 26), 55, 88, "gold")               # gold trim
    mb.prism(octo(300, 11, 352, 22), 88, 95, "gold")              # its narrower top edge
    mb.prism(octo(290, 12, 352, 18), 95, 104, "purple")           # first purple step, full width
    made["Body_Base"] = mb.build(c_static, m_op, origin_px=(0, D_CENTRE, 0))

    mb = MB("Glow_BaseStrips")
    mb.box(-262, 262, 3, 9, 17, 29, "white")
    mb.boxm(310, 319, 44, 318, 17, 29, "white")
    made["Glow_BaseStrips"] = mb.build(c_glow, m_glow, props=glow_props(GREEN, 2.4))

    # ---- lower body: stepped side bases, columns, recess, spade panel, outer pillars at the console ----------------
    mb = MB("Body_Lower")
    for x_in, x_out, d0, z0, z1 in ((122, 278, 16, 104, 123), (126, 268, 21, 123, 137), (130, 262, 37, 137, 155)):
        mb.boxm(x_in, x_out, d0, 346, z0, z1, "purple", c=3)
    mb.box(-254, 254, 55, 343, 104, 247, "purple", c=4)           # core behind the columns
    mb.box(-133, 133, 54, 60, 104, 247, "deep")                   # recess between the columns
    mb.boxm(133, 247, 42, 60, 155, 235, "plum", c=4)              # columns
    mb.boxm(128, 252, 36, 60, 235, 247, "plum", c=3)              # capitals
    mb.boxm(248, 261, 60, 128, 211, 233, "purple", c=3)           # outer pillars beside the console, kept behind the
    mb.boxm(248, 272, 60, 128, 233, 306, "purple", c=3)           # lever's sweep (d >= 60)
    mb.boxm(244, 266, 60, 128, 306, 318, "plum", c=3)
    mb.frame(0, 170.5, 242, 105, 12, 48, 60, "gold", c=2)         # spade panel frame, z 118..223
    mb.box(-112, 112, 52, 60, 128, 213, "dark")
    mb.pixels(SPADE_BIG, {"#": "gold"}, 0, 170.5, 7, 46, 52)
    made["Body_Lower"] = mb.build(c_static, m_op, origin_px=(0, D_CENTRE, 0))

    # ---- console: steeper top (about 40 degrees, like the side view), gold lip, rims, anthracite panel --------------
    mb = MB("Body_Console")
    mb.xprism([(28, 247), (128, 247), (128, 360), (106, 360), (40, 326), (40, 285)], -240, 240, "purple")
    mb.box(-244, 244, 15, 40, 247, 285, "gold", c=4)              # front lip, z 247..285
    s0, s1 = Vector((0, 40 - D_CENTRE, 326)), Vector((0, 106 - D_CENTRE, 360))
    v = (s1 - s0).normalized()
    u = Vector((1, 0, 0))
    n = u.cross(v)
    if n.z < 0:
        n = -n
    length = (s1 - s0).length
    base = s0
    def on_top(x, s, h, t, along, across, col, c=0.0):
        """an oriented box on the sloped top: centre at x across, s along the slope (px), h above the surface"""
        centre = base + u * x + v * s + n * (h + t / 2)
        mb.obox(centre, (u, v, n), (across / 2, along / 2, t / 2), col, c)
    on_top(0, length / 2, 0, 6, length - 4, 470, "slate")
    on_top(0, 8, 3, 8, 16, 484, "gold", 2)
    on_top(0, length - 8, 3, 8, 16, 484, "gold", 2)
    on_top(-233, length / 2, 3, 8, length, 18, "gold", 2)
    on_top(233, length / 2, 3, 8, length, 18, "gold", 2)
    made["Body_Console"] = mb.build(c_static, m_op, origin_px=(0, D_CENTRE, 0))

    for name, x, w, col in (("Button_Left", -130, 75, "button_purple"), ("Button_Right", 130, 75, "button_purple")):
        mb = MB(name)
        centre = base + u * x + v * (length * 0.5) + n * (6 + 6)
        mb.obox(centre, (u, v, n), (w / 2, 18, 6), col, c=3)
        made[name] = mb.build(c_move, m_op)
    mb = MB("Console_ButtonRim")
    centre = base + u * 0 + v * (length * 0.5) + n * (6 + 3)
    mb.obox(centre, (u, v, n), (54, 26, 3), "button_rim", c=2)
    made["Console_ButtonRim"] = mb.build(c_static, m_op)
    mb = MB("Button_Center")
    centre = base + u * 0 + v * (length * 0.5) + n * (6 + 6 + 7)
    mb.obox(centre, (u, v, n), (45, 22, 7), "white", c=3)
    made["Button_Center"] = mb.build(c_glow, m_glow, props=glow_props(GREEN, 2.0))

    # ---- main slab (front at d 136), side panels with chevrons, shoulder emblem boxes, screen columns --------------
    mb = MB("Body_Main")
    mb.box(-252, 252, 180, 343, 104, 596, "purple", c=5)           # core; the screen sits in a recess in front of it
    mb.boxm(170, 252, 136, 182, 104, 505, "purple", c=4)           # front shell beside the screen
    mb.boxm(170, 252, 140, 182, 505, 596, "purple", c=4)           # (behind the emblem boxes there)
    mb.box(-170, 170, 136, 182, 104, 344, "purple", c=4)           # below the screen (behind the console)
    mb.box(-170, 170, 136, 182, 574, 596, "purple", c=4)           # band above the screen, under the sign
    mb.box(-252, 252, 136, 343, 596, 628, "purple", c=5)
    for s in (1, -1):                                              # side panels (gold outline, stepped top-front)
        x0, x1 = (250, 254) if s > 0 else (-254, -250)
        t = 12
        d_a, d_b, z_a, z_b = 150, 318, 162, 572
        mb.box(x0, x1, d_a, d_a + t, z_a, z_b - 2 * t, "gold")
        mb.box(x0, x1, d_b - t, d_b, z_a, z_b, "gold")
        mb.box(x0, x1, d_a + t, d_b - t, z_a, z_a + t, "gold")
        mb.box(x0, x1, d_a + 2 * t, d_b - t, z_b - t, z_b, "gold")
        mb.box(x0, x1, d_a + t, d_a + 2 * t, z_b - 2 * t, z_b - t, "gold")
        cx0, cx1 = (252, 258) if s > 0 else (-258, -252)
        mb.side_pixels(CHEVRON, {"#": "plum"}, cx0, cx1, 256, 446, 11, True)   # two chevrons (^^), more relief
        mb.side_pixels(CHEVRON, {"#": "plum"}, cx0, cx1, 256, 384, 11, True)
    for s in (1, -1):                                              # shoulder emblem boxes, z 513..596
        xa, xb = (175, 298) if s > 0 else (-298, -175)
        cx = (xa + xb) / 2
        mb.frame(cx, 551.5, xb - xa, 93, 14, 137, 186, "gold", c=2)
        mb.box(xa + 10, xb - 10, 141, 186, 513, 590, "dark")
        mb.box(xa + 2, xb - 2, 150, 186, 507, 596, "gold", c=4)
        mb.pixels(SPADE_SMALL, {"#": "gold"}, cx, 551.5, 6.5, 135, 141)
    mb.boxm(168, 212, 128, 146, 352, 512, "plum", c=4)            # columns beside the screen (front flush, d 128)
    mb.boxm(164, 216, 124, 146, 336, 354, "plum", c=3)
    made["Body_Main"] = mb.build(c_static, m_op, origin_px=(0, D_CENTRE, 0))

    # ---- lever mount (static gold octagonal boss on the right side) --------------------------------------------------
    px_, pd_, pz_ = LEVER_PIVOT
    def oct_x(mbx, x0, x1, d, z, r, col):
        k = r * math.tan(math.pi / 8)
        pts = [(d - k, z - r), (d + k, z - r), (d + r, z - k), (d + r, z + k), (d + k, z + r), (d - k, z + r),
               (d - r, z + k), (d - r, z - k)]
        mbx.xprism(pts, x0, x1, col)
    mb = MB("Lever_Mount")
    oct_x(mb, 252, 286, pd_, pz_, 50, "gold")
    oct_x(mb, 286, 292, pd_, pz_, 42, "gold")
    made["Lever_Mount"] = mb.build(c_static, m_op, origin_px=(0, D_CENTRE, 0))

    # ---- lever (moves: cap + rod + knob, origin at the hub's centre) --------------------------------------------------
    mb = MB("Lever")
    oct_x(mb, 292, 302, pd_, pz_, 30, "gold")
    mb.box(px_ - 9, px_ + 9, pd_ - 9, pd_ + 9, pz_, pz_ + 107, "gold", c=3)
    mb.box(px_ - 13, px_ + 13, pd_ - 13, pd_ + 13, pz_ + 95, pz_ + 107, "gold", c=3)
    mb.box(254, 306, pd_ - 33, pd_ + 21, pz_ + 101, pz_ + 155, "knob", c=13)
    made["Lever"] = mb.build(c_move, m_op, origin_px=LEVER_PIVOT)

    # ---- screen: tilted back ~6 degrees like the sheet's cabinet screen; bezel, gradient panel, arrow, wrench ---------
    TILT, TD, TZ = -6.0, 128, 344
    mb = MB("Screen_Bezel")
    mb.frame(0, 459, 340, 230, 24, 128, 152, "gold", c=3)
    mb.tilt_x(TILT, TD, TZ)
    made["Screen_Bezel"] = mb.build(c_move, m_op)

    mb = MB("Screen_Panel")
    gx, gz = 8, 6
    x0, x1, z0, z1, dpan = -152, 152, 367, 551, 148
    grid_v, grid_f, grid_c = [], [], []
    def scol(x, z):
        r = math.sqrt(((x - 0) / 170.0) ** 2 + ((z - 470) / 120.0) ** 2)
        t = max(0.0, min(1.0, r))
        a_, b_, c_ = PAL["screen_core"], PAL["screen_mid"], PAL["screen_edge"]
        if t < 0.55:
            k = t / 0.55
            return tuple(a_[i] + (b_[i] - a_[i]) * k for i in range(3))
        k = (t - 0.55) / 0.45
        return tuple(b_[i] + (c_[i] - b_[i]) * k for i in range(3))
    for j in range(gz + 1):
        for i in range(gx + 1):
            grid_v.append((x0 + (x1 - x0) * i / gx, dpan - D_CENTRE, z0 + (z1 - z0) * j / gz))
    for j in range(gz):
        for i in range(gx):
            a_ = j * (gx + 1) + i
            q = [a_, a_ + 1, a_ + gx + 2, a_ + gx + 1]
            grid_f.append(q)
            grid_c.append([scol(grid_v[k][0], grid_v[k][2]) for k in q])
    b0 = len(mb.verts)
    mb.verts += [Vector(p) * S for p in grid_v]
    for f, cc in zip(grid_f, grid_c):
        mb.faces.append(tuple(b0 + k for k in f))
        mb.cols.append(cc)
    mb.box(x0 - 4, x1 + 4, dpan + 2, 156, z0 - 4, z1 + 4, "screen_edge")
    mb.tilt_x(TILT, TD, TZ)
    made["Screen_Panel"] = mb.build(c_static, m_op)

    mb = MB("Glow_Arrow")
    mb.box(-35, 35, 138, 148, 358, 478, "white")
    mb.yprism([(-76, 476), (76, 476), (0, 546)], 138, 148, "white")
    mb.tilt_x(TILT, TD, TZ)
    made["Glow_Arrow"] = mb.build(c_glow, m_glow, props=glow_props(GREEN, 2.8))

    mb = MB("Screen_Wrench")
    th = math.radians(33)
    uu = Vector((math.cos(th), 0, math.sin(th)))
    ww = Vector((-math.sin(th), 0, math.cos(th)))
    nn = Vector((0, 1, 0))
    c0 = Vector((30, 133 - D_CENTRE, 428))
    mb.obox(c0, (uu, nn, ww), (45, 4, 10), "gold", c=3)                                    # handle
    head = c0 + uu * (45 + 14)
    mb.obox(head, (uu, nn, ww), (15, 4, 25), "gold", c=3)                                  # head
    mb.obox(head + uu * 26 + ww * 16, (uu, nn, ww), (13, 4, 9), "gold", c=3)             # upper jaw
    mb.obox(head + uu * 26 - ww * 16, (uu, nn, ww), (13, 4, 9), "gold", c=3)             # lower jaw
    tail = c0 - uu * (45 + 18)
    mb.obox(tail, (uu, nn, ww), (19, 4, 19), "gold", c=7)                                  # ring end
    mb.obox(tail + nn * -5, (uu, nn, ww), (7, 2, 7), "hole", c=2)
    mb.tilt_x(TILT, TD, TZ)
    made["Screen_Wrench"] = mb.build(c_static, m_op)

    # ---- sign: gold frame +-219 x z 596..727 (front d 124), dark panel; letters 6 x 8 cells of 8 x 9.3 px ------------
    mb = MB("Sign_Frame")
    mb.frame(0, 661.5, 438, 131, 18, 124, 178, "gold", c=3)
    mb.box(-205, 205, 132, 178, 610, 713, "dark")
    made["Sign_Frame"] = mb.build(c_static, m_op)

    pu, pv, gap = 8.0, 9.3, 8.0
    word = "UPGRADE"
    total_w = len(word) * 6 * pu + (len(word) - 1) * gap
    left = -total_w / 2
    for i, ch in enumerate(word):
        mb = MB(f"Glow_Letter{i + 1}_{ch}")
        cx = left + i * (6 * pu + gap) + 3 * pu
        mb.pixels(GLYPHS[ch], {"#": "white"}, cx, 661.5, pu, 118, 132, pv=pv)
        made[mb.name] = mb.build(c_glow, m_glow, props=glow_props(GREEN, 2.4))

    # ---- upper body: shoulders above the emblems, stepped sides and back, roof; crown with gold outlines ---------------
    mb = MB("Body_Upper")
    mb.box(-285, 285, 136, 318, 596, 630, "purple", c=5)          # shoulders above the emblem boxes
    mb.box(-266, 266, 136, 316, 630, 640, "purple", c=4)
    mb.box(-250, 250, 136, 316, 640, 662, "purple", c=4)
    mb.box(-243, 243, 136, 316, 662, 687, "purple", c=4)
    mb.box(-243, 243, 136, 282, 687, 711, "purple", c=4)
    mb.box(-232, 232, 138, 281, 711, 719, "plum", c=3)
    mb.box(-218, 218, 140, 276, 719, 727, "plum", c=3)
    mb.box(-210, 210, 140, 268, 727, 743, "purple", c=3)          # roof above the sign
    steps = [(132, 148, 268, 741, 767), (86, 166, 256, 767, 783), (71, 170, 249, 783, 799), (50, 183, 234, 799, 815),
             (33, 183, 234, 815, 839)]
    for w, da, db, za, zb in steps:
        mb.box(-w, w, da, db, za, zb, "purple", c=3)
        mb.box(-w - 2, w + 2, da - 4, da + 10, zb - 8, zb + 1, "gold", c=2)       # top front edge
        mb.boxm(w - 12, w + 3, da - 4, da + 10, za, zb + 1, "gold", c=2)          # front ends (gold outline)
        mb.boxm(w - 6, w + 3, da + 10, db + 2, zb - 8, zb + 1, "gold", c=2)       # side top edges
    mb.box(-28, 28, 160, 170, 750, 800, "deep", c=3)                               # socket behind the gem
    made["Body_Upper"] = mb.build(c_static, m_op, origin_px=(0, D_CENTRE, 0))

    mb = MB("Glow_Gem")
    mb.box(-18, 18, 154, 162, 756, 793, "white", c=4)
    made["Glow_Gem"] = mb.build(c_glow, m_glow, props=glow_props("3CFF96", 3.0))

    # ---- scale reference: a blocky figure of the project's avatar height (not exported) -------------------------------
    h = AVATAR_HEIGHT
    fig = MB("Scale_Avatar")
    ppx = 1.0 / S
    def fb(x0, x1, y0, y1, z0, z1):
        fig.box(x0 * ppx, x1 * ppx, y0 * ppx + D_CENTRE, y1 * ppx + D_CENTRE, z0 * ppx, z1 * ppx, "mannequin")
    fb(-0.95, -0.1, -0.45, 0.45, 0, 2.9)
    fb(0.1, 0.95, -0.45, 0.45, 0, 2.9)
    fb(-1.0, 1.0, -0.5, 0.5, 2.9, 4.9)
    fb(-1.6, -1.05, -0.4, 0.4, 2.95, 4.85)
    fb(1.05, 1.6, -0.4, 0.4, 2.95, 4.85)
    fb(-0.6, 0.6, -0.6, 0.6, 4.95, h)
    figure = fig.build(c_ref, m_op, origin_px=(0, D_CENTRE, 0))
    figure.location.x = -(319 * S) - 2.2

    # ---- pivot helpers for Roblox (empties at the lever hub and the effect points) ------------------------------------
    for name, (x, d, z) in (("Pivot_Lever", LEVER_PIVOT), ("Fx_Sign", (0, 110, 661)), ("Fx_Screen", (0, 118, 459)),
                            ("Fx_Base", (0, -10, 24)), ("Prompt_Spot", (0, 10, 330))):
        e = bpy.data.objects.new(name, None)
        e.empty_display_type = "ARROWS"
        e.empty_display_size = 0.4
        e.location = Vector((x, d - D_CENTRE, z)) * S
        c_render.objects.link(e)

    return sc, made


def render_setup(sc):
    sc.render.engine = "CYCLES"
    try:
        prefs = bpy.context.preferences.addons["cycles"].preferences
        prefs.compute_device_type = "OPTIX"
        prefs.get_devices()
        for dv in prefs.devices:
            dv.use = True
        sc.cycles.device = "GPU"
    except Exception as e:  # noqa: BLE001
        print("GPU setup failed, CPU render:", e)
    sc.cycles.samples = 96
    sc.cycles.use_denoising = True
    sc.render.film_transparent = True
    sc.view_settings.view_transform = "Standard"
    world = bpy.data.worlds.new("UM_World")
    use_nodes(world)
    bg = world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs["Color"].default_value = (0.05, 0.05, 0.09, 1)
        bg.inputs["Strength"].default_value = 1.0
    sc.world = world
    rc = bpy.data.collections["Render_Setup"]
    for name, loc, energy, size in (("Key", (7, -12, 12), 650, 8), ("Fill", (-10, -8, 7), 260, 8),
                                    ("Front", (0, -15, 5), 320, 10), ("Rim", (4, 10, 12), 300, 5),
                                    ("SideR", (14, 2, 6), 220, 8)):
        ld = bpy.data.lights.new(name, "AREA")
        ld.energy = energy
        ld.size = size
        lo = bpy.data.objects.new(name, ld)
        lo.location = loc
        d = Vector((0, 0, 5)) - Vector(loc)
        lo.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
        rc.objects.link(lo)
    # floor that only catches shadows
    me = bpy.data.meshes.new("ShadowFloor")
    me.from_pydata([(-30, -30, 0), (30, -30, 0), (30, 30, 0), (-30, 30, 0)], [], [(0, 1, 2, 3)])
    fl = bpy.data.objects.new("ShadowFloor", me)
    fl.is_shadow_catcher = True
    rc.objects.link(fl)


if __name__ == "__main__":
    sc, made = build()
    render_setup(sc)
    sc.frame_start, sc.frame_end = 1, 1
    bpy.ops.wm.save_as_mainfile(filepath=OUT_BLEND)
    tris = 0
    for ob in bpy.data.objects:
        if ob.type == "MESH" and ob.name not in ("ShadowFloor", "Scale_Avatar"):
            t = sum(len(pp.vertices) - 2 for pp in ob.data.polygons)
            tris += t
            print(f"  {ob.name:24s} tris {t:6d}  loc {tuple(round(c, 3) for c in ob.location)}")
    print("BUILD_OK", OUT_BLEND, "objects", len(made), "tris", tris)
