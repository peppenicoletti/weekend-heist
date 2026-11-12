"""Thin black outline for UI icons (Weekend Heist).
Usage: python -I outline_icons.py <out_dir> <src_image>=<Name> [...]
Trims the alpha, fits the art into 512 px, adds a round 14 px black outline under it, saves <Name>.png at 256 px
(so the outline is 7 px at 256)."""
import sys, os
from PIL import Image, ImageChops
W, R = 512, 14
out = sys.argv[1]
for pair in sys.argv[2:]:
    path, name = pair.rsplit("=", 1)
    im = Image.open(path).convert("RGBA")
    a = im.getchannel("A").point(lambda v: 255 if v > 24 else 0)
    im = im.crop(a.getbbox())
    inner = W - 2 * (R + 6)
    s = inner / max(im.size)
    im = im.resize((max(1, round(im.width * s)), max(1, round(im.height * s))), Image.LANCZOS)
    canvas = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    canvas.paste(im, ((W - im.width) // 2, (W - im.height) // 2), im)
    alpha = canvas.getchannel("A").point(lambda v: 255 if v > 40 else 0)
    dil = Image.new("L", (W, W), 0)
    for dx in range(-R, R + 1):
        for dy in range(-R, R + 1):
            if dx * dx + dy * dy <= R * R:
                dil = ImageChops.lighter(dil, ImageChops.offset(alpha, dx, dy))
    black = Image.new("RGBA", (W, W), (0, 0, 0, 255)); black.putalpha(dil)
    black.alpha_composite(canvas)
    black.resize((256, 256), Image.LANCZOS).save(os.path.join(out, name + ".png"))
    print(name)
