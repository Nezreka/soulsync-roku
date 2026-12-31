"""the package for the roku store: python tools/store/pack.py

the store takes 4 MB at most. nothing here changes a file of the repo, it only
packs them smaller:
- code goes without its comments. their lines stay as empty ones, so a crash
  still names the right line
- a picture is written as the smallest png with the very same pixels
- a drawing gets a palette of its own. soft light never does, it gets rings
- the splash screens and the icon become jpgs

roku's store allows no screensaver inside an app, so soul city stays out of it:
its files, and every part between ">>> not in the store" and "<<<". the app from
github keeps it.
"""
import io
import os
import re
import struct
import subprocess
import sys
import zipfile
import zlib

import numpy as np
from PIL import Image

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
OUT = os.path.join(ROOT, "build", "SoulSync-roku-store.zip")
LIMIT = 4 * 1024 * 1024
FOLDERS = ("manifest", "source", "components", "images", "fonts")
# drawings with hard edges and thousands of colours
DRAWN = re.compile(r"images/(ui/prop_\w+|logo_mark|pairing_logo)\.png$")
CITY = re.compile(r"(components|images)/city/|source/screensaver\.brs$")
APART = re.compile(r"[^\n]*>>> not in the store.*?<<<[^\n]*", re.S)
CITY_KEYS = re.compile(rb"^(screensaver_title|soul_city)=.*\n?", re.M)
# what roku's own check refuses, or has announced it will
REFUSED = re.compile(rb"file://|UpdateLastKeypressTime|RunScreenSaver|InitClientCertificates|screensaver_title|di\.GetVersion\(", re.I)
PHOTO = re.compile(r"images/(splash|icon_focus)_\w+\.png$")


def files():
    """what git knows, so nothing left lying around goes in"""
    out = subprocess.run(["git", "ls-files", "-z", "--", *FOLDERS], cwd=ROOT, capture_output=True, check=True).stdout
    return sorted(n for n in out.decode("utf-8").split("\0") if n and not CITY.search(n))


def kept(text):
    """without what the store can't have. its lines stay as empty ones"""
    return APART.sub(lambda m: "\n" * m[0].count("\n"), text.replace("\r\n", "\n"))


def bare(code):
    lines = code.replace("\r\n", "\n").split("\n")
    return "\n".join("" if re.match(r"\s*('|rem\b)", line, re.I) else line.rstrip() for line in lines)


def _chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))


