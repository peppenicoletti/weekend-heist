"""Measures the user's UPGRADE machine reference sheet (Agent A, 2026-11-14).

    uv run --no-project --python 3.12 --with pillow python analyse_reference.py

Writes enlarged crops of the front and side views to review/ and prints, for each view, the silhouette (left and
right edge of the non-background pixels) every few rows, so the voxel steps can be laid out in sheet pixels.
"""
import os
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
REV = os.path.join(HERE, "review")
os.makedirs(REV, exist_ok=True)

sheet = Image.open(os.path.join(HERE, "reference", "three_views.webp")).convert("RGB")
W, H = sheet.size
print("sheet", W, H)
bg = sheet.getpixel((5, 5))
print("background", bg)


def is_fg(p, tol=38):
    return sum(abs(a - b) for a, b in zip(p, bg)) > tol


def columns_with_fg(y0, y1):
    cols = []
    for x in range(W):
        n = 0
        for y in range(y0, y1, 3):
            if is_fg(sheet.getpixel((x, y))):
                n += 1
        cols.append(n)
    return cols


# split the sheet into the three views by empty columns (rows 30..860 hold the models, the labels sit below)
cols = columns_with_fg(30, 860)
spans, inside, start = [], False, 0
for x, n in enumerate(cols):
    if n > 2 and not inside:
        inside, start = True, x
    elif n <= 2 and inside:
        inside = False
        if x - start > 40:
            spans.append((start, x))
if inside:
    spans.append((start, W))
print("view spans (x)", spans)

for name, (x0, x1) in zip(("front", "side", "threequarter"), spans):
    # vertical extent
    ys = [y for y in range(0, 880) if any(is_fg(sheet.getpixel((x, y))) for x in range(x0, x1, 2))]
    y0, y1 = min(ys), max(ys)
    print(f"{name}: x {x0}..{x1} (w {x1 - x0}), y {y0}..{y1} (h {y1 - y0})")
    crop = sheet.crop((x0 - 4, y0 - 4, x1 + 4, y1 + 4))
    crop.resize((crop.width * 2, crop.height * 2), Image.NEAREST).save(os.path.join(REV, f"ref_{name}_x2.png"))
    if name in ("front", "side"):
        print("  row: left..right (silhouette)")
        for y in range(y0, y1 + 1, 10):
            xs = [x for x in range(x0, x1) if is_fg(sheet.getpixel((x, y)))]
            if xs:
                print(f"  {y}: {min(xs)}..{max(xs)}  (w {max(xs) - min(xs)})")
