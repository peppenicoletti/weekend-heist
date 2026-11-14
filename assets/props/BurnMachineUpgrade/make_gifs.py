"""VFX preview GIFs + a key-frame strip from render_vfx.py frames (Agent A, 2026-11-14).
    uv run --no-project --python 3.12 --with pillow python make_gifs.py <frames_dir> <out_dir> <burn_start> <flare_start> <return_start> <fps>"""
import glob, os, sys
from PIL import Image, ImageDraw, ImageFont
from compose_sheet import bloom

frames_dir, out_dir = sys.argv[1], sys.argv[2]
burn0, flare0, ret0, fps = (int(v) for v in sys.argv[3:7])
os.makedirs(out_dir, exist_ok=True)
font = None
for f in ("C:/Windows/Fonts/consolab.ttf", "C:/Windows/Fonts/arialbd.ttf"):
    if os.path.exists(f):
        font = ImageFont.truetype(f, 18)
        break


def phase(n):
    if n < burn0:
        return "IDLE"
    if n < flare0:
        return "BURNING"
    if n < ret0:
        return "FINISH FLARE"
    return "BACK TO IDLE"


paths = sorted(glob.glob(os.path.join(frames_dir, "frame_*.png")))
idle, active = [], []
step = None
for p in paths:
    n = int(os.path.basename(p)[6:10])
    im = bloom(Image.open(p).convert("RGB"), radius=8, strength=0.6)
    d = ImageDraw.Draw(im)
    label = phase(n)
    tw = d.textlength(label, font=font)
    d.rounded_rectangle([14, im.height - 44, 14 + tw + 24, im.height - 14], radius=6, fill=(52, 46, 46))
    d.text((26, im.height - 40), label, fill=(240, 236, 232), font=font)
    (idle if n < burn0 else active).append((n, im))
    if step is None and len(idle) == 2:
        step = idle[1][0] - idle[0][0]
step = step or 1
dur = int(1000 * step / fps)
for name, seq in (("vfx_idle.gif", idle), ("vfx_burning.gif", active)):
    if seq:
        ims = [im.convert("P", palette=Image.ADAPTIVE, colors=192) for _, im in seq]
        ims[0].save(os.path.join(out_dir, name), save_all=True, append_images=ims[1:], duration=dur, loop=0, optimize=True)
        print("GIF", name, len(ims), "frames")
# key frames side by side: idle, burning (two moments), flare, back to idle
want = [burn0 - 10, burn0 + 20, (burn0 + flare0) // 2, flare0 + 2, ret0 + 20]
allf = idle + active
picks = []
for w in want:
    best = min(allf, key=lambda t: abs(t[0] - w))
    picks.append(best[1])
W = picks[0].width
strip = Image.new("RGB", (W * len(picks), picks[0].height), (255, 255, 255))
for i, im in enumerate(picks):
    strip.paste(im, (i * W, 0))
strip.save(os.path.join(out_dir, "vfx_keyframes.png"))
print("STRIP", os.path.join(out_dir, "vfx_keyframes.png"))
