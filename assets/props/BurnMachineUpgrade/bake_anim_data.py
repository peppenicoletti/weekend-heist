"""Animation data for BurnMachineUpgrade in B's GltfNodeAnim format (Agent A, 2026-11-14).

    python bake_anim_data.py <BurnMachineUpgrade_import.glb> <out_dir>

Writes Base.luau (Nodes, Meshes) and the clips Idle_1.luau, Burning_1.luau, Jackpot_1.luau. In game they become
ModuleScripts under ReplicatedStorage.Shared.BurnMachineUpgrade.Data and are played by B's BurnMachineAnimator like
the v2 / v3 evolutions.

Units are glTF: studs at the designed size (10.5 tall), +Y up, front +Z, +X towards the lever. Node names mirror the
GLB, plus pivots: Body (squash and stretch above the base), Emblem/SideFlame pivots at the flames' feet, and Att_*
VFX points read by the animator. Keys are sampled at 30 fps and every key that linear interpolation (quaternion
slerp for rotations) reproduces within 2e-4 is dropped, as in B's own bake. Loops end on their first pose.
"""
import json
import math
import os
import struct
import sys

FPS = 30
TOL = 2e-4
glb_path, out_dir = sys.argv[1], sys.argv[2]

# ---------------------------------------------------------------- GLB: node translations and mesh bounds
blob = open(glb_path, "rb").read()
jlen = struct.unpack_from("<I", blob, 12)[0]
gltf = json.loads(blob[20:20 + jlen])
GL = {}
BOUNDS = []
for mi, mesh in enumerate(gltf["meshes"]):
    acc = gltf["accessors"][mesh["primitives"][0]["attributes"]["POSITION"]]
    BOUNDS.append((acc["min"], acc["max"]))
for n in gltf["nodes"]:
    GL[n["name"]] = (n.get("translation", [0.0, 0.0, 0.0]), n["mesh"])
    assert n.get("rotation", [0, 0, 0, 1]) == [0, 0, 0, 1] and "scale" not in n, n["name"]

# ---------------------------------------------------------------- nodes
NODES = []
IDX = {}


def add(name, parent, t, mesh=None):
    NODES.append({"N": name, "P": IDX[parent] if parent else 0, "T": [float(x) for x in t],
                  "R": [0.0, 0.0, 0.0, 1.0], "S": [1.0, 1.0, 1.0], "M": None if mesh is None else mesh + 1})
    IDX[name] = len(NODES)


def sub(a, b):
    return [a[0] - b[0], a[1] - b[1], a[2] - b[2]]


BODY = [0.0, GL["Cabinet_Body"][0][1], 0.0]  # the body stands on the base: squash and stretch from here
add("BurnMachine", None, [0, 0, 0])  # root: the jump node (its height drives the landing effects)
add("Cabinet_Base", "BurnMachine", GL["Cabinet_Base"][0], GL["Cabinet_Base"][1])
add("Body", "BurnMachine", BODY)
for name in ["Cabinet_Body", "Marquee_Letters", "Furnace_Glow"] + ["Furnace_Bar_%d" % i for i in range(1, 8)] + \
        ["Lever", "Reel_1", "Reel_2", "Reel_3", "Button_L", "Button_C", "Button_R"]:
    add(name, "Body", sub(GL[name][0], BODY), GL[name][1])
for name, pivot in [("Emblem_Flame", "Emblem_Pivot"), ("SideFlame_L", "SideFlame_L_Pivot"), ("SideFlame_R", "SideFlame_R_Pivot")]:
    t, m = GL[name]
    foot = BOUNDS[m][0][1]
    add(pivot, "Body", sub([t[0], t[1] + foot, t[2]], BODY))
    add(name, pivot, [0, -foot, 0], m)
BEAM = ["Bulb_Beam_L", "Bulb_Beam_1", "Bulb_Beam_2", "Bulb_Beam_3", "Bulb_Beam_4", "Bulb_Beam_5", "Bulb_Beam_R"]  # left to right from the front
OTHER_BULBS = ["Bulb_Pillar_L1", "Bulb_Pillar_L2", "Bulb_Pillar_R1", "Bulb_Pillar_R2", "Bulb_Ledge_1", "Bulb_Ledge_2", "Bulb_Ledge_3"]
for name in BEAM + OTHER_BULBS:
    add(name, "Body", sub(GL[name][0], BODY), GL[name][1])
