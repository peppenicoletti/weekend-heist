"""Six-view sheet in the reference's layout, plus a reference-vs-model comparison (Agent A, 2026-11-14).
    uv run --no-project --python 3.12 --with pillow python compose_sheet.py <views_dir> <out_png> [reference_sheet]"""
import os, sys
from PIL import Image, ImageDraw, ImageFont, ImageFilter, ImageChops

ORDER = [("front", "FRONT"), ("three_quarter", "FRONT THREE-QUARTER"), ("right", "RIGHT SIDE"),
         ("back", "BACK"), ("left", "LEFT SIDE"), ("top", "TOP")]
P = 512
BG = (214, 204, 202)


def bloom(img, radius=7, strength=0.55):
    """soft glow around warm, very bright pixels (the lit bulbs, flames and fire), like the reference's halos;
    white reels and the gold trim are not bright or warm enough to bloom"""
    rgb = img.convert("RGB")
    r, g, b = rgb.split()
    luma = rgb.convert("L")
    mask = Image.eval(luma, lambda v: 255 if v > 232 else 0)
    warm = Image.eval(b, lambda v: 255 if v < 215 else 0)
    mask = ImageChops.multiply(mask, warm)
    glow = Image.composite(rgb, Image.new("RGB", rgb.size, (0, 0, 0)), mask).filter(ImageFilter.GaussianBlur(radius))
    glow = Image.eval(glow, lambda v: int(v * strength))
    return ImageChops.screen(rgb, glow)


def label_font(size=17):
    for f in ("C:/Windows/Fonts/consolab.ttf", "C:/Windows/Fonts/arialbd.ttf"):
        if os.path.exists(f):
            return ImageFont.truetype(f, size)
    return None


def main(views_dir, out_png, ref=None):
    font = label_font()
    sheet = Image.new("RGB", (P * 3, P * 2), BG)
    for i, (key, label) in enumerate(ORDER):
        im = Image.open(os.path.join(views_dir, key + ".png")).convert("RGBA").resize((P, P), Image.LANCZOS)
        tile = Image.new("RGBA", (P, P), BG + (255,))
        tile.alpha_composite(im)
        x, y = (i % 3) * P, (i // 3) * P
        sheet.paste(bloom(tile), (x, y))
        d = ImageDraw.Draw(sheet)
        tw = d.textlength(label, font=font)
        bw, bh = tw + 28, 28
        bx, by = x + (P - bw) / 2, y + P - 44
        d.rounded_rectangle([bx, by, bx + bw, by + bh], radius=6, fill=(52, 46, 46))
        d.text((bx + 14, by + 4), label, fill=(240, 236, 232), font=font)
    for i in range(1, 3):
        ImageDraw.Draw(sheet).line([(i * P, 0), (i * P, 2 * P)], fill=(240, 236, 234), width=3)
    ImageDraw.Draw(sheet).line([(0, P), (3 * P, P)], fill=(240, 236, 234), width=3)
    sheet.save(out_png)
    print("SHEET", out_png)
    if ref:
        r = Image.open(ref).convert("RGB").resize((P * 3, P * 2))
        both = Image.new("RGB", (P * 3, P * 4), (255, 255, 255))
        both.paste(r, (0, 0)); both.paste(sheet, (0, P * 2))
        cmp_path = os.path.splitext(out_png)[0] + "_vs_reference.png"
        both.save(cmp_path)
        for i, (key, label) in enumerate(ORDER):       # per view: reference left, model right
            x, y = (i % 3) * P, (i // 3) * P
            pair = Image.new("RGB", (P * 2, P), (255, 255, 255))
            pair.paste(r.crop((x, y, x + P, y + P)), (0, 0))
            pair.paste(sheet.crop((x, y, x + P, y + P)), (P, 0))
            pair.save(os.path.join(os.path.dirname(out_png), f"compare_{key}.png"))
        print("COMPARE", cmp_path)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else None)
