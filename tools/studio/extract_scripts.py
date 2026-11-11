"""Extract every script from a binary Studio place (.rbxl) into text files.

Usage (uv, no install needed):
  uv run --no-project --python 3.12 --with zstandard --with lz4 python tools/studio/extract_scripts.py <place.rbxl> <outDir>

Writes <outDir>/<Service>/<Path>/<Name>.server.luau | .client.luau | .luau (modules) plus _manifest.tsv.
The out dir is cleared first, so scripts deleted in Studio disappear from the repo too.
"""
import os, shutil, struct, sys
import lz4.block, zstandard

SCRIPT_CLASSES = {"Script", "LocalScript", "ModuleScript"}
RUNCONTEXT_CLIENT = 2  # Enum.RunContext.Client


def deinterleave(buf, count, width):
    return [bytes(buf[i + j * count] for j in range(width)) for i in range(count)]


def read_i32_refs(buf, count):
    out, acc = [], 0
    for b in deinterleave(buf, count, 4):
        u = int.from_bytes(b, "big")
        v = (u >> 1) ^ -(u & 1)
        acc += v
        out.append(acc)
    return out


def read_u32_interleaved(buf, count):
    return [int.from_bytes(b, "big") for b in deinterleave(buf, count, 4)]


def chunks(data):
    if data[:8] != b"<roblox!":
        sys.exit("not a binary place file (.rbxl)")
    pos = 32  # magic(8) + signature(6) + version(2) + classes(4) + instances(4) + reserved(8)
    while pos < len(data):
        name = data[pos:pos + 4]
        clen, ulen, _ = struct.unpack_from("<III", data, pos + 4)
        pos += 16
        if clen == 0:
            body = data[pos:pos + ulen]; pos += ulen
        else:
            raw = data[pos:pos + clen]; pos += clen
            if raw[:4] == b"\x28\xb5\x2f\xfd":
                body = zstandard.ZstdDecompressor().decompress(raw, max_output_size=ulen)
            else:
                body = lz4.block.decompress(raw, uncompressed_size=ulen)
        yield name, body
        if name == b"END\x00":
            break


def read_string(body, pos):
    (n,) = struct.unpack_from("<I", body, pos)
    return body[pos + 4:pos + 4 + n], pos + 4 + n


def main(place, out_dir):
    data = open(place, "rb").read()
    classes = {}      # class id -> (class name, [referents])
    inst_class = {}   # referent -> class name
    names, sources, runctx, parent = {}, {}, {}, {}
    for name, body in chunks(data):
        if name == b"INST":
            cid, = struct.unpack_from("<I", body, 0)
            cname, p = read_string(body, 4)
            p += 1  # object format
            count, = struct.unpack_from("<I", body, p); p += 4
            refs = read_i32_refs(body[p:p + 4 * count], count)
            classes[cid] = (cname.decode(), refs)
            for r in refs:
                inst_class[r] = cname.decode()
        elif name == b"PROP":
            cid, = struct.unpack_from("<I", body, 0)
            pname, p = read_string(body, 4)
            ptype = body[p]; p += 1
            cname, refs = classes[cid]
            pname = pname.decode()
            if pname in ("Name", "Source") and ptype == 0x01:
                target = names if pname == "Name" else sources
                for r in refs:
                    s, p = read_string(body, p)
                    target[r] = s
            elif pname == "RunContext" and ptype == 0x12:
                for r, v in zip(refs, read_u32_interleaved(body[p:p + 4 * len(refs)], len(refs))):
                    runctx[r] = v
        elif name == b"PRNT":
            count, = struct.unpack_from("<I", body, 1)
            kids = read_i32_refs(body[5:5 + 4 * count], count)
            pars = read_i32_refs(body[5 + 4 * count:5 + 8 * count], count)
            parent.update(zip(kids, pars))

    def safe(s):
        return "".join("_" if c in '<>:"/\\|?*' else c for c in s)

    def path_of(r):
        parts = []
        while r is not None and r != -1:
            parts.append(names.get(r, b"").decode("utf-8", "replace") or inst_class.get(r, "?"))
            r = parent.get(r)
        return list(reversed(parts))

    if os.path.isdir(out_dir):
        shutil.rmtree(out_dir)
    os.makedirs(out_dir)
    rows, seen = [], {}
    for r, cname in sorted(inst_class.items()):
        if cname not in SCRIPT_CLASSES:
            continue
        parts = path_of(r)
        if cname == "ModuleScript":
            suffix = ".luau"
        elif cname == "LocalScript" or runctx.get(r) == RUNCONTEXT_CLIENT:
            suffix = ".client.luau"
        else:
            suffix = ".server.luau"
        base = "/".join(safe(x) for x in parts)
        rel = base + suffix
        if rel in seen:
            seen[rel] += 1
            rel = f"{base}~{seen[rel]}{suffix}"
        else:
            seen[rel] = 1
        dest = os.path.join(out_dir, rel)
        os.makedirs(os.path.dirname(dest), exist_ok=True)
        src = sources.get(r, b"").replace(b"\r\n", b"\n")
        with open(dest, "wb") as fh:
            fh.write(src)
        rows.append((cname, ".".join(parts), rel, len(src)))
    rows.sort(key=lambda x: x[2])
    with open(os.path.join(out_dir, "_manifest.tsv"), "w", encoding="utf-8", newline="\n") as fh:
        fh.write("class\tinstance\tfile\tbytes\n")
        for row in rows:
            fh.write("\t".join(map(str, row)) + "\n")
    print(f"{len(rows)} scripts, {sum(r[3] for r in rows)} bytes -> {out_dir}")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
