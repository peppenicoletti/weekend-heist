"""Row-by-row silhouette difference between the reference views and the overlay renders (Agent A, 2026-11-14).
    uv run --no-project --python 3.12 --with pillow python silhouette_diff.py [render_dir]
Prints, every 8 px of height, the reference's left/right edge and the render's (sheet px; z = 861 - sheet y), and the
offsets (render - reference). Front: x relative to the machine centre; side: d from the plinth front."""
import os, sys
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
rdir = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "review")
sheet = Image.open(os.path.join(HERE, "reference", "three_views.webp")).convert("RGB")
BG = (13, 15, 42)


def fg(p):
    return sum(abs(a - b) for a, b in zip(p, BG)) > 38


for name, box, x0 in (("front", (10, 18, 658, 866), 333.5 - 10), ("side", (679, 18, 1050, 866), 683 - 679)):
    ref = sheet.crop(box)
    ren = Image.open(os.path.join(rdir, f"ov_{name}.png")).convert("RGBA")
    a = ren.split()[3]
    print(f"== {name}: z | ref L..R | model L..R | dL dR")
    for y in range(8, ref.height - 4, 8):
        rx = [x for x in range(ref.width) if fg(ref.getpixel((x, y)))]
        mx = [x for x in range(ren.width) if a.getpixel((x, y)) > 100]
        z = 861 - (y + 18)
        if not rx and not mx:
            continue
        rl = (min(rx) - x0) if rx else None
        rr = (max(rx) - x0) if rx else None
        ml = (min(mx) - x0) if mx else None
        mr = (max(mx) - x0) if mx else None
        dl = (ml - rl) if rl is not None and ml is not None else None
        dr = (mr - rr) if rr is not None and mr is not None else None
        flag = " <<" if (dl is not None and abs(dl) > 10) or (dr is not None and abs(dr) > 10) else ""
        print(f"{z:4d} | {rl}..{rr} | {ml}..{mr} | {dl} {dr}{flag}")
