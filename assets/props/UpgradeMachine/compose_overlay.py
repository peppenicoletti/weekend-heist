"""Overlay check (Agent A, 2026-11-14): reference | render | render silhouette outline on the reference | 50% blend.
    uv run --no-project --python 3.12 --with pillow python compose_overlay.py <render_dir> <out.png> [tag]
Both images share the sheet's pixel scale (render_overlay.py), so every offset is a real modelling offset."""
import os, sys
from PIL import Image, ImageChops, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
rdir = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "review")
out = sys.argv[2] if len(sys.argv) > 2 else os.path.join(HERE, "review", "overlay.png")
NAVY = (13, 15, 42)
sheet = Image.open(os.path.join(HERE, "reference", "three_views.webp")).convert("RGB")
rows = []
for name, box in (("front", (10, 18, 658, 866)), ("side", (679, 18, 1050, 866))):
    ref = sheet.crop(box)
    ren = Image.open(os.path.join(rdir, f"ov_{name}.png")).convert("RGBA")
    flat = Image.alpha_composite(Image.new("RGBA", ren.size, NAVY + (255,)), ren).convert("RGB")
    alpha = ren.split()[3].point(lambda v: 255 if v > 100 else 0)
    edge = alpha.filter(ImageFilter.FIND_EDGES).filter(ImageFilter.MaxFilter(3))
    outline = ref.copy()
    outline.paste((0, 255, 255), mask=edge)
    blend = Image.blend(ref, flat, 0.5)
    tiles = [ref, flat, outline, blend]
    row = Image.new("RGB", (sum(t.width for t in tiles) + 30, ref.height), (30, 30, 40))
    x = 0
    for t in tiles:
        row.paste(t, (x, 0))
        x += t.width + 10
    rows.append(row)
W = max(r.width for r in rows)
canvas = Image.new("RGB", (W, sum(r.height for r in rows) + 10), (30, 30, 40))
y = 0
for r in rows:
    canvas.paste(r, (0, y))
    y += r.height + 10
canvas.save(out)
print("OVERLAY", out, canvas.size)
