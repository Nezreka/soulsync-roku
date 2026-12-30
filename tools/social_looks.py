"""the six banners of a friend's page, for the roku.

  python tools/social_looks.py <drawable dir of the android app>

the app lays the look's colour over the picture while it draws. a roku pays for
every layer, so here it's painted in: one solid jpg, dark where the words
stand and melting into the page below. 1280 wide is enough behind words.
"""
import os, sys
import numpy as np
from PIL import Image, ImageDraw

OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "images", "social")
W, H = 1280, 340     # drawn at 1920x510
# scrim, the page below, and how the picture ends: melting, or in the record shop's stripes
LOOKS = {
    "midnight": ((6, 13, 11), (6, 13, 11)),
    "sunset_vinyl": ((58, 20, 4), (248, 236, 214)),
    "clean_light": ((243, 244, 247), (243, 244, 247)),
    "neon_nights": ((9, 6, 24), (9, 6, 24)),
    "paper": ((247, 241, 227), (247, 241, 227)),
    "mono": ((0, 0, 0), (0, 0, 0)),
}


def ramp(x, stops):
    return np.interp(x, [s[0] for s in stops], [s[1] for s in stops])


def main(src):
    os.makedirs(OUT, exist_ok=True)
    total = 0
    for name, (scrim, page) in LOOKS.items():
        im = Image.open(os.path.join(src, "look_%s.webp" % name)).convert("RGB")
        w, h = im.size
        want = round(w * H / W)
        im = im.crop((0, (h - want) // 2, w, (h - want) // 2 + want)) if want <= h else im
        a = np.asarray(im.resize((W, H), Image.LANCZOS)).astype(float)
        y = np.linspace(0, 1, H)[:, None]
        x = np.linspace(0, 1, W)[None, :]
        stripes = name == "sunset_vinyl"
        down = ramp(y, [(0, 0.10), (0.18, 0.05), (0.55, 0.35), (0.8, 0.72 if stripes else 0.86), (1, 0.80 if stripes else 1)])
        side = ramp(x, [(0, 0.94), (0.34, 0.80), (0.66, 0.0), (1, 0)])
        keep = ((1 - down) * (1 - side))[..., None]
        a = a * keep + np.array(scrim, float) * (1 - keep)
        if stripes:
            for i, c in enumerate([(150, 52, 14), (206, 92, 20), (240, 168, 66)]):
                a[H - 12 + i * 4:H - 8 + i * 4] = c
        p = os.path.join(OUT, name + ".jpg")
        Image.fromarray(a.clip(0, 255).astype("uint8")).save(p, quality=74, optimize=True, progressive=False)
        total += os.path.getsize(p)
        print(name, os.path.getsize(p))
    print("all", total)


# the ring around a face, a true circle: the app's nine-patches only go up to
# certain radii and leave flat sides in between
def rings():
    for size in (108, 132, 242):
        S = 8
        ring = Image.new("L", (size * S, size * S), 0)
        d = ImageDraw.Draw(ring)
        d.ellipse((0, 0, size * S - 1, size * S - 1), fill=255)
        d.ellipse((4 * S, 4 * S, (size - 4) * S - 1, (size - 4) * S - 1), fill=0)
        white = Image.new("LA", (size, size), (255, 0))
        white.putalpha(ring.resize((size, size), Image.LANCZOS))
        white.save(os.path.join(OUT, "ring_%d.png" % size), optimize=True)


if len(sys.argv) > 1:
    main(sys.argv[1])
rings()