# VFX points for the animator (addV3Fx-style: glTF units on the root, front +Z)
for name, pos in [("Att_FurnaceMouth", [0, 2.0, 2.15]), ("Att_CoreCenter", [0, 2.1, 1.2]), ("Att_CrownFlame", [0, 10.45, 0.62]),
                  ("Att_CoinSpawn", [0, 8.2, 2.0]), ("Att_BaseCenter", [0, 1.1, 2.75]), ("Att_ReelCenter", [0, 5.14, 1.5])]:
    add(name, "BurnMachine", pos)
REST = {n["N"]: n for n in NODES}

# ---------------------------------------------------------------- curve helpers


def smooth(u):
    u = min(1.0, max(0.0, u))
    return u * u * (3 - 2 * u)


def keyed(keys, t, ease=smooth):
    """keys: [(time, value)], eased between neighbours, held outside."""
    if t <= keys[0][0]:
        return keys[0][1]
    for (ta, va), (tb, vb) in zip(keys, keys[1:]):
        if t <= tb:
            f = ease((t - ta) / (tb - ta)) if tb > ta else 1.0
            return va + (vb - va) * f
    return keys[-1][1]


def bump(t, centre, width):
    """raised cosine, 1 at centre, 0 beyond +-width/2"""
    d = abs(t - centre) / (width / 2)
    return 0.5 * (1 + math.cos(math.pi * d)) if d < 1 else 0.0


def qx(deg):
    a = math.radians(deg) / 2
    return [math.sin(a), 0.0, 0.0, math.cos(a)]


def wave(t, cycles, dur, phase=0.0):
    return math.sin(2 * math.pi * cycles * t / dur + phase)


def flicker(t, dur, seed, amp):
    """flame flicker that loops over dur: a few sines with whole cycles per loop"""
    c = [3, 7, 12] if seed % 2 == 0 else [4, 9, 14]
    return amp * (0.6 * wave(t, c[0], dur, 1.3 * seed) + 0.3 * wave(t, c[1], dur, 0.7 + seed) + 0.15 * wave(t, c[2], dur, 2.1 * seed))


def reel_angle(t, start, stop, turns):
    """spins up from rest at start, settles at stop on a whole number of turns with a small clunk"""
    total = 360.0 * turns
    if t <= start:
        return 0.0
    if t < stop:
        u = (t - start) / (stop - start)
        return total * (u - math.sin(2 * math.pi * u) / (2 * math.pi))
    d = t - stop
    if d < 0.3:
        return total + 7.0 * math.sin(2 * math.pi * d / 0.3) * math.exp(-d * 9)
    return total


# ---------------------------------------------------------------- clips: name -> {node: {"T"/"R"/"S": fn(t)}}


def scale_y(fy, width_axis="x", k=0.5):
    """flame / bar stretch: taller is thinner along its width axis"""
    def f(t):
        y = fy(t)
        w = 1 - k * (y - 1)
        return [w, y, 1.0] if width_axis == "x" else [1.0, y, w]
    return f


def uniform(fs):
    return lambda t: [fs(t)] * 3


def offset_T(name, fn):
    base = REST[name]["T"]
    return lambda t: [base[0] + fn(t)[0], base[1] + fn(t)[1], base[2] + fn(t)[2]]


