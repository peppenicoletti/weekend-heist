"""Demo GIF + key-frame strip of the UPGRADE machine from render_demo.py frames (Agent A, 2026-11-14).
    uv run --no-project --python 3.12 --with pillow python make_demo_gif.py <frames_dir> <out_dir> [fps]
Phases follow the user's animation board: 01 IDLE, 02 LEVA, 03 CONFERMA, 04 RITORNO (confirmation from frame 91)."""
import glob, os, sys
from PIL import Image, ImageDraw, ImageFont
from compose_sheet import bloom

frames_dir, out_dir = sys.argv[1], sys.argv[2]
fps = float(sys.argv[3]) if len(sys.argv) > 3 else 30.0
C0, LEN = 91, 69
os.makedirs(out_dir, exist_ok=True)
font = None
for f in ("C:/Windows/Fonts/arialbd.ttf", "C:/Windows/Fonts/consolab.ttf"):
    if os.path.exists(f):
        font = ImageFont.truetype(f, 20)
        break


def phase(n):
    if n < C0 or n >= C0 + LEN + 15:
        return "01 IDLE"
    t = (n - C0) / 30.0
    if t < 0.55:
        return "02 LEVA"
    if t < 1.35:
        return "03 CONFERMA"
    return "04 RITORNO"


paths = sorted(glob.glob(os.path.join(frames_dir, "frame_*.png")))
frames = []
for p in paths:
    n = int(os.path.basename(p)[6:10])
    im = bloom(Image.open(p).convert("RGB"))
    d = ImageDraw.Draw(im)
    label = phase(n)
    tw = d.textlength(label, font=font)
    d.rounded_rectangle([14, 14, 14 + tw + 24, 48], radius=8, fill=(40, 22, 70))
    d.text((26, 18), label, fill=(255, 210, 60), font=font)
    frames.append((n, im))
step = frames[1][0] - frames[0][0] if len(frames) > 1 else 1
ims = [im.convert("P", palette=Image.ADAPTIVE, colors=160) for _, im in frames]
ims[0].save(os.path.join(out_dir, "upgrade_machine_demo.gif"), save_all=True, append_images=ims[1:],
            duration=int(1000 * step / fps), loop=0, optimize=True)
want = [40, C0 + 9, C0 + 30, C0 + 50, C0 + LEN + 20]
picks = [min(frames, key=lambda t: abs(t[0] - w))[1] for w in want]
strip = Image.new("RGB", (picks[0].width * len(picks), picks[0].height), (13, 15, 42))
for i, im in enumerate(picks):
    strip.paste(im, (i * picks[0].width, 0))
strip.save(os.path.join(out_dir, "upgrade_machine_keyframes.png"))
print("GIF", len(ims), "frames; STRIP saved")