def _png(pixels, kind, extra=b""):
    """png bytes of h x w x channels, with whichever row filter comes out smallest"""
    h, w, c = pixels.shape
    row = pixels.reshape(h, w * c).astype(np.int16)
    up = np.vstack([np.zeros((1, w * c), np.int16), row[:-1]])
    left = np.hstack([np.zeros((h, c), np.int16), row[:, :-c]])
    corner = np.vstack([np.zeros((1, w * c), np.int16), left[:-1]])
    guess = left + up - corner
    a, b, d = abs(guess - left), abs(guess - up), abs(guess - corner)
    paeth = np.where((a <= b) & (a <= d), left, np.where(b <= d, up, corner))
    rows = [((row - f) & 255).astype(np.uint8) for f in (0, left, up, (left + up) // 2, paeth)]
    tries = [np.hstack([np.full((h, 1), i, np.uint8), r]).tobytes() for i, r in enumerate(rows)]
    cost = np.stack([np.minimum(r.astype(int), 256 - r.astype(int)).sum(1) for r in rows])
    best = cost.argmin(0)
    tries.append(np.hstack([best[:, None].astype(np.uint8), np.stack(rows)[best, np.arange(h)]]).tobytes())
    data = min((zlib.compress(t, 9) for t in tries), key=len)
    head = struct.pack(">IIBBBBB", w, h, 8, kind, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + _chunk(b"IHDR", head) + extra + _chunk(b"IDAT", data) + _chunk(b"IEND", b"")


def _pixels(raw):
    a = np.array(Image.open(io.BytesIO(raw)).convert("RGBA"))
    a[a[..., 3] == 0] = 0  # nobody sees the colour of nothing
    return a


def _colours(a):
    """(every colour, which one each pixel has, how often)"""
    one = np.ascontiguousarray(a).view(np.uint32).reshape(-1)
    colours, index, count = np.unique(one, return_inverse=True, return_counts=True)
    return colours.view(np.uint8).reshape(-1, 4), index, count


def _with_palette(index, colours):
    extra = _chunk(b"PLTE", colours[:, :3].tobytes())
    if (colours[:, 3] < 255).any():
        extra += _chunk(b"tRNS", colours[:, 3].tobytes())
    return _png(index.astype(np.uint8)[..., None], 3, extra)


def same_pixels(raw):
    a = _pixels(raw)
    colours, index = _colours(a)[:2]
    solid = (a[..., 3] == 255).all()
    if len(colours) <= 256:
        out = _with_palette(index.reshape(a.shape[:2]), colours)
    elif (a[..., 0] == a[..., 1]).all() and (a[..., 1] == a[..., 2]).all():
        out = _png(a[..., :1], 0) if solid else _png(a[..., [0, 3]], 4)
    else:
        out = _png(a[..., :3], 2) if solid else _png(a, 6)
    assert (_pixels(out) == a).all(), "a picture changed"
    return out


def own_palette(raw):
    """256 colours chosen for this drawing: k-means over what is really seen (colour times alpha)"""
    a = _pixels(raw)
    start = Image.fromarray(a).quantize(256, method=Image.Quantize.FASTOCTREE, dither=Image.Dither.NONE)
    colours, index, count = _colours(a)

    def seen(c):
        c = c.astype(np.float32)
        return np.hstack([c[:, :3] * c[:, 3:] / 255, c[:, 3:]])

    def closest(centres):
        # |p - c|^2 without its |p|^2, the same for every c
        return np.concatenate([((centres ** 2).sum(1) - 2 * p @ centres.T).argmin(1) for p in np.array_split(points, 1 + len(points) // 8000)])

    points = seen(colours)
    centres = seen(np.unique(np.array(start.convert("RGBA")).reshape(-1, 4), axis=0))
    for _ in range(12):
        near = closest(centres)
        weight = np.bincount(near, count, len(centres))
        total = np.stack([np.bincount(near, count * points[:, i], len(centres)) for i in range(4)], 1)
        keep = weight > 0
        centres = (total[keep] / weight[keep, None]).astype(np.float32)
    near = closest(centres)
    alpha = centres[:, 3:].round().clip(0, 255)
    colour = np.where(alpha > 0, centres[:, :3] * 255 / np.maximum(alpha, 1), 0).round().clip(0, 255)
    return _with_palette(near[index.reshape(-1)].reshape(a.shape[:2]), np.hstack([colour, alpha]).astype(np.uint8))


def jpg(raw):
    out = io.BytesIO()
    Image.open(io.BytesIO(raw)).convert("RGB").save(out, "JPEG", quality=90, optimize=True, subsampling=1)
    return out.getvalue()


def packed(name, raw):
    """(name, bytes) as they go into the package"""
    if name.endswith(".brs"):
        return name, bare(kept(raw.decode("utf-8"))).encode("utf-8")
    if name.endswith(".xml"):
        return name, kept(raw.decode("utf-8")).encode("utf-8")
    if name == "manifest":
        raw = CITY_KEYS.sub(b"", raw.replace(b"\r\n", b"\n"))
        return name, re.sub(rb"(images/(?:splash|icon_focus)_\w+)\.png", rb"\1.jpg", raw)
    if PHOTO.search(name):
        return name[:-4] + ".jpg", jpg(raw)
    if name.endswith(".png"):
        small = own_palette(raw) if DRAWN.search(name) else same_pixels(raw)
        return name, min(small, raw, key=len)
    return name, raw


def main():
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with zipfile.ZipFile(OUT, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for name in files():
            with open(os.path.join(ROOT, name), "rb") as f:
                name, raw = packed(name, f.read())
            bad = REFUSED.search(raw) if name.endswith((".brs", ".xml", "manifest")) else None
            if bad:
                raise SystemExit(f"{name} has {bad[0].decode()}, roku's store refuses that")
            z.writestr(name, raw)
    size = os.path.getsize(OUT)
    print(f"{OUT}: {size / 1024 / 1024:.2f} MB of the 4 the store takes")
    return 0 if size <= LIMIT else 1


if __name__ == "__main__":
    sys.exit(main())