def idle_clip():
    D = 3.2
    tr = {}
    tr["Body"] = {"S": lambda t: [1 - 0.004 * wave(t, 2, D), 1 + 0.008 * wave(t, 2, D), 1 - 0.004 * wave(t, 2, D)]}
    for i, name in enumerate(BEAM + OTHER_BULBS):
        ph = 0.0 if i % 2 == 0 else math.pi
        tr[name] = {"S": uniform(lambda t, ph=ph: 1 + 0.09 * (1 + wave(t, 4, D, ph)))}
    tr["Emblem_Pivot"] = {"S": scale_y(lambda t: 1 + flicker(t, D, 1, 0.07), "x")}
    tr["SideFlame_L_Pivot"] = {"S": scale_y(lambda t: 1 + flicker(t, D, 2, 0.06), "z")}
    tr["SideFlame_R_Pivot"] = {"S": scale_y(lambda t: 1 + flicker(t, D, 3, 0.06), "z")}
    for i in range(1, 8):
        tr["Furnace_Bar_%d" % i] = {"S": scale_y(lambda t, i=i: 1 + flicker(t, D, 3 + i, 0.08), "x", 0.3)}
    return D, tr


def burning_clip():
    D = 4.0
    tr = {}
    # one slot spin per lap: pull the lever, hit the buttons, spin the reels, stop them one by one on a flame
    tr["Lever"] = {"R": lambda t: qx(keyed([(0, 0), (0.22, 40), (0.38, 40), (0.8, -6), (1.05, 0)], t))}
    for j, name in enumerate(["Button_L", "Button_C", "Button_R"]):
        def press(t, j=j):
            return [0.0, -0.06 * (bump(t, 0.12 + 0.09 * j, 0.18) + bump(t, 2.12 + 0.09 * j, 0.18)), 0.0]
        tr[name] = {"T": offset_T(name, press)}
    for j in range(3):
        tr["Reel_%d" % (j + 1)] = {"R": lambda t, j=j: qx(reel_angle(t, 0.3 + 0.07 * j, 2.7 + 0.3 * j, 6 + j))}
    # the cabinet throbs (4 Hz) and bobs while it burns; the base stays on the floor
    tr["Body"] = {
        "S": lambda t: [1 - 0.0125 * wave(t, 16, D), 1 + 0.025 * wave(t, 16, D), 1 - 0.0125 * wave(t, 16, D)],
        "T": lambda t: [0.0, BODY[1] + 0.03 * (0.5 - 0.5 * math.cos(2 * math.pi * 16 * t / D)), 0.0],
    }
    # bulb chase along the beam, the other bulbs blink in pairs
    step = D / 28
    for k, name in enumerate(BEAM):
        def chase(t, k=k):
            v = 0.0
            for s in range(-1, 29):
                if s % 7 == k:
                    v = max(v, bump(t, s * step + step / 2, step * 2))
            return 1 + 0.35 * v
        tr[name] = {"S": uniform(chase)}
    for i, name in enumerate(OTHER_BULBS):
        ph = 0.0 if i % 2 == 0 else math.pi
        tr[name] = {"S": uniform(lambda t, ph=ph: 1 + 0.12 * (1 + wave(t, 16, D, ph)))}
    # roaring fire: flames and furnace bars flicker hard
    tr["Emblem_Pivot"] = {"S": scale_y(lambda t: 1.08 + flicker(t, D, 5, 0.16), "x", 0.45)}
    tr["SideFlame_L_Pivot"] = {"S": scale_y(lambda t: 1.06 + flicker(t, D, 6, 0.14), "z", 0.45)}
    tr["SideFlame_R_Pivot"] = {"S": scale_y(lambda t: 1.06 + flicker(t, D, 7, 0.14), "z", 0.45)}
    for i in range(1, 8):
        tr["Furnace_Bar_%d" % i] = {"S": scale_y(lambda t, i=i: 1.06 + flicker(t, D, 8 + i, 0.2), "x", 0.3)}
    tr["Marquee_Letters"] = {"S": uniform(lambda t: 1 + 0.02 * wave(t, 8, D))}
    tr["Furnace_Glow"] = {"S": uniform(lambda t: 1 + 0.03 * wave(t, 16, D, 0.5))}
    return D, tr


