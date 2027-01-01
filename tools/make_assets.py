"""build the channel's design assets from the android tv app's design.

  python tools/make_assets.py <fonts_dir> <android_kotlin_dir>

fonts_dir holds Roboto-{Regular,Medium,Bold,Black}.ttf (android/static from
googlefonts/roboto-3-classic) and MaterialIcons-Regular.ttf /
MaterialIconsOutlined-Regular.otf with their .codepoints files
(google/material-design-icons, font/). writes:

  fonts/Roboto-*.ttf         latin, cyrillic, greek and vietnamese: titles and
                             lyrics come in all of them
  images/icons/<name>.png    every Icons.* the android app uses, white on
                             clear, tinted on roku with blendColor
  images/ui/r<px>.9.png      rounded rect 9-patches (white, tint them)
  images/ui/ring<px>_<t>.9.png  rounded focus rings
  images/ui/mask_<w>x<h>_r<px>.png  MaskGroup corner masks for artwork
  images/ui/grad_*.png       the spotlight / detail feathering, android's
                             own stops, white alpha (tint with the canvas)

android draws the tv ui at 2 px per dp on a 1920x1080 frame (shield:
density 320), the same frame roku fhd draws: every size here is dp x 2.

the sky's illustrated props convert from webps vendored in
tools/sky_sources/ (android's drawable-nodpi holiday art), so
`--sky` regenerates byte-identical output without an android tree.
"""
import os, re, sys
from PIL import Image, ImageChops, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FONTS, KOTLIN = (sys.argv[1], sys.argv[2]) if len(sys.argv) > 2 else ("", "")
SS = 4  # supersampling for smooth edges


def out(*p):
    path = os.path.join(ROOT, *p)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    return path


# ---------------------------------------------------------------- fonts
def fonts():
    from fontTools import subset
    unicodes = "U+0020-007E,U+00A0-024F,U+0300-036F,U+0370-03FF,U+0400-052F,U+1E00-1EFF,U+2000-206F,U+20A0-20BF,U+2116,U+2122,U+2190-2199,U+2212,U+25B6,U+25C0"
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
    # youtube, podcasts and audiobooks (ListeningScreen): the show and book
    # cards (158, 187 and 190 dp, r 10), the hero cover (200 dp, r 12), a
    # channel's circle (112 dp), a category's still (118x68 dp, r 6) and a
    # song page's cover. a merge once dropped these and every card went square
    (316, 316, 20), (374, 374, 20), (380, 380, 20), (400, 400, 24),
    (224, 224, 112), (236, 136, 12), (520, 520, 20), (528, 1024, 44),
    # TvCinemaPosterTile poster / wide / square (131x196, 224x126, 150x150 dp, r 11)
    (262, 392, 22), (448, 252, 22), (296, 296, 22),
    # avatars and person circles (26, 32, 48, 60, 64, 100, 120 dp)
    (52, 52, 26), (64, 64, 32), (96, 96, 48), (120, 120, 60), (128, 128, 64),
    (200, 200, 100), (240, 240, 120),
    # detail pages: posters, episode stills, square art
    (336, 504, 24), (552, 310, 22), (520, 292, 24), (360, 360, 24), (280, 420, 22),
    # the video More panel's stills (TvPlayerMorePanel: episode cards
    # 236dp wide at 16:9 r10, chapter cards 240dp wide at 16:9 r12)
    (472, 266, 20), (480, 270, 24),
    (400, 225, 20), (176, 176, 16), (96, 96, 12),
    # the profile gate (ProfilePicker): pad key disc (68 dp), tile avatar
    # (138 dp), its focus ring disc (146 dp), pin avatar (150 dp), glow
    # disc (164 dp) — full circles, radius = half the side
    (136, 136, 68), (276, 276, 138), (292, 292, 146), (300, 300, 150), (328, 328, 164),
    # the cinema detail pages (TvCinemaDetailScreens): cast photo
    # (86 dp circle), season poster (118x177 dp, r 10), episode still
    # (208x117 dp, r 10), discovery/franchise poster card (126x188 dp,
    # r 11), trailer thumb (232x130 dp, r 11), review avatar (30 dp circle)
    (172, 172, 86), (236, 354, 20), (416, 234, 20), (252, 376, 22),
    (464, 260, 22), (60, 60, 30),
    # the rate sheet header art (52 dp, r 10) and the server
    # review avatars (36 dp circle)
    (104, 104, 20), (72, 72, 36),
    # library browse (TvCinemaVideoBrowse): the poster tile
    # (132x196 dp, r 11) and the collection row's mini posters
    # (46x68 dp, r 7)
    (264, 392, 22), (92, 136, 14),
    # the guide (GuideScreen): channel mosaic tile (36 dp, r 7) and the
    # preview panel's backdrop art (full panel, r 14) at both rail
    # gutters (the panel spans the gutter-shifted content width)
    (72, 72, 14), (1864, 296, 28), (1728, 296, 28),
    # the player's audio face cover (74% of the 1080 frame, r 20 dp) and
    # the up-next card thumbnail (150 dp 16:9, r 8 dp)
    (800, 800, 40), (300, 169, 16),
    # the profile sheet (ProfileMenuSheet): the hero avatar (50 dp
    # circle) and the switch row's avatar (38 dp circle)
    (100, 100, 50), (76, 76, 38),
    # the tail screens at 0.8.5: the credit poster card (124x186 dp,
    # r 12), the collection poster card (136x204 dp, r 10), person
    # photos (110x165 dp, r 12) and stills (220x124 dp, r 12), the
    # person header avatar (96 dp circle), the collaborator avatar
    # (88 dp circle), the film-list poster (54x81 dp, r 10), the
    # video playlist thumbs (80x48 dp and 72x44 dp, r 8), the share
    # picture (520 dp at 16:9, r 20) and its sender avatar (40 dp
    # circle), the unowned episode still (160x90 dp, r 8)
    (248, 372, 24), (272, 408, 20), (220, 330, 24), (440, 248, 24),
    (192, 192, 96), (176, 176, 88), (108, 162, 20), (160, 96, 16),
    (144, 88, 16), (1040, 585, 40), (80, 80, 40), (320, 180, 16),
    # the watch party screens (TvPartyStart): the title picker's grid
    # tile (132 dp adaptive cell at the 1920 frame, r 10) and the start
    # layout's title poster (0.7 of the 0.28-weight column, r 12)
    (316, 474, 20), (326, 489, 24),
    # search (SearchScreen): the poster card (136 dp, r 10), the square
    # card (140 dp, r 10), the artist medallion (108 dp circle), the
    # song row's art (48 dp, r 8), the top result's art (62x92 dp and
    # 74 dp, r 12; the artist's 74 dp circle) and its card backdrop
    # (the width beside the sidebar, r 18, at both card heights)
    (280, 280, 20), (216, 216, 108), (96, 96, 16),
    (124, 184, 24), (148, 148, 24), (148, 148, 74),
    (1688, 240, 36), (1688, 204, 36), (448, 252, 20),
    (412, 412, 24), (324, 324, 24), (268, 268, 24), (256, 256, 24),
    (296, 296, 24), (536, 232, 36), (336, 336, 28), (288, 288, 144),
    (112, 112, 20), (156, 156, 24), (108, 108, 24),
    (86, 86, 12),
    # downloads (RemoteDeviceCard / DownloadSheet): waiting art
    # (40 dp square, r 8), group art (40x56 dp, r 8), the sheet
    # header art (56 dp square / 46x56 dp video, r 10)
    (80, 80, 16), (80, 112, 16), (92, 112, 20),
    # pairing (PairingScreen): the profile bubbles' ring discs
    # (216 dp disc, 1.5 dp and 3.5 dp rings) and the credential
    # dialog's avatar ring disc (124 dp avatar, 2 dp ring) — true
    # discs via MaskGroup, the gate's ring-disc mechanism
    (222, 222, 111), (230, 230, 115), (132, 132, 66),
    # the pairing credential dialog's profile picture (62 dp)
    (124, 124, 62),
    # the utility chrome pass: the watchlist grid poster (160x240 dp
    # cell, r 10), the watchlist list art (52x74 dp, r 8), the
    # notification art (44x62 dp, r 8), the ratings art (52x76 dp
    # poster / 52x52 dp square, r 8)
    (320, 480, 20), (104, 148, 16), (88, 124, 16), (104, 152, 16),
    (104, 104, 16),
    # the tv calendar shelf card (TvCinemaCalendarCard: 248x142 dp, r 12 dp)
    (496, 284, 24),
    # a book's and a podcast's page (236, 220 dp art, r 16; episodes 76 dp,
    # r 10; cards 150 dp, r 12)
    (472, 472, 32), (440, 440, 32), (152, 152, 20), (300, 300, 24),
    # the mini player (TvTopRightMiniPlayer): the cover (38 dp, r 8 dp)
    (76, 76, 16),
    # what comes next in the player
    (64, 64, 12),
)


