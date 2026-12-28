"""makes the pictures of tools/skins/export.mjs small: python tools/skins/pack.py

a browser rounds a gradient up and down by one from pixel to pixel. nobody sees
it and it's most of the file, so a pixel that is one off from the ones around it
goes with them. and the fainter a pixel, the fewer shades of it can be seen.
"""
import glob
import os

import numpy as np
from PIL import Image, ImageFilter

HERE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "images", "skins")


def calm(band):
    a = np.asarray(band, dtype=np.int16)
    m = np.asarray(band.filter(ImageFilter.MedianFilter(5)), dtype=np.int16)
    return np.where(abs(a - m) <= 1, m, a)


before = after = 0
for f in sorted(glob.glob(os.path.join(HERE, "*.png"))):
    before += os.path.getsize(f)
    if os.path.basename(f) == "grain.png":
        Image.open(f).convert("1").save(f, optimize=True)
        after += os.path.getsize(f)
        continue
    im = Image.open(f).convert("RGBA")
    r, g, b, a = im.split()
    al = calm(a)
    if "_" in os.path.basename(f):
        px = np.full(al.shape + (4,), 255, np.uint8)
    else:
        step = np.clip(np.ceil(384.0 / np.maximum(al, 1)), 1, 255)
        px = np.zeros(al.shape + (4,), np.uint8)
        for i, band in enumerate((r, g, b)):
            px[..., i] = np.clip(np.rint(calm(band) / step) * step, 0, 255)
    px[..., 3] = al
    px[al == 0] = 0 if "_" not in os.path.basename(f) else (255, 255, 255, 0)
    Image.fromarray(px, "RGBA").save(f, optimize=True)
    after += os.path.getsize(f)
print("%d KB to %d KB" % (before // 1024, after // 1024))
