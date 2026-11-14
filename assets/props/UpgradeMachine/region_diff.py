"""Colour-region comparison between the reference views and the overlay renders (Agent A, 2026-11-14).
    uv run --no-project --python 3.12 --with pillow python region_diff.py [render_dir] [out.png]
Every pixel is classed as background / purple / gold / green / dark / other by hue, so lighting differences drop out
and only shape and placement differences remain. Output: per view, reference classes | model classes | mismatch
(mismatching pixels in the reference's class colour, matching ones dimmed)."""
import colorsys, os, sys
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
sheet = Image.open(os.path.join(HERE, "reference", "three_views.webp")).convert("RGB")
COL = {0: (13, 15, 42), 1: (130, 40, 205), 2: (245, 190, 40), 3: (40, 235, 95), 4: (55, 55, 70), 5: (255, 255, 255)}


def cls(p, bg_alpha=None):
    r, g, b = p
    if bg_alpha is not None:
        if bg_alpha < 128:
            return 0
    elif abs(r - 13) + abs(g - 15) + abs(b - 42) < 24 and b > r + 14:
        return 0
    h, s, v = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)
    h *= 360
    if 75 <= h <= 175 and s > 0.3 and v > 0.25:
        return 3
    if 20 <= h <= 66 and ((s > 0.35 and v > 0.3) or (s > 0.2 and v > 0.6)):
        return 2
    if v < 0.24:
        return 4
    if 245 <= h <= 335 and s > 0.25:
        return 1
    return 5


def classes(img, alpha=None):
    w, h = img.size
    px = img.load()
    ap = alpha.load() if alpha else None
    return [[cls(px[x, y], ap[x, y] if ap else None) for x in range(w)] for y in range(h)]


def main():
    rdir = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "review")
    out = sys.argv[2] if len(sys.argv) > 2 else os.path.join(rdir, "regions.png")
    rows = []
    stats = []
    for name, box in (("front", (10, 18, 658, 866)), ("side", (679, 18, 1050, 866))):
        ref = sheet.crop(box)
        ren = Image.open(os.path.join(rdir, f"ov_{name}.png")).convert("RGBA")
        rc = classes(ref)
        mc = classes(ren.convert("RGB"), ren.split()[3])
        w, h = ref.size
        a, b, c = (Image.new("RGB", (w, h)) for _ in range(3))
        pa, pb, pc = a.load(), b.load(), c.load()
        bad = tot = 0
        for y in range(h):
            for x in range(w):
                r_, m_ = rc[y][x], mc[y][x]
                pa[x, y], pb[x, y] = COL[r_], COL[m_]
                if r_ == 0 and m_ == 0:
                    pc[x, y] = COL[0]
                    continue
                tot += 1
                if r_ == m_:
                    pc[x, y] = tuple(int(v * 0.3) for v in COL[r_])
                else:
                    bad += 1
                    pc[x, y] = COL[r_] if r_ else (255, 0, 0)
        stats.append(f"{name}: {100 * bad / tot:.1f}% of {tot} px mismatch")
        row = Image.new("RGB", (3 * w + 20, h), (30, 30, 40))
        for i, t in enumerate((a, b, c)):
            row.paste(t, (i * (w + 10), 0))
        rows.append(row)
    W = max(r.width for r in rows)
    canvas = Image.new("RGB", (W, sum(r.height for r in rows) + 10), (30, 30, 40))
    y = 0
    for r in rows:
        canvas.paste(r, (0, y))
        y += r.height + 10
    canvas.save(out)
    print("REGIONS", out, " | ".join(stats))


if __name__ == "__main__":
    main()