def jackpot_clip():
    D = 2.6
    tr = {}
    # crouch, jump (takes off at 0.30 s, peak 1.1 at 0.62 s, lands at 0.90 s), a small second hop, settle
    def jump_y(t):  # ballistic arcs
        if 0.3 <= t <= 0.62:
            return 1.1 * (1 - ((0.62 - t) / 0.32) ** 2)
        if 0.62 < t <= 0.9:
            return 1.1 * (1 - ((t - 0.62) / 0.28) ** 2)
        if 1.3 <= t <= 1.62:
            u = (t - 1.3) / 0.32
            return 0.18 * 4 * u * (1 - u)
        return 0.0
    tr["BurnMachine"] = {"T": lambda t: [0.0, max(0.0, jump_y(t)), 0.0]}
    sy = [(0, 1), (0.3, 0.85), (0.42, 1.14), (0.75, 1.0), (0.86, 1.05), (0.98, 0.82), (1.22, 1.06), (1.38, 0.98), (1.48, 1.04), (1.66, 0.93),
          (1.85, 1.02), (2.1, 1.0), (D, 1.0)]
    tr["Body"] = {"S": lambda t: [1 - 0.5 * (keyed(sy, t) - 1), keyed(sy, t), 1 - 0.5 * (keyed(sy, t) - 1)]}
    tr["Lever"] = {"R": lambda t: qx(keyed([(0, 0), (0.15, 45), (0.4, 45), (0.8, -8), (1.0, 0)], t))}
    for j, name in enumerate(["Button_L", "Button_C", "Button_R"]):
        tr[name] = {"T": offset_T(name, lambda t, j=j: [0.0, -0.06 * bump(t, 0.1 + 0.05 * j, 0.2), 0.0])}
    for j in range(3):
        tr["Reel_%d" % (j + 1)] = {"R": lambda t, j=j: qx(reel_angle(t, 0.0, 1.45 + 0.15 * j, 4 + j))}

    def flash(t):
        return 1 + 0.5 * max(bump(t, 0.92, 0.22), bump(t, 1.17, 0.22), bump(t, 1.42, 0.22))
    for name in BEAM + OTHER_BULBS:
        tr[name] = {"S": uniform(flash)}
    flare = [(0, 1), (0.8, 1), (0.95, 1.65), (1.3, 1.25), (1.9, 1.0), (D, 1.0)]
    tr["Emblem_Pivot"] = {"S": lambda t: [1 + 0.45 * (keyed(flare, t) - 1), keyed(flare, t) + flicker(t, D, 4, 0.05) * (keyed(flare, t) - 1), 1.0]}
    side = [(0, 1), (0.8, 1), (0.95, 1.45), (1.3, 1.15), (1.8, 1.0), (D, 1.0)]
    tr["SideFlame_L_Pivot"] = {"S": lambda t: [1.0, keyed(side, t), 1 + 0.4 * (keyed(side, t) - 1)]}
    tr["SideFlame_R_Pivot"] = {"S": lambda t: [1.0, keyed(side, t), 1 + 0.4 * (keyed(side, t) - 1)]}
    bars = [(0, 1), (0.8, 1), (0.95, 1.5), (1.3, 1.2), (1.8, 1.0), (D, 1.0)]
    for i in range(1, 8):
        tr["Furnace_Bar_%d" % i] = {"S": lambda t, i=i: [1.0, keyed(bars, t) + flicker(t, D, i, 0.12) * (keyed(bars, t) - 1), 1.0]}
    pop = [(0, 1), (0.85, 1), (0.97, 1.16), (1.35, 1.0), (D, 1.0)]
    tr["Marquee_Letters"] = {"S": uniform(lambda t: keyed(pop, t))}
    return D, tr


# ---------------------------------------------------------------- sampling + key reduction


def qdot(a, b):
    return sum(x * y for x, y in zip(a, b))


def slerp(a, b, f):
    d = qdot(a, b)
    if d < 0:
        b, d = [-x for x in b], -d
    if d > 0.9995:
        r = [x + (y - x) * f for x, y in zip(a, b)]
    else:
        th = math.acos(min(1.0, d))
        s = math.sin(th)
        wa, wb = math.sin((1 - f) * th) / s, math.sin(f * th) / s
        r = [x * wa + y * wb for x, y in zip(a, b)]
    n = math.sqrt(sum(x * x for x in r))
    return [x / n for x in r]


