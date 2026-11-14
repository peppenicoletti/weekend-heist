"""Textures for recreating the burning VFX in Roblox (Agent A, 2026-11-14).
    uv run --no-project --python 3.12 --with pillow python make_roblox_vfx_assets.py <out_dir>
Ember_Square.png      square ember for ParticleEmitters (white: tint it with ParticleEmitter.Color)
Flame_Block_Flipbook.png  2x2 flipbook of blocky voxel flames (FlipbookLayout Grid2x2), already coloured
Glow_Soft.png         soft round glow for light halos / the finish flare"""
import os, sys, math
from PIL import Image, ImageDraw, ImageFilter

out = sys.argv[1]
os.makedirs(out, exist_ok=True)

# square ember: crisp white square with a faint halo
im = Image.new("RGBA", (64, 64), (0, 0, 0, 0))
halo = Image.new("RGBA", (64, 64), (0, 0, 0, 0))
ImageDraw.Draw(halo).rectangle([10, 10, 53, 53], fill=(255, 255, 255, 90))
halo = halo.filter(ImageFilter.GaussianBlur(5))
im.alpha_composite(halo)
ImageDraw.Draw(im).rectangle([14, 14, 49, 49], fill=(255, 255, 255, 255))
im.save(os.path.join(out, "Ember_Square.png"))

COL = {"a": (255, 116, 16, 255), "y": (255, 212, 58, 255), "w": (255, 246, 194, 255), "r": (226, 27, 27, 255)}
FRAMES = [
    [".....a.....", ".....aa....", "....aya....", "....ayya...", "...aayya...", "...ayyyaa..", "..aayywya..",
     "..ayywwya..", ".aayywwyaa.", ".ayywwwwya.", ".ayywwwwya.", "..ayywwya..", "...aaaaa..."],
    ["......a....", "......aa...", ".....aya...", ".....ayya..", "....aayya..", "...aayyya..", "..aayywya..",
     "..ayywwyaa.", ".aayywwwya.", ".ayywwwwya.", ".ayywwwwya.", "..ayywwya..", "...aaaaa..."],
    ["...........", "...........", ".....a.....", "....aya....", "...aayaa...", "...ayyyya..", "..aayywya..",
     "..ayywwyaa.", ".aayywwwya.", ".ayywwwwya.", "aayywwwwyaa", ".aayywwyaa.", "..aaaaaaa.."],
    ["....a......", "...aa......", "...aya.....", "..ayya.....", "..aayyaa...", "..aayyyya..", "..aayywya..",
     "..ayywwya..", ".aayywwyaa.", ".ayywwwwya.", ".ayywwwwya.", "..ayywwya..", "...aaaaa..."],
]
sheet = Image.new("RGBA", (256, 256), (0, 0, 0, 0))
px = 9
for i, rows in enumerate(FRAMES):
    fx, fy = (i % 2) * 128, (i // 2) * 128
    w, h = len(rows[0]) * px, len(rows) * px
    ox, oy = fx + (128 - w) // 2, fy + (128 - h)          # flames sit on the bottom of their cell
    d = ImageDraw.Draw(sheet)
    for r, line in enumerate(rows):
        for c, ch in enumerate(line):
            if ch in COL:
                d.rectangle([ox + c * px, oy + r * px, ox + (c + 1) * px - 1, oy + (r + 1) * px - 1], fill=COL[ch])
sheet.save(os.path.join(out, "Flame_Block_Flipbook.png"))

glow = Image.new("RGBA", (128, 128), (0, 0, 0, 0))
pxl = glow.load()
for y in range(128):
    for x in range(128):
        dd = math.hypot(x - 63.5, y - 63.5) / 64.0
        a = max(0.0, 1.0 - dd) ** 2.2
        pxl[x, y] = (255, 255, 255, int(255 * a))
glow.save(os.path.join(out, "Glow_Soft.png"))
print("VFX_ASSETS_OK", out)
