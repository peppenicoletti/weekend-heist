"""Comparison sheets for the user (Agent A, 2026-11-14): their images above, the machine in Roblox below.
    uv run --no-project --python 3.12 --with pillow python compose_comparisons.py
Inputs: reference/three_views.webp, reference/animation_board.webp, review/compare_src/*.jpg (Studio captures:
roblox_front/side/threequarter in a navy studio; game_01..04 in the casino corner, posed with the game's curves).
Outputs: deliverables/confronto_tre_viste.png, deliverables/confronto_animazioni.png
"""
import os
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "review", "compare_src")
OUT = os.path.join(HERE, "deliverables")
NAVY = (13, 15, 42)
GOLD = (255, 205, 60)
WHITE = (240, 240, 250)


def font(size):
    for f in ("C:/Windows/Fonts/arialbd.ttf", "C:/Windows/Fonts/segoeuib.ttf"):
        if os.path.exists(f):
            return ImageFont.truetype(f, size)
    return ImageFont.load_default()


def content_box(im, thresh=34, pad=18):
    """bounding box of the non-background pixels of a capture on a dark backdrop"""
    g = im.convert("L").point(lambda v: 255 if v > thresh else 0)
    box = g.getbbox() or (0, 0, im.width, im.height)
    return (max(0, box[0] - pad), max(0, box[1] - pad), min(im.width, box[2] + pad), min(im.height, box[3] + pad))


def fit(im, w, h, bg=NAVY):
    """scale into w x h keeping the aspect, centred on bg"""
    k = min(w / im.width, h / im.height)
    r = im.resize((max(1, round(im.width * k)), max(1, round(im.height * k))), Image.LANCZOS)
    tile = Image.new("RGB", (w, h), bg)
    tile.paste(r, ((w - r.width) // 2, (h - r.height) // 2))
    return tile


def label(d, xy, text, size=26, fill=GOLD):
    d.text(xy, text, font=font(size), fill=fill)


# ---- three views ---------------------------------------------------------------------------------------------
sheet = Image.open(os.path.join(HERE, "reference", "three_views.webp")).convert("RGB")
refs = [sheet.crop((10, 18, 658, 866)), sheet.crop((679, 18, 1050, 866)), sheet.crop((1071, 17, 1669, 878))]
names = ["FRONTE", "LATO", "TRE QUARTI"]
mine = []
for n in ("roblox_front", "roblox_side", "roblox_threequarter"):
    im = Image.open(os.path.join(SRC, n + ".jpg")).convert("RGB")
    mine.append(im.crop(content_box(im)))
TW, TH = 420, 520
W = 3 * TW + 4 * 24 + 180
H = 2 * TH + 3 * 24 + 70
c = Image.new("RGB", (W, H), NAVY)
d = ImageDraw.Draw(c)
label(d, (24, 18), "Le tue tre viste (sopra)  vs  la slot UPGRADE in Roblox Studio (sotto)", 28, WHITE)
for row, (items, title) in enumerate(((refs, "TAVOLA"), (mine, "ROBLOX"))):
    y = 70 + row * (TH + 24)
    label(d, (24, y + TH // 2 - 16), title, 30, GOLD if row == 0 else (90, 255, 140))
    for i, im in enumerate(items):
        x = 180 + i * (TW + 24)
        c.paste(fit(im, TW, TH), (x, y))
        if row == 0:
            label(d, (x + 10, y + TH - 40), names[i], 24, WHITE)
os.makedirs(OUT, exist_ok=True)
c.save(os.path.join(OUT, "confronto_tre_viste.png"))
print("SHEET confronto_tre_viste.png", c.size)

# ---- animation board -------------------------------------------------------------------------------------------
board = Image.open(os.path.join(HERE, "reference", "animation_board.webp")).convert("RGB")
bw, bh = board.size
panels = [board.crop((16, 22, 762, 452)), board.crop((778, 22, 1520, 452)),
          board.crop((16, 472, 762, 905)), board.crop((778, 472, 1520, 905))]
phases = ["01 IDLE", "02 LEVA", "03 CONFERMA", "04 RITORNO"]
games = []
for n in ("game_01_idle", "game_02_leva", "game_03_conferma", "game_04_ritorno"):
    im = Image.open(os.path.join(SRC, n + ".jpg")).convert("RGB")
    games.append(im.crop((330, 80, 930, 680)))      # the machine in the corner, same crop for the 4 phases
PW, PH = 480, 278
GH = 480
W = 4 * PW + 5 * 20
H = 70 + PH + 30 + GH + 60
c = Image.new("RGB", (W, H), NAVY)
d = ImageDraw.Draw(c)
label(d, (20, 18), "La tua tavola animazioni (sopra)  vs  le stesse fasi in Roblox (sotto)", 28, WHITE)
for i in range(4):
    x = 20 + i * (PW + 20)
    c.paste(fit(panels[i], PW, PH), (x, 70))
    g = fit(games[i], PW, GH)
    gd = ImageDraw.Draw(g)
    tw = gd.textlength(phases[i], font=font(24))
    gd.rounded_rectangle([10, 10, 10 + tw + 22, 46], radius=8, fill=(40, 22, 70))
    gd.text((21, 13), phases[i], font=font(24), fill=GOLD)
    c.paste(g, (x, 70 + PH + 30))
label(d, (20, H - 44), "Roblox: stessa camera per le 4 fasi; pose prese con le curve dello script di gioco (t = 0, 0.35, 1.18, 1.75 s).", 20, (190, 190, 210))
c.save(os.path.join(OUT, "confronto_animazioni.png"))
print("SHEET confronto_animazioni.png", c.size)