def reduce_keys(ts, vs, rot):
    keep = [0]
    a = 0
    j = 2
    while j < len(ts):
        ok = True
        if rot and qdot(vs[a], vs[j]) < math.cos(math.radians(40)):  # never let slerp take a short cut on fast spins
            ok = False
        for k in range(a + 1, j):
            if not ok:
                break
            f = (ts[k] - ts[a]) / (ts[j] - ts[a])
            if rot:
                p = slerp(vs[a], vs[j], f)
                if qdot(p, vs[k]) < 0:
                    p = [-x for x in p]
                err = max(abs(x - y) for x, y in zip(p, vs[k]))
            else:
                err = max(abs(vs[a][c] + (vs[j][c] - vs[a][c]) * f - vs[k][c]) for c in range(len(vs[k])))
            if err > TOL:
                ok = False
        if not ok:
            keep.append(j - 1)
            a = j - 1
        j += 1
    keep.append(len(ts) - 1)
    return [ts[i] for i in keep], [vs[i] for i in keep]


def bake(dur, tracks):
    n = int(round(dur * FPS))
    ts = [round(i / FPS, 5) for i in range(n + 1)]
    ts[-1] = dur
    out = {}
    nkeys = 0
    for name, chans in tracks.items():
        ni = IDX[name]
        out[ni] = {}
        for ch, fn in chans.items():
            vs = [list(fn(t)) for t in ts]
            if ch == "R":  # keep the quaternion sign continuous
                for i in range(1, len(vs)):
                    if qdot(vs[i - 1], vs[i]) < 0:
                        vs[i] = [-x for x in vs[i]]
            kt, kv = reduce_keys(ts, vs, ch == "R")
            out[ni][ch] = (kt, kv)
            nkeys += len(kt)
    return out, nkeys


# ---------------------------------------------------------------- Luau output


def num(x):
    s = ("%.5f" % x).rstrip("0").rstrip(".")
    return "0" if s in ("-0", "") else s


def lua_list(v):
    return "{" + ",".join(num(x) for x in v) + "}"


HEADER = "-- generated by assets/props/BurnMachineUpgrade/bake_anim_data.py (Agent A, 2026-11-14); do not edit by hand\n"


def write_base():
    parts = []
    for n in NODES:
        s = "{N=%s,P=%d,T=%s,R=%s,S=%s" % (json.dumps(n["N"]), n["P"], lua_list(n["T"]), lua_list(n["R"]), lua_list(n["S"]))
        if n["M"]:
            s += ",M=%d" % n["M"]
        parts.append(s + "}")
    meshes = []
    for lo, hi in BOUNDS:
        c = [(a + b) / 2 for a, b in zip(lo, hi)]
        z = [b - a for a, b in zip(lo, hi)]
        meshes.append("{C=%s,Z=%s}" % (lua_list(c), lua_list(z)))
    src = HEADER + "return {Nodes={\n" + ",\n".join(parts) + "},\nMeshes={\n" + ",\n".join(meshes) + "}}\n"
    open(os.path.join(out_dir, "Base.luau"), "w").write(src)
    return len(src)


def write_clip(fname, dur, baked):
    tr = []
    for ni in sorted(baked):
        chans = []
        for ch, (kt, kv) in baked[ni].items():
            flat = [x for v in kv for x in v]
            chans.append("%s={t=%s,v=%s}" % (ch, lua_list(kt), lua_list(flat)))
        tr.append("[%d]={%s}" % (ni, ",".join(chans)))
    src = HEADER + "return {Duration=%s,Tracks={\n%s}}\n" % (num(dur), ",\n".join(tr))
    open(os.path.join(out_dir, fname), "w").write(src)
    return len(src)


os.makedirs(out_dir, exist_ok=True)
print("nodes", len(NODES), "meshes", len(BOUNDS), "Base chars", write_base())
for fname, clip in [("Idle_1.luau", idle_clip), ("Burning_1.luau", burning_clip), ("Jackpot_1.luau", jackpot_clip)]:
    dur, tracks = clip()
    baked, nkeys = bake(dur, tracks)
    print(fname, "dur", dur, "tracks", len(baked), "keys", nkeys, "chars", write_clip(fname, dur, baked))
