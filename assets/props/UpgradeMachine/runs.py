"""Class runs (P purple, G gold, N green, D dark, O other) along lines of the reference and the overlay render.
    uv run --no-project --python 3.12 --with pillow python runs.py <render_dir> <front|side> <col|row> <v> [<v> ...]
front col X : vertical line at X px from the machine centre (the reference is sampled with its per-row drift,
              measured from the left silhouette edges) -> z ranges;  front row Z : horizontal line at height Z -> x;
side col D  : vertical line at depth D -> z ranges;  side row Z : horizontal line at height Z -> d ranges."""
import os, sys
from PIL import Image
from region_diff import cls

HERE = os.path.dirname(os.path.abspath(__file__))
rdir, view, kind = sys.argv[1], sys.argv[2], sys.argv[3]
vals = [float(v) for v in sys.argv[4:]]
sheet = Image.open(os.path.join(HERE, "reference", "three_views.webp")).convert("RGB")
box = (10, 18, 658, 866) if view == "front" else (679, 18, 1050, 866)
x0 = 333.5 - 10 if view == "front" else 683 - 679          # crop x of the machine centre (front) or of d = 0 (side)
ref = sheet.crop(box)
ren = Image.open(os.path.join(rdir, f"ov_{view}.png")).convert("RGBA")
rp, mp = ref.load(), ren.load()
W, H = ref.size
NAMES = "-PGNDO"


def rc(x, y):
    x = int(round(x))
    return cls(rp[x, y]) if 0 <= x < W else 0


def mc(x, y):
    x = int(round(x))
    if not 0 <= x < W:
        return 0
    r, g, b, a = mp[x, y]
    return cls((r, g, b), a)


drift = [0.0] * H
if view == "front":
    raw = []
    for y in range(H):
        rl = next((x for x in range(W) if rc(x, y)), None)
        ml = next((x for x in range(W) if mc(x, y)), None)
        raw.append(rl - ml if rl is not None and ml is not None else None)
    for y in range(H):
        win = [v for v in raw[max(0, y - 6):y + 7] if v is not None]
        drift[y] = sorted(win)[len(win) // 2] if win else 0.0


def runs(seq, coord):
    out, start = [], 0
    for i in range(1, len(seq) + 1):
        if i == len(seq) or seq[i] != seq[start]:
            if seq[start] and i - start >= 3:
                out.append(f"{NAMES[seq[start]]}{coord(start):.0f}-{coord(i - 1):.0f}")
            start = i
    return " ".join(out)


for v in vals:
    if kind == "col":
        xs = x0 + v
        ys = list(range(H))[::-1]                          # bottom to top
        r = [rc(xs + drift[y], y) for y in ys]
        m = [mc(xs, y) for y in ys]
        f = lambda i: 843 - ys[i]
        print(f"{view} col {v:g}\n  ref : {runs(r, f)}\n  mod : {runs(m, f)}")
    else:
        y = int(round(843 - v))
        xs = list(range(W))
        r = [rc(x + drift[y], y) for x in xs]
        m = [mc(x, y) for x in xs]
        f = lambda i: xs[i] - x0
        print(f"{view} row {v:g} (drift {drift[y]:+.0f})\n  ref : {runs(r, f)}\n  mod : {runs(m, f)}")