def masks():
    for w, h, r in MASKS:
        a = rounded(w, h, r)
        im = Image.new("RGBA", (w, h), (255, 255, 255, 0))
        im.putalpha(a)
        im.save(out("images", "ui", "mask_%dx%d_r%d.png" % (w, h, r)), optimize=True)
    # the list roku reads (uiHasMask): written here so the two never drift
    names = ['"%dx%d_r%d"' % m for m in MASKS]
    # a few to a line: roku's check warns about a very long one
    lines = [", ".join(names[i:i + 6]) for i in range(0, len(names), 6)]
    open(out("source", "player", "uimasks.brs"), "w", newline="\r\n").write(
        "' generated by tools/make_assets.py: the artwork masks in pkg:/images/ui\n"
        "function uiMaskList() as object\n"
        "    return [\n        " + ",\n        ".join(lines) + "\n    ]\n"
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
    # TvSpotlightHome feathering (horizontal, ambient alpha). solid up to where the
    # picture begins (.24 of the frame), or its edge is a line down the page
    gradient([(0, 1), (.26, 1), (.32, .96), (.54, .52), (.76, 0), (1, 0)], True, out("images", "ui", "grad_spot_h.png"))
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
    # the tv video More panel's scrim (TvPlayerMorePanel: transparent at
    # the top, black .70 at .30, .93 at .45, .97 at the bottom)
    gradient([(0, 0), (.30, .70), (.45, .93), (1, .97)], False, out("images", "ui", "grad_vmpanel.png"))
    # the tv calendar card's lower-third scrim (TvCinemaCalendarCard:
    # black .20 at the top, clear at .42, .72 at .72, .92 at the bottom)
    gradient([(0, .20), (.42, 0), (.72, .72), (1, .92)], False, out("images", "ui", "grad_cal_scrim.png"))
    gradient([(i / 16, (i / 16) ** 2 * (3 - 2 * i / 16)) for i in range(17)], True, out("images", "ui", "grad_h_ease.png"))
    # ProfilePicker's focused-tile glow: a radial falloff, white alpha
    # (android's brush runs AccentLight at 0.55 to transparent; the 0.55
    # peak is node opacity on roku, so the png carries the pure ramp)
    radial(out("images", "ui", "grad_radial.png"))
    # ProfilePicker's PickerBackdrop vignettes: a radial (center alpha
    # 0x88 -> edge 0xF2, drawn on the frame box) and a vertical (top
    # 0x66 -> mid transparent -> bottom 0xCC), both in the #07080D page
    # color: white-alpha ramps, tinted 0x07080DFF in-scene.
    radial_stops([(0, 0x88 / 255.0), (1, 0xF2 / 255.0)], out("images", "ui", "grad_picker_radial.png"))
    gradient([(0, 0x66 / 255.0), (0.5, 0), (1, 0xCC / 255.0)], False, out("images", "ui", "grad_picker_v.png"))
    # TvCinemaExitConfirmDialog's panel: a two-stop vertical gradient,
    # #FA141828 over #FA0B0E18 — a two-color ramp cannot be tinted
    # in-scene, so the colors (alpha included) are baked directly,
    # at the panel's exact frame (840x480).
    grad_rgb(840, 480, [(0, (0x14, 0x18, 0x28, 0xFA)), (1, (0x0B, 0x0E, 0x18, 0xFA))], out("images", "ui", "exit_panel.png"), 48)
    # the search top result's shade over its (unblurred) artwork: android
    # runs a horizontal brush over the blurred art, 0xD610121E at the
    # left, 0xC2131626 at .55, 0xE80C0E18 at the right; the png carries
    # the alpha stops (.84 / .76 / .91), the tint carries 0x10121E
    gradient([(0, .84), (.55, .76), (1, .91)], True, out("images", "ui", "grad_top_shade.png"))


def _lerp_rgba(c0, c1, f):
    return tuple(round(c0[i] + (c1[i] - c0[i]) * f) for i in range(4))


def _stops_rgba(stops, t):
    for (a, ca), (b, cb) in zip(stops, stops[1:]):
        if a <= t <= b:
            return _lerp_rgba(ca, cb, 0 if b == a else (t - a) / (b - a))
    return stops[-1][1]


def pairing_assets():
    # PairingScreen.kt's brushes, baked (roku has no brush engine; the
    # profile sheet's panel set the precedent). colours are android's
    # own (feature/pairing PairingScreen.kt + SoulSyncTheme.kt).
    # the page backdrop: Brush.radialGradient(Accent @ 0.24 ->
    # 0xFF0B0E18 -> BgPrimary, radius 1350 px on the 1920x1080 frame),
    # composited over black (the window behind the brush), baked at
    # half size and stretched by the Poster
    W, H, R = 960, 540, 1350.0
    stops = [(0.0, (29, 185, 84, 61)), (0.5, (11, 14, 24, 255)), (1.0, (7, 7, 10, 255))]
    im = Image.new("RGBA", (W, H), (0, 0, 0, 255))
    px = im.load()
    for y in range(H):
        for x in range(W):
            fx, fy = x * 2 + 1, y * 2 + 1
            d = min(1.0, ((fx - 960) ** 2 + (fy - 540) ** 2) ** 0.5 / R)
            r, g, b, a = _stops_rgba(stops, d)
            px[x, y] = (r * a // 255, g * a // 255, b * a // 255, 255)
    im.save(out("images", "ui", "pairing_bg.png"), optimize=True)
    # the cards' vertical two-stop fills, each at half its size on the
    # page with the corners cut: a strip stretched to fit stuck out
    # behind the ring's round corners
    card = ((20, 26, 43, 245), (11, 15, 26, 245))
    for name, w, h, (top, bot) in (("pairing_card", 800, 428, card),
                                   ("pairing_verify", 560, 381, card),
                                   ("pairing_dialog", 700, 420, ((20, 25, 42, 250), (12, 16, 27, 250)))):
        im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        px = im.load()
        for y in range(h):
            c = _lerp_rgba(top, bot, y / (h - 1.0))
            for x in range(w):
                # how far outside the 26 px corner (52 on the page) it lies
                dx = max(26 - (x + 0.5), (x + 0.5) - (w - 26), 0)
                dy = max(26 - (y + 0.5), (y + 0.5) - (h - 26), 0)
                inside = min(1.0, max(0.0, 26.5 - (dx * dx + dy * dy) ** 0.5))
                px[x, y] = (c[0], c[1], c[2], round(c[3] * inside))
        im.save(out("images", "ui", name + ".png"), optimize=True)
    # the fingerprint shield emblem: radial Accent 0.36 -> 0.10
    n = 136
    im = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    px = im.load()
    c = (n - 1) / 2.0
    for y in range(n):
        for x in range(n):
            far = ((x - c) ** 2 + (y - c) ** 2) ** 0.5
            d = min(1.0, far / c)
            # a disc: the square's corners showed outside its ring
            inside = min(1.0, max(0.0, c + 0.5 - far))
            px[x, y] = (29, 185, 84, round(255 * (0.36 + (0.10 - 0.36) * d) * inside))
    im.save(out("images", "ui", "pairing_shield.png"), optimize=True)
    # PROFILE_GRADIENTS (PairingScreen.kt): diagonal linear pairs,
    # baked at the bubble size (216 px) and stretched for the
    # credential dialog's 124 px mini avatar
    pairs = (((124, 58, 237), (79, 70, 229)), ((236, 72, 153), (244, 63, 94)),
             ((6, 182, 212), (37, 99, 235)), ((245, 158, 11), (234, 88, 12)),
             ((16, 185, 129), (13, 148, 136)), ((139, 92, 246), (236, 72, 153)))
    for i, (c0, c1) in enumerate(pairs):
        n = 216
        im = Image.new("RGBA", (n, n), (0, 0, 0, 0))
        px = im.load()
        c = (n - 1) / 2.0
        for y in range(n):
            for x in range(n):
                f = (x + y) / (2.0 * (n - 1))
                d = ((x - c) ** 2 + (y - c) ** 2) ** 0.5
                a = max(0.0, min(1.0, (c + 0.5 - d) / 2.0))
                px[x, y] = (round(c0[0] + (c1[0] - c0[0]) * f),
                            round(c0[1] + (c1[1] - c0[1]) * f),
                            round(c0[2] + (c1[2] - c0[2]) * f), round(255 * a))
        im.save(out("images", "ui", "pairing_grad_%d.png" % i), optimize=True)
    print("pairing assets done")


def radial(path, n=512):
    im = Image.new("RGBA", (n, n), (255, 255, 255, 0))
    px = im.load()
    c = (n - 1) / 2.0
    for y in range(n):
        for x in range(n):
            d = ((x - c) ** 2 + (y - c) ** 2) ** 0.5 / c
            px[x, y] = (255, 255, 255, 0 if d >= 1 else round(255 * (1 - d)))
    im.save(path, optimize=True)


def sheetpanel():
    # AdaptiveTvSheet's tv panel as ProfileMenuSheet fills it: 440 dp
    # wide, full height, docked right, left corners r 24 dp, a
    # vertical gradient (the sheet's fixed container 0xF60C101E at
    # 0.97 over 0xFA0B0F1A) and a 1 dp white 0.14 border on the
    # shape. baked whole: scenegraph has no one-sided rounding and
    # no two-stop fills, and the panel's size never changes.
    W, H, R, S = 880, 1080, 48, 2
    w, h, r = W * S, H * S, R * S
    shape = Image.new("L", (w, h), 0)
    ds = ImageDraw.Draw(shape)
    ds.rounded_rectangle([0, 0, w - 1, h - 1], radius=r, fill=255)
    ds.rectangle([w // 2, 0, w - 1, h - 1], fill=255)
    top = (12, 16, 30, 247)
    bot = (11, 15, 26, 250)
    grad = Image.new("RGBA", (1, H))
    for yy in range(H):
        t = yy / float(H - 1)
        grad.putpixel((0, yy), tuple(int(round(a + (b - a) * t)) for a, b in zip(top, bot)))
    im = grad.resize((W, H)).convert("RGBA")
    edge = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    de = ImageDraw.Draw(edge)
    bcol = (255, 255, 255, int(round(0.14 * 255)))
    de.rounded_rectangle([S, S, w - 1 - S, h - 1 - S], radius=max(0, r - S), outline=bcol, width=2 * S)
    de.line([w // 2, S, w - 1, S], fill=bcol, width=2 * S)
    de.line([w // 2, h - 1 - S, w - 1, h - 1 - S], fill=bcol, width=2 * S)
    de.line([w - 1 - S, 0, w - 1 - S, h - 1], fill=bcol, width=2 * S)
    im = Image.alpha_composite(im, edge.resize((W, H), Image.LANCZOS))
    alpha = ImageChops.multiply(im.split()[3], shape.resize((W, H), Image.LANCZOS))
    im.putalpha(alpha)
    im.save(out("images", "ui", "sheet_panel.png"), optimize=True)
def radial_stops(stops, path, n=512):
    # a radial ramp between arbitrary alpha stops: d is the
    # normalized center distance, clamped to the last stop
    # past the inscribed circle (the corners of the box).
    vals = ramp(stops, n)
    im = Image.new("RGBA", (n, n), (255, 255, 255, 0))
    px = im.load()
    c = (n - 1) / 2.0
    for y in range(n):
        for x in range(n):
            d = ((x - c) ** 2 + (y - c) ** 2) ** 0.5 / c
            i = n - 1 if d >= 1 else int(d * (n - 1))
            px[x, y] = (255, 255, 255, round(vals[i] * 255))
    im.save(path, optimize=True)


def grad_rgb(w, h, stops, path, r=0):
    # a vertical two-color (RGBA) ramp: each channel ramps
    # between the stops independently.
    chans = []
    for ch in range(4):
        chans.append(ramp([(t, s[ch] / 255.0) for t, s in stops], h))
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    px = im.load()
    for y in range(h):
        pxrow = tuple(round(chans[ch][y] * 255) for ch in range(4))
        for x in range(w):
            px[x, y] = pxrow
    if r:
        # its own round corners: the ring over it is only a line
        im.putalpha(ImageChops.multiply(im.getchannel("A"), rounded(w, h, r)))
    im.save(path, optimize=True)


# ---------------------------------------------------------------- sky
# the sidebar's ambient layer (SidebarSky / WeatherScene /
# HolidayScene / SidebarHolidayProps): android bakes its sprites
# at runtime into offscreen bitmaps and blurs them; roku has no
# runtime baking, so the same sprites are baked here instead.
# white-alpha sprites are tinted on the box with blendColor,
# exactly like the icons. sizes are the android canvas units
# (dp) x 2, the frame the whole port draws at.
import math, random
from PIL import ImageFilter


def _radial_tile(size, stops):
    """an RGBA disc: white, alpha by radial stops [(t, a), ...]"""
    im = Image.new("RGBA", (size, size), (255, 255, 255, 0))
    px = im.load()
    c = (size - 1) / 2.0
    for y in range(size):
        for x in range(size):
            d = ((x - c) ** 2 + (y - c) ** 2) ** 0.5 / c
            a = 0.0
            for (t0, a0), (t1, a1) in zip(stops, stops[1:]):
                if t0 <= d <= t1:
                    a = a0 + (a1 - a0) * (0 if t1 == t0 else (d - t0) / (t1 - t0))
                    break
            px[x, y] = (255, 255, 255, round(a * 255))
    return im


def _puff_sprite(w, h, puffs, flat, blur, seed):
    """SceneCanvas.puffSprite: soft radial puffs stamped in an
    ellipse, then blurred so no single puff shows"""
    rng = random.Random(seed)
    tile = _radial_tile(128, [(0, 0.5), (0.55, 0.2), (1, 0.0)])
    im = Image.new("RGBA", (w, h), (255, 255, 255, 0))
    sy = 1.0 - 0.45 * (1.0 - flat)
    for _ in range(puffs):
        a = rng.random() * math.pi * 2.0
        rr = math.sqrt(rng.random())
        x = w / 2.0 + math.cos(a) * rr * w * 0.34
        y = h * 0.55 + math.sin(a) * rr * h * 0.16 * flat - (1.0 - rr) * h * 0.1 * flat
        r = (h * 0.18 + (h * 0.36 - h * 0.18) * rng.random()) * (1.0 - rr * 0.3)
        d = max(4, int(r * 2))
        stamp = tile.resize((d, max(4, int(d * sy))), Image.LANCZOS)
        im.alpha_composite(stamp, (int(x - d / 2), int(y - d * sy / 2)))
    return im.filter(ImageFilter.GaussianBlur(blur))


def _quad(p0, p1, p2, n=14):
    pts = []
    for i in range(n + 1):
        t = i / n
        x = (1 - t) ** 2 * p0[0] + 2 * (1 - t) * t * p1[0] + t ** 2 * p2[0]
        y = (1 - t) ** 2 * p0[1] + 2 * (1 - t) * t * p1[1] + t ** 2 * p2[1]
        pts.append((x, y))
    return pts


def _vgrad(w, h, stops, rgb=(255, 255, 255)):
    """vertical alpha ramp [(t, a), ...] as an RGBA strip"""
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    px = im.load()
    for y in range(h):
        t = y / (h - 1)
        a = stops[-1][1]
        for (t0, a0), (t1, a1) in zip(stops, stops[1:]):
            if t0 <= t <= t1:
                a = a0 + (a1 - a0) * (0 if t1 == t0 else (t - t0) / (t1 - t0))
                break
        for x in range(w):
            px[x, y] = (rgb[0], rgb[1], rgb[2], round(a * 255))
    return im


def _leaf(path, fill, rib):
    """SceneCanvas.leafSprite: pointed both ends, with a midrib.
    baked at 4x the 28x16 dp sprite"""
    S = 4
    im = Image.new("RGBA", (28 * S, 16 * S), (0, 0, 0, 0))
    dr = ImageDraw.Draw(im)
    pts = _quad((2 * S, 8 * S), (12 * S, -1 * S), (26 * S, 8 * S))
    pts += _quad((26 * S, 8 * S), (12 * S, 17 * S), (2 * S, 8 * S))
    dr.polygon(pts, fill=fill + (255,))
    dr.line([(3 * S, 8 * S), (25 * S, 8 * S)], fill=rib, width=max(2, S // 2))
    im.save(path, optimize=True)


def _bat(path, flap):
    """HolidayScene.batPath at s = 44 px: scalloped wings, little
    ears, dark with a warm rim (the rim alpha is baked mid-range;
    the box fades the whole sprite at the sky's edges)"""
    s = 44.0
    lift = flap * s * 0.55
    W, H, OX, OY = 200, 150, 100.0, 70.0

    def P(x, y):
        return (OX + x, OY + y)

    im = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    dr = ImageDraw.Draw(im)
    fill = (12, 8, 18, 240)
    rim = (255, 176, 120, 70)
    for side in (1, -1):
        pts = [P(0, -s * 0.12)]
        pts += [P(x, y) for x, y in _quad((0, -s * 0.12), (side * s * 0.5, -lift - s * 0.32), (side * s, -lift))]
        pts += [P(x, y) for x, y in _quad((side * s, -lift), (side * s * 0.82, -lift * 0.5 + s * 0.18), (side * s * 0.66, -lift * 0.35 + s * 0.12))]
        pts += [P(x, y) for x, y in _quad((side * s * 0.66, -lift * 0.35 + s * 0.12), (side * s * 0.54, -lift * 0.2 + s * 0.26), (side * s * 0.36, s * 0.14))]
        pts += [P(x, y) for x, y in _quad((side * s * 0.36, s * 0.14), (side * s * 0.2, s * 0.04), (0, s * 0.2))]
        dr.polygon(pts, fill=fill, outline=rim)
    dr.ellipse([P(-s * 0.13, -s * 0.26), P(s * 0.13, s * 0.26)], fill=fill)
    for side in (1, -1):
        dr.polygon([P(side * s * 0.1, -s * 0.2), P(side * s * 0.07, -s * 0.4), P(side * s * 0.01, -s * 0.22)], fill=fill)
    im.save(path, optimize=True)


def _witch(path):
    """HolidayScene.drawWitch's silhouette at s = 44 px, x2"""
    s = 44.0
    K = 2.0
    W, H, OX, OY = 352, 208, 176.0, 158.0

    def P(x, y):
        return (OX + x * K, OY + y * K)

    def poly(pts, close=True):
        return [P(x, y) for x, y in pts]

    im = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    dr = ImageDraw.Draw(im)
    fill = (12, 8, 18, 240)
    # broom handle + bristles
    dr.polygon(poly([(-s * 1.35, -s * 0.02), (s * 0.9, s * 0.08), (s * 0.9, s * 0.18), (-s * 1.35, s * 0.06)]), fill=fill)
    pts = [P(s * 0.82, s * 0.02), P(s * 1.55, -s * 0.22)]
    pts += [P(x, y) for x, y in _quad((s * 1.55, -s * 0.22), (s * 1.72, s * 0.14), (s * 1.55, s * 0.5))]
    pts += [P(s * 0.82, s * 0.24)]
    dr.polygon(pts, fill=fill)
    # cloak
    pts = [P(s * 0.42, s * 0.12)]
    pts += [P(x, y) for x, y in _quad((s * 0.42, s * 0.12), (s * 0.5, -s * 0.5), (s * 0.02, -s * 0.86))]
    pts += [P(-s * 0.22, -s * 0.78)]
    pts += [P(x, y) for x, y in _quad((-s * 0.22, -s * 0.78), (-s * 0.3, -s * 0.3), (-s * 0.36, s * 0.1))]
    dr.polygon(pts, fill=fill)
    # cape streaming back
    pts = [P(s * 0.05, -s * 0.8)]
    pts += [P(x, y) for x, y in _quad((s * 0.05, -s * 0.8), (s * 0.75, -s * 0.78), (s * 1.15, -s * 0.36))]
    pts += [P(x, y) for x, y in _quad((s * 1.15, -s * 0.36), (s * 0.7, -s * 0.28), (s * 0.36, -s * 0.12))]
    dr.polygon(pts, fill=fill)
    # head, hat brim, bent point, boot
    dr.ellipse([P(-s * 0.19, -s * 1.15), P(s * 0.15, -s * 0.81)], fill=fill)
    dr.polygon(poly([(-s * 0.4, -s * 1.08), (s * 0.36, -s * 1.12), (s * 0.3, -s * 1.02), (-s * 0.4, -s * 1.0)]), fill=fill)
    pts = [P(-s * 0.2, -s * 1.08)]
    pts += [P(x, y) for x, y in _quad((-s * 0.2, -s * 1.08), (-s * 0.05, -s * 1.55), (s * 0.45, -s * 1.8))]
    pts += [P(x, y) for x, y in _quad((s * 0.45, -s * 1.8), (s * 0.2, -s * 1.45), (s * 0.2, -s * 1.1))]
    dr.polygon(pts, fill=fill)
    dr.polygon(poly([(-s * 0.2, s * 0.08), (-s * 0.62, s * 0.36), (-s * 0.48, s * 0.42), (-s * 0.06, s * 0.18)]), fill=fill)
    im.save(path, optimize=True)


def sky():
    ui = lambda n: out("images", "ui", n)
    # soft dot (SceneCanvas.softDot): stars, flakes, embers, glows
    _radial_tile(64, [(0, 1.0), (0.35, 0.6), (1, 0.0)]).save(ui("sky_dot.png"), optimize=True)
    # clouds / stratus / fog banks (WeatherScene's sprite sizes, dp x 2)
    _puff_sprite(720, 300, 22, 1.0, 10, 11).save(ui("sky_puff.png"), optimize=True)
    _puff_sprite(840, 240, 26, 0.45, 12, 23).save(ui("sky_stratus.png"), optimize=True)
    _puff_sprite(1040, 220, 30, 0.3, 14, 37).save(ui("sky_fog.png"), optimize=True)
    # rain streak: transparent tail into a bright head
    _vgrad(8, 128, [(0, 0.0), (0.7, 0.55), (1, 1.0)]).save(ui("sky_streak.png"), optimize=True)
    # a reversed vertical ramp (ceiling / washes) and the sky scrim
    _vgrad(4, 512, [(0, 1.0), (1, 0.0)]).save(ui("sky_grad_vr.png"), optimize=True)
    _vgrad(4, 512, [(0, 0.0), (0.45, 0.31), (1, 1.0)]).save(ui("sky_scrim.png"), optimize=True)
    # the star field: 55 dots, thicker toward the top (pow 1.5 x 0.82)
    rng = random.Random(41)
    sf = Image.new("RGBA", (528, 904), (255, 255, 255, 0))
    tile = _radial_tile(32, [(0, 1.0), (0.35, 0.6), (1, 0.0)])
    for _ in range(55):
        bright = rng.random() < 0.16
        r = rng.uniform(1.8, 2.8) if bright else rng.uniform(0.7, 1.4)
        a = rng.uniform(0.6, 0.95) if bright else rng.uniform(0.3, 0.6)
        x = rng.uniform(0, 528)
        y = (rng.random() ** 1.5) * 904 * 0.82
        d = max(4, int(r * 2 * 2.4))
        dot = tile.resize((d, d), Image.LANCZOS)
        alpha = dot.split()[3].point(lambda v: int(v * a))
        dot.putalpha(alpha)
        sf.alpha_composite(dot, (int(x - d / 2), int(y - d / 2)))
    sf.save(ui("sky_starfield.png"), optimize=True)
    # sun rays: seven faint triangles fanning down from the sun
    rays = Image.new("RGBA", (1056, 800), (255, 255, 255, 0))
    dr = ImageDraw.Draw(rays)
    for i in range(7):
        ang = math.pi / 2.0 + (i - 3) * 0.2
        spread = 0.035 + (i % 3) * 0.012
        L = 780.0
        dr.polygon([(528, 0),
                    (528 + math.cos(ang - spread) * L, math.sin(ang - spread) * L),
                    (528 + math.cos(ang + spread) * L, math.sin(ang + spread) * L)], fill=(255, 255, 255, 120))
    fade = _vgrad(1056, 800, [(0, 1.0), (1, 0.0)])
    rays.putalpha(Image.composite(rays.split()[3], Image.new("L", (1056, 800), 0), fade.split()[3]))
    rays = rays.filter(ImageFilter.GaussianBlur(3))
    rays.save(ui("sky_rays.png"), optimize=True)
    # a wind ribbon: a soft horizontal streak, pointed at both ends
    st = Image.new("RGBA", (480, 48), (255, 255, 255, 0))
    px = st.load()
    for y in range(48):
        for x in range(480):
            ax = (math.sin(math.pi * x / 479.0) ** 1.5)
            ay = max(0.0, 1.0 - abs(y - 23.5) / 23.5)
            px[x, y] = (214, 226, 244, round(255 * ax * ay * ay))
    st.save(ui("sky_stream.png"), optimize=True)
    # a new year's glint: a plus of light with a bright heart
    gl = Image.new("RGBA", (72, 72), (255, 255, 255, 0))
    dr = ImageDraw.Draw(gl)
    for (x0, y0, x1, y1) in ((4, 35, 68, 35), (35, 4, 35, 68)):
        dr.line([(x0, y0), (x1, y1)], fill=(255, 236, 190, 150), width=3)
    gl = gl.filter(ImageFilter.GaussianBlur(1.2))
    dr = ImageDraw.Draw(gl)
    dr.ellipse([30, 30, 42, 42], fill=(255, 236, 190, 230))
    gl.save(ui("sky_glint.png"), optimize=True)
    # the harvest moon (HolidayScene.moonSprite): warm face, seas, limb
    moon = Image.new("RGBA", (224, 224), (0, 0, 0, 0))
    px = moon.load()
    cx, cy, r = 112.0, 112.0, 104.0
    seas = [(-0.28, -0.18, 0.34, 0.20), (0.18, -0.30, 0.22, 0.16), (0.06, 0.12, 0.30, 0.18),
            (-0.34, 0.30, 0.20, 0.13), (0.36, 0.22, 0.16, 0.12)]
    for y in range(224):
        for x in range(224):
            dx, dy = x - cx, y - cy
            d = math.hypot(dx, dy)
            if d > r:
                continue
            gx, gy = (x - (cx - r * 0.32)) / r, (y - (cy - r * 0.34)) / r
            gd = min(1.0, math.hypot(gx, gy))
            if gd < 0.6:
                k = gd / 0.6
                cr = 255 + (250 - 255) * k
                cg = 238 + (206 - 238) * k
                cb = 206 + (140 - 206) * k
            else:
                k = (gd - 0.6) / 0.4
                cr = 250 + (230 - 250) * k
                cg = 206 + (148 - 206) * k
                cb = 140 + (78 - 140) * k
            for (sx, sy, ss, sa) in seas:
                sd = math.hypot(dx - sx * r, dy - sy * r) / (ss * r)
                if sd < 1.0:
                    f = sa * (1.0 - sd)
                    cr = cr * (1 - f) + 160 * f
                    cg = cg * (1 - f) + 80 * f
                    cb = cb * (1 - f) + 36 * f
            limb = max(0.0, (d / r - 0.62) / 0.38) * 0.32
            cr = cr * (1 - limb) + 110 * limb
            cg = cg * (1 - limb) + 40 * limb
            cb = cb * (1 - limb) + 16 * limb
            px[x, y] = (round(cr), round(cg), round(cb), 255)
    moon.save(ui("sky_moon_harvest.png"), optimize=True)
    # christmas's bright star (HolidayScene.drawStar): core + spikes
    star = Image.new("RGBA", (208, 208), (0, 0, 0, 0))
    dr = ImageDraw.Draw(star)
    for (ln, ang, al) in ((88, 0.0, 0.5), (88, math.pi / 2, 0.5), (36, math.pi / 4, 0.3), (36, -math.pi / 4, 0.3)):
        dx, dy = math.cos(ang) * ln, math.sin(ang) * ln
        dr.line([(104 - dx, 104 - dy), (104 + dx, 104 + dy)], fill=(255, 240, 200, round(al * 255)), width=4)
    star = star.filter(ImageFilter.GaussianBlur(1.5))
    core = _radial_tile(56, [(0, 1.0), (0.4, 0.8), (1, 0.0)])
    tint = Image.new("RGBA", (56, 56), (255, 240, 200, 255))
    tint.putalpha(core.split()[3])
    star.alpha_composite(tint, (76, 76))
    star.save(ui("sky_star.png"), optimize=True)
    # halloween silhouettes + a goose (HolidayScene's flock bird)
    _bat(ui("sky_bat1.png"), 0.8)
    _bat(ui("sky_bat2.png"), -0.8)
    _witch(ui("sky_witch.png"))
    goose = Image.new("RGBA", (76, 40), (0, 0, 0, 0))
    dr = ImageDraw.Draw(goose)
    pts = _quad((4, 26), (24, 12), (38, 20)) + _quad((38, 20), (52, 12), (72, 26))
    dr.line(pts, fill=(238, 224, 206, 107), width=8, joint="curve")
    goose.save(ui("sky_goose.png"), optimize=True)
    # a rising paper lantern (HolidayScene's riser): trapezoid,
    # lit from inside
    lan = Image.new("RGBA", (56, 72), (0, 0, 0, 0))
    px = lan.load()
    for y in range(72):
        t = y / 71.0
        if t < 0.7:
            k = t / 0.7
            cr, cg, cb = 255, 150 + 64 * k, 80 + 60 * k
        else:
            k = (t - 0.7) / 0.3
            cr, cg, cb = 255, 214 + 26 * k, 140 + 50 * k
        for x in range(56):
            if abs(x - 27.5) <= 28 - 10 * (y / 71.0):
                px[x, y] = (round(cr), round(cg), round(cb), 255)
    lan.save(ui("sky_lantern_paper.png"), optimize=True)
    # leaves + petals (WeatherScene.LEAF_COLORS, HolidayScene's
    # lunar petals), fill to rib
    _leaf(ui("sky_leaf_a1.png"), (205, 128, 62), (120, 60, 20, 178))
    _leaf(ui("sky_leaf_a2.png"), (214, 164, 72), (130, 90, 30, 178))
    _leaf(ui("sky_leaf_a3.png"), (176, 84, 52), (100, 40, 20, 178))
    _leaf(ui("sky_leaf_sp1.png"), (150, 186, 112), (70, 100, 50, 178))
    _leaf(ui("sky_leaf_sp2.png"), (232, 196, 206), (150, 110, 120, 153))
    _leaf(ui("sky_leaf_su1.png"), (126, 164, 98), (60, 90, 45, 178))
    _leaf(ui("sky_leaf_su2.png"), (156, 178, 104), (80, 100, 50, 178))
    _leaf(ui("sky_leaf_w1.png"), (150, 128, 104), (90, 70, 50, 178))
    _leaf(ui("sky_petal1.png"), (246, 190, 204), (200, 120, 140, 89))
    _leaf(ui("sky_petal2.png"), (255, 222, 230), (210, 150, 160, 76))
    # furniture props baked from SidebarHolidayProps' canvas art
    web = Image.new("RGBA", (240, 240), (0, 0, 0, 0))
    dr = ImageDraw.Draw(web)
    spokes = [a * math.pi / 180.0 for a in (0, 16, 33, 50, 68, 90)]

    def wp(r, a):
        return (math.cos(a) * r * 4, 240 - math.sin(a) * r * 4)

    for a in spokes:
        dr.line([(0, 240), wp(60, a)], fill=(255, 255, 255, 66), width=3)
    for r in (11, 20, 30, 40, 51):
        # a sagging ring: a quadratic per spoke segment, its
        # control point pulled in to 0.84r at the mid angle
        pts = []
        for i in range(1, len(spokes)):
            mid = (spokes[i - 1] + spokes[i]) / 2.0
            seg = _quad(wp(r, spokes[i - 1]), wp(r * 0.84, mid), wp(r, spokes[i]), 8)
            pts += seg if not pts else seg[1:]
        dr.line(pts, fill=(255, 255, 255, 66), width=3, joint="curve")
    web.save(ui("prop_cobweb.png"), optimize=True)
    # the spider, in its 20x20 space at 5.2 px per unit
    sp = Image.new("RGBA", (104, 104), (0, 0, 0, 0))
    dr = ImageDraw.Draw(sp)
    S = 5.2
    legs = [((8.6, 9), (4, 6.4), (1.6, 9.6)), ((8.4, 10.2), (3.4, 9.4), (1, 13)),
            ((8.6, 11.2), (4, 12.6), (2.6, 16.6)), ((9, 12), (6.2, 15.4), (5.8, 19)),
            ((11.4, 9), (16, 6.4), (18.4, 9.6)), ((11.6, 10.2), (16.6, 9.4), (19, 13)),
            ((11.4, 11.2), (16, 12.6), (17.4, 16.6)), ((11, 12), (13.8, 15.4), (14.2, 19))]
    for (a, b, c) in legs:
        dr.line([(a[0] * S, a[1] * S), (b[0] * S, b[1] * S), (c[0] * S, c[1] * S)],
                fill=(214, 196, 226, 140), width=5, joint="curve")
    for (ox, oy, w2, h2) in ((8, 5.8, 4, 3.6), (6.7, 8.3, 6.6, 7.8)):
        dr.ellipse([ox * S, oy * S, (ox + w2) * S, (oy + h2) * S], fill=(21, 16, 27, 255),
                   outline=(255, 176, 120, 128), width=4)
    sp.save(ui("prop_spider.png"), optimize=True)
    # silk + cord threads (alpha ramps, tinted on the box)
    _vgrad(4, 96, [(0, 0.08), (1, 0.42)]).save(ui("prop_silk.png"), optimize=True)
    _vgrad(4, 48, [(0, 0.2), (1, 0.7)]).save(ui("prop_cord.png"), optimize=True)
    # the garland's wire: three swags across 416 px (baked 2x)
    gar = Image.new("RGBA", (832, 56), (0, 0, 0, 0))
    dr = ImageDraw.Draw(gar)
    pts = []
    for i in range(3):
        x0, x1 = i * 832 / 3.0, (i + 1) * 832 / 3.0
        pts += _quad((x0, 4), ((x0 + x1) / 2, 68), (x1, 4), 20)
    dr.line(pts, fill=(210, 188, 140, 102), width=4, joint="curve")
    gar.save(ui("prop_garland.png"), optimize=True)
    # the snowcap: a 3 dp band with two rows of drifts (baked 2x)
    cap = Image.new("RGBA", (1056, 32), (0, 0, 0, 0))
    dr = ImageDraw.Draw(cap)
    dr.rectangle([0, 20, 1056, 32], fill=(255, 255, 255, 255))
    x = 26.0
    while x < 1056 + 16:
        dr.ellipse([x - 16, 0, x + 16, 32], fill=(255, 255, 255, 255))
        x += 52
    x = 82.0
    while x < 1056 + 24:
        dr.ellipse([x - 24, -16, x + 24, 32], fill=(255, 255, 255, 255))
        x += 124
    cap.save(ui("prop_snowcap.png"), optimize=True)
    # the carved pumpkin's candle glow (its two-stop radial)
    candle = Image.new("RGBA", (128, 128), (0, 0, 0, 0))
    px = candle.load()
    for y in range(128):
        for x in range(128):
            d = math.hypot(x - 63.5, y - 63.5) / 63.5
            if d >= 1.0:
                continue
            if d < 0.6:
                k = d / 0.6
                cr, cg, cb, ca = 255, 196 + (128 - 196) * k, 92 + (30 - 92) * k, 0.90 + (0.35 - 0.90) * k
            else:
                k = (d - 0.6) / 0.4
                cr, cg, cb, ca = 255, 128, 30, 0.35 * (1 - k)
            px[x, y] = (round(cr), round(cg), round(cb), round(ca * 255))
    candle.save(ui("prop_candle.png"), optimize=True)
    # the bottom card's rim light: a horizontal alpha profile
    rim = Image.new("RGBA", (512, 4), (255, 255, 255, 0))
    px = rim.load()
    for x in range(512):
        t = x / 511.0
        if t < 0.10:
            a = 0.0
        elif t < 0.74:
            a = (t - 0.10) / 0.64
        elif t < 0.96:
            a = 1.0 - 0.56 * (t - 0.74) / 0.22
        else:
            a = 0.44 * (1.0 - (t - 0.96) / 0.04)
        for y in range(4):
            px[x, y] = (255, 255, 255, round(a * 255))
    rim.save(ui("prop_rim.png"), optimize=True)
    # the illustrated props are android's own art: convert the
    # nodpi webps pixel-for-pixel. the sources are vendored
    # under tools/sky_sources/ so regeneration is reproducible
    # anywhere; an android tree, when one is at hand, is only
    # the fallback.
    res = None
    vendored = os.path.join(ROOT, "tools", "sky_sources")
    if os.path.isfile(os.path.join(vendored, "holiday_sleigh.webp")):
        res = vendored
    else:
        for cand in (KOTLIN, os.path.join(KOTLIN, "android") if KOTLIN else "",
                     os.path.expanduser("~/workspace/soulsync-mobile-app/android")):
            p = os.path.join(cand, "app", "src", "main", "res", "drawable-nodpi") if cand else ""
            if p and os.path.isfile(os.path.join(p, "holiday_sleigh.webp")):
                res = p
                break
    if res:
        for name in ("sleigh", "ornament_red", "ornament_blue", "lantern_1", "lantern_2",
                     "pumpkin_2", "pumpkin_3", "turkey_right", "turkey_left", "tree"):
            Image.open(os.path.join(res, "holiday_%s.webp" % name)).save(ui("prop_%s.png" % name), optimize=True)
        print("sky: prop art converted from", res)
    else:
        print("sky: WARNING android drawable-nodpi not found; prop art skipped")
    print("sky assets done")


def rating_star():
    # RatingStars.kt's starPath: the web's star (viewBox 24), drawn as a
    # path, not the Material glyph — so it is baked as a polygon here.
    # white on transparent, like the icons (tinted on the box).
    pts24 = [(12, 2.6), (14.9, 8.7), (21.5, 9.5), (16.6, 14.1),
             (17.9, 20.7), (12, 17.4), (6.1, 20.7), (7.4, 14.1),
             (2.5, 9.5), (9.1, 8.7)]
    big = 96 * 4
    k = big / 24.0
    im = Image.new("L", (big, big), 0)
    dr = ImageDraw.Draw(im)
    dr.polygon([(x * k, y * k) for x, y in pts24], fill=255)
    im = im.resize((96, 96), Image.LANCZOS)
    rgba = Image.new("RGBA", (96, 96), (255, 255, 255, 0))
    rgba.putalpha(im)
    rgba.save(out("images", "icons", "star_rating.png"), optimize=True)


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "--sky":
        sky()
    else:
        fonts()
        icons()
        rating_star()
        patches()
        masks()
        gradients()
        sheetpanel()
        pairing_assets()
        sky()
