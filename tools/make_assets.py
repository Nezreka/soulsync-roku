"""build the channel's design assets from the android tv app's design.

  python tools/make_assets.py <fonts_dir> <android_kotlin_dir>

fonts_dir holds Roboto-{Regular,Medium,Bold,Black}.ttf (android/static from
googlefonts/roboto-3-classic) and MaterialIcons-Regular.ttf /
MaterialIconsOutlined-Regular.otf with their .codepoints files
(google/material-design-icons, font/). writes:

  fonts/Roboto-*.ttf         subset to the characters the app shows
  images/icons/<name>.png    every Icons.* the android app uses, white on
                             clear, tinted on roku with blendColor
  images/ui/r<px>.9.png      rounded rect 9-patches (white, tint them)
  images/ui/ring<px>_<t>.9.png  rounded focus rings
  images/ui/mask_<w>x<h>_r<px>.png  MaskGroup corner masks for artwork
  images/ui/grad_*.png       the spotlight / detail feathering, android's
                             own stops, white alpha (tint with the canvas)

android draws the tv ui at 2 px per dp on a 1920x1080 frame (shield:
density 320), the same frame roku fhd draws: every size here is dp x 2.
"""
import os, re, sys
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FONTS, KOTLIN = sys.argv[1], sys.argv[2]
SS = 4  # supersampling for smooth edges


def out(*p):
    path = os.path.join(ROOT, *p)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    return path


# ---------------------------------------------------------------- fonts
def fonts():
    from fontTools import subset
    unicodes = "U+0020-007E,U+00A0-024F,U+2000-206F,U+20AC,U+2116,U+2122,U+2190-2199,U+2212,U+25B6,U+25C0"
    for w in ("Regular", "Medium", "Bold", "Black"):
        src = os.path.join(FONTS, "Roboto-%s.ttf" % w)
        args = [src, "--unicodes=" + unicodes, "--layout-features=*",
                "--output-file=" + out("fonts", "Roboto-%s.ttf" % w)]
        subset.main(args)


# ---------------------------------------------------------------- icons
def snake(n):
    s = re.sub(r"(?<!^)(?=[A-Z])", "_", n).lower()
    return re.sub(r"(?<=[a-z])(?=\d)", "_", s)


