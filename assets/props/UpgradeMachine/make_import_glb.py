"""Import copy of a GLB for Roblox Studio's 3D Importer (Agent A, 2026-11-14; first written for BurnMachineUpgrade).

The importer reuses an earlier upload whenever two meshes have the same geometry, ignoring vertex colours and
uniform scale. The bulbs, buttons, reels and furnace bars share shapes, so a reused mesh could carry the wrong
colours. Each mesh gets one vertex moved by a different, invisible amount (at most 0.002 studs, towards the mesh
centre) so every upload is unique. The bounds are recomputed, and the animation data is baked from this copy.

    python make_import_glb.py <in.glb> <out.glb>
"""
import json
import struct
import sys

src, dst = sys.argv[1], sys.argv[2]
blob = open(src, "rb").read()
magic, version, total = struct.unpack_from("<III", blob, 0)
assert magic == 0x46546C67, "not a GLB"
off = 12
chunks = []
while off < total:
    length, ctype = struct.unpack_from("<II", blob, off)
    chunks.append([ctype, bytearray(blob[off + 8: off + 8 + length])])
    off += 8 + length
gltf = json.loads(chunks[0][1].decode("utf-8"))
binc = next(c for c in chunks if c[0] == 0x004E4942)[1]

for mi, mesh in enumerate(gltf["meshes"]):
    for prim in mesh["primitives"]:
        acc = gltf["accessors"][prim["attributes"]["POSITION"]]
        view = gltf["bufferViews"][acc["bufferView"]]
        base = view.get("byteOffset", 0) + acc.get("byteOffset", 0)
        stride = view.get("byteStride", 12)
        n = acc["count"]
        pts = [list(struct.unpack_from("<fff", binc, base + i * stride)) for i in range(n)]
        lo = [min(p[k] for p in pts) for k in range(3)]
        hi = [max(p[k] for p in pts) for k in range(3)]
        centre = [(lo[k] + hi[k]) / 2 for k in range(3)]
        # move vertex 0 towards the centre by a mesh-specific amount: stays inside the bounds, geometry unique
        p0 = pts[0]
        d = [centre[k] - p0[k] for k in range(3)]
        dl = max(1e-9, sum(x * x for x in d) ** 0.5)
        step = min(0.00005 * (mi + 1), 0.25 * dl)
        pts[0] = [p0[k] + d[k] / dl * step for k in range(3)]
        struct.pack_into("<fff", binc, base, *pts[0])
        acc["min"] = [min(p[k] for p in pts) for k in range(3)]
        acc["max"] = [max(p[k] for p in pts) for k in range(3)]

js = json.dumps(gltf, separators=(",", ":")).encode("utf-8")
js += b" " * ((4 - len(js) % 4) % 4)
chunks[0][1] = bytearray(js)
out = bytearray()
for ctype, data in chunks:
    out += struct.pack("<II", len(data), ctype) + data
open(dst, "wb").write(struct.pack("<III", 0x46546C67, 2, 12 + len(out)) + out)
print("IMPORT_GLB_OK", dst, len(gltf["meshes"]), "meshes")
