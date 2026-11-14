"""Review sheet: the reference views next to the renders, on the sheet's navy, with a soft bloom on the glow.
Agent A, 2026-11-14.
    uv run --no-project --python 3.12 --with pillow python compose_sheet.py <render_dir> <out.png> [prefix]
"""
import os, sys
from PIL import Image, ImageFilter, ImageChops

HERE = os.path.dirname(os.path.abspath(__file__))
NAVY = (13, 15, 42)


def bloom(img):
    """green/gold highlights blurred and screened back on"""
    rgb = img.convert("RGB")
    lum = rgb.convert("L").point(lambda v: 255 if v > 200 else 0)
    glow = Image.composite(rgb, Image.new("RGB", rgb.size, (0, 0, 0)), lum).filter(ImageFilter.GaussianBlur(9))
    return ImageChops.screen(rgb, glow)


def on_navy(path, height):
    im = Image.open(path).convert("RGBA")
    bg = Image.new("RGBA", im.size, NAVY + (255,))
    flat = Image.alpha_composite(bg, im)
    flat = bloom(flat)
    w = round(flat.width * height / flat.height)
    return flat.resize((w, height), Image.LANCZOS)


def main():
    rdir = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "review")
    out = sys.argv[2] if len(sys.argv) > 2 else os.path.join(HERE, "review", "compare_sheet.png")
    prefix = sys.argv[3] if len(sys.argv) > 3 else "view"
    sheet = Image.open(os.path.join(HERE, "reference", "three_views.webp")).convert("RGB")
    ref = {"front": sheet.crop((10, 18, 658, 866)), "side": sheet.crop((679, 18, 1050, 866)),
           "threequarter": sheet.crop((1071, 17, 1669, 878))}
    H = 560
    tiles = []
    for name in ("front", "side", "threequarter"):
        r = ref[name]
        r = r.resize((round(r.width * H / r.height), H), Image.LANCZOS)
        m = on_navy(os.path.join(rdir, f"{prefix}_{name}.png"), H)
        tiles.append((r, m))
    W = sum(r.width + m.width + 30 for r, m in tiles) + 20
    canvas = Image.new("RGB", (W, H + 40), NAVY)
    x = 10
    for r, m in tiles:
        canvas.paste(r, (x, 20)); x += r.width + 6
        canvas.paste(m, (x, 20)); x += m.width + 24
    canvas.save(out)
    print("SHEET", out, canvas.size)


if __name__ == "__main__":
    main()