def icons():
    used = set()
    pat = re.compile(r"Icons\.(Default|Filled|Rounded|Outlined|AutoMirrored\.(?:Filled|Rounded|Outlined))\.(\w+)")
    for d, _, fs in os.walk(KOTLIN):
        for f in fs:
            if f.endswith(".kt"):
                for m in pat.finditer(open(os.path.join(d, f), encoding="utf-8").read()):
                    used.add(("outlined" if "Outlined" in m.group(1) else "filled", m.group(2)))
    # the roku ui needs these too (sidebar, hud, pills) even where android
    # draws them some other way
    for extra in ("Search", "Home", "Menu", "Settings", "Download", "LiveTv", "Movie", "Tv",
                  "MusicNote", "Headphones", "Podcasts", "MenuBook", "Star", "StarBorder",
                  "Check", "Close", "PlayArrow", "Pause", "Notifications", "Person",
                  "VideoLibrary", "Subscriptions", "Explore", "QueueMusic", "Album",
                  "ChevronRight", "ChevronLeft", "ExpandMore", "MoreHoriz", "Favorite",
                  "FavoriteBorder", "BookmarkAdd", "Bookmark", "Videocam", "Groups", "Share",
                  "Replay10", "Forward10", "ClosedCaption", "Hd", "Lock", "Delete"):
        used.add(("filled", extra))
    faces = {}
    cps = {}
    for style, font, cpf in (("filled", "MaterialIcons-Regular.ttf", "MaterialIcons-Regular.codepoints"),
                             ("outlined", "MaterialIconsOutlined-Regular.otf", "MaterialIconsOutlined-Regular.codepoints")):
        faces[style] = ImageFont.truetype(os.path.join(FONTS, font), 96 * SS // 4 * 4)
        cps[style] = dict(l.split() for l in open(os.path.join(FONTS, cpf)) if l.strip())
    names = []
    for style, name in sorted(used):
        sn = snake(name)
        key = next((c for c in (sn, sn.replace("_", ""), re.sub(r"_(\d)", r"\1", sn)) if c in cps[style]), None)
        if key is None:
            print("no glyph for", style, name)
            continue
        ch = chr(int(cps[style][key], 16))
        size = 96 * SS
        im = Image.new("L", (size, size), 0)
        dr = ImageDraw.Draw(im)
        dr.text((size // 2, size // 2), ch, font=faces[style], fill=255, anchor="mm")
        im = im.resize((96, 96), Image.LANCZOS)
        rgba = Image.new("RGBA", (96, 96), (255, 255, 255, 0))
        rgba.putalpha(im)
        fname = key + ("_outlined" if style == "outlined" else "")
        rgba.save(out("images", "icons", fname + ".png"), optimize=True)
        names.append(fname)
    open(out("images", "icons", "INDEX.txt"), "w").write("\n".join(sorted(set(names))) + "\n")
    print(len(set(names)), "icons")


# ------------------------------------------------------------ 9-patches
def rounded(w, h, r, fill=255, ring=0):
    im = Image.new("L", (w * SS, h * SS), 0)
    dr = ImageDraw.Draw(im)
    dr.rounded_rectangle([0, 0, w * SS - 1, h * SS - 1], radius=r * SS, fill=fill)
    if ring:
        dr.rounded_rectangle([ring * SS, ring * SS, w * SS - 1 - ring * SS, h * SS - 1 - ring * SS],
                             radius=max(0, (r - ring)) * SS, fill=0)
    return im.resize((w, h), Image.LANCZOS)


def ninepatch(alpha, r, path):
    """a 9-patch around alpha: the 1 px frame marks the middle column / row
    (outside the corners) as the stretch area and the content area."""
    w, h = alpha.size
    im = Image.new("RGBA", (w + 2, h + 2), (0, 0, 0, 0))
    body = Image.new("RGBA", (w, h), (255, 255, 255, 0))
    body.putalpha(alpha)
    im.paste(body, (1, 1))
    px = im.load()
    for x in range(1 + r, w + 1 - r):
        px[x, 0] = (0, 0, 0, 255)
        px[x, h + 1] = (0, 0, 0, 255)
    for y in range(1 + r, h + 1 - r):
        px[0, y] = (0, 0, 0, 255)
        px[w + 1, y] = (0, 0, 0, 255)
    im.save(path, optimize=True)


def patches():
    # android radii in dp: 4 6 8 10 11 12 14 16 18 20 24 28 + pills
    for dp in (4, 6, 8, 10, 11, 12, 14, 16, 18, 20, 22, 24, 28, 32, 40, 48):
        r = dp * 2
        side = r * 2 + 4
        ninepatch(rounded(side, side, r), r, out("images", "ui", "r%d.9.png" % r))
        for t in (2, 3, 4, 5, 6):
            ninepatch(rounded(side, side, r, ring=t), r, out("images", "ui", "ring%d_%d.9.png" % (r, t)))


# ---------------------------------------------------------------- masks
MASKS = (
    # TvCinemaPosterTile poster / wide / square (131x196, 224x126, 150x150 dp, r 11)
    (262, 392, 22), (448, 252, 22), (296, 296, 22),
    # avatars and person circles (26, 32, 48, 60, 64, 100, 120 dp)
    (52, 52, 26), (64, 64, 32), (96, 96, 48), (120, 120, 60), (128, 128, 64),
    (200, 200, 100), (240, 240, 120),
    # detail pages: posters, episode stills, square art
    (336, 504, 24), (552, 310, 22), (520, 292, 24), (360, 360, 24), (280, 420, 22),
    (400, 225, 20), (176, 176, 16), (96, 96, 12),
    # the profile gate (ProfilePicker): pad key disc (68 dp), tile avatar
    # (138 dp), its focus ring disc (146 dp), pin avatar (150 dp), glow
    # disc (164 dp) — full circles, radius = half the side
    (136, 136, 68), (276, 276, 138), (292, 292, 146), (300, 300, 150), (328, 328, 164),
    # the player's audio face cover (74% of the 1080 frame, r 20 dp) and
    # the up-next card thumbnail (150 dp 16:9, r 8 dp)
    (800, 800, 40), (300, 169, 16),
)


def masks():
    for w, h, r in MASKS:
        a = rounded(w, h, r)
        im = Image.new("RGBA", (w, h), (255, 255, 255, 0))
        im.putalpha(a)
        im.save(out("images", "ui", "mask_%dx%d_r%d.png" % (w, h, r)), optimize=True)
    # the list roku reads (uiHasMask): written here so the two never drift
    names = ", ".join('"%dx%d_r%d"' % m for m in MASKS)
    open(out("source", "player", "uimasks.brs"), "w", newline="\r\n").write(
        "' generated by tools/make_assets.py: the artwork masks in pkg:/images/ui\n"
        "function uiMaskList() as object\n"
        "    return [" + names + "]\n"
        "end function\n")


# ------------------------------------------------------------ gradients
def ramp(stops, n):
    vals = []
    for i in range(n):
        t = i / (n - 1)
        for (a, va), (b, vb) in zip(stops, stops[1:]):
            if a <= t <= b:
                f = 0 if b == a else (t - a) / (b - a)
                vals.append(va + (vb - va) * f)
                break
    return vals


def gradient(stops, horizontal, path, n=512):
    vals = ramp(stops, n)
    if horizontal:
        im = Image.new("RGBA", (n, 4), (255, 255, 255, 0))
        for x, v in enumerate(vals):
            for y in range(4):
                im.putpixel((x, y), (255, 255, 255, round(v * 255)))
    else:
        im = Image.new("RGBA", (4, n), (255, 255, 255, 0))
        for y, v in enumerate(vals):
            for x in range(4):
                im.putpixel((x, y), (255, 255, 255, round(v * 255)))
    im.save(path, optimize=True)


def gradients():
    # TvSpotlightHome feathering (horizontal, ambient alpha)
    gradient([(0, 1), (.32, .96), (.54, .52), (.76, 0), (1, 0)], True, out("images", "ui", "grad_spot_h.png"))
    # its vertical brush is black at both ends and ambient in the middle:
    # two layers, one tinted black, one tinted with the ambient
    gradient([(0, .16), (.36, 0), (.56, 0), (.70, 0), (1, .24)], False, out("images", "ui", "grad_spot_v_black.png"))
    gradient([(0, 0), (.36, 0), (.56, .84), (.70, 1), (1, 1)], False, out("images", "ui", "grad_spot_v_amb.png"))
    # generic ramps: 0 -> 1 left to right / top to bottom
    gradient([(0, 0), (1, 1)], True, out("images", "ui", "grad_h.png"))
    gradient([(0, 0), (1, 1)], False, out("images", "ui", "grad_v.png"))
    # eased scrim (smoothstep), for text over art
    gradient([(i / 16, (i / 16) ** 2 * (3 - 2 * i / 16)) for i in range(17)], False, out("images", "ui", "grad_v_ease.png"))
    # the tv player's deck scrim (VideoPlayerOverlay's stops: transparent
    # -> .72 @ .28 -> .90 @ .65 -> .96 at the bottom) and its top vignette
    # (black .55 -> transparent)
    gradient([(0, 0), (.28, .72), (.65, .90), (1, .96)], False, out("images", "ui", "grad_deck.png"))
    gradient([(0, .55), (1, 0)], False, out("images", "ui", "grad_vignette.png"))
    gradient([(i / 16, (i / 16) ** 2 * (3 - 2 * i / 16)) for i in range(17)], True, out("images", "ui", "grad_h_ease.png"))
    # ProfilePicker's focused-tile glow: a radial falloff, white alpha
    # (android's brush runs AccentLight at 0.55 to transparent; the 0.55
    # peak is node opacity on roku, so the png carries the pure ramp)
    radial(out("images", "ui", "grad_radial.png"))


def radial(path, n=512):
    im = Image.new("RGBA", (n, n), (255, 255, 255, 0))
    px = im.load()
    c = (n - 1) / 2.0
    for y in range(n):
        for x in range(n):
            d = ((x - c) ** 2 + (y - c) ** 2) ** 0.5 / c
            px[x, y] = (255, 255, 255, 0 if d >= 1 else round(255 * (1 - d)))
    im.save(path, optimize=True)


if __name__ == "__main__":
    fonts()
    icons()
    patches()
    masks()
    gradients()
