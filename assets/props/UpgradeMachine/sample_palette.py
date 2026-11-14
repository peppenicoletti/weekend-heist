"""Samples reference colours (sheet px, 5x5 average) to set the palette. Agent A, 2026-11-14."""
from PIL import Image
im = Image.open("reference/three_views.webp").convert("RGB")
pts = {
    "body_front_lower": (150, 690), "body_front_mid": (110, 450), "side_slab": (930, 600), "side_slab_hi": (930, 380),
    "top_face_console": (120, 556), "gold_console_lip": (300, 590), "gold_frame_sign": (140, 200), "gold_dark": (600, 760),
    "gold_base_trim": (330, 785), "sign_dark": (330, 230), "lower_panel_dark": (260, 700), "letter_U": (178, 200),
    "letter_mid": (330, 185), "screen_tl": (205, 330), "screen_c": (300, 470), "screen_b": (230, 500), "arrow": (330, 410),
    "arrow_head": (345, 350), "wrench": (300, 470), "strip": (330, 841), "strip_side": (900, 838), "button_purple": (210, 545),
    "button_green": (345, 532), "knob": (615, 392), "plinth": (60, 830), "plinth_side": (850, 820), "gem": (348, 85),
    "crown_purple": (300, 95), "chevron": (940, 415), "console_top_dark": (420, 560),
}
for k, (x, y) in pts.items():
    acc = [0, 0, 0]
    for dx in range(-2, 3):
        for dy in range(-2, 3):
            p = im.getpixel((x + dx, y + dy))
            for i in range(3):
                acc[i] += p[i]
    c = [round(a / 25) for a in acc]
    print(f"{k:20s} {c}  #{c[0]:02X}{c[1]:02X}{c[2]:02X}")
