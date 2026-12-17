"""pack_city.py: everything soul city needs on a roku, in two places.

1. the server pack (served from <server>/static/screensaver/roku/, fetched by
   the roku while the saver runs): the baked world tiles (bake_world.mjs),
   and every sprite cut from the web's own sheets at the size the web draws
   it, at two scales: fhd (1:1 scene pixels) and hd (2/3, for 720p rokus and
   for low-memory sticks). plus city.json, the pack's index.

2. the channel's own effects (images/city/ in this repo, shipped in the
   package because they are small and the offline scene needs them): the
   web's canvas gradients, glows and procedural shapes, baked into pngs
   here because a roku has no gradients, no blend modes and no paths.

usage:
  python tools/city/pack_city.py <soulsync checkout> <bake dir> <server pack dir> [<channel dir>]

needs pillow and numpy. the bake dir is bake_world.mjs's <out dir>.
"""

from __future__ import annotations

import json
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

HD = 2 / 3  # 720p rokus draw the 1080p scene at 2/3
SS = 4  # supersampling for procedural shapes

# ── colours ───────────────────────────────────────────────────────────


def rgba(color: str) -> tuple[float, float, float, float]:
    """'#rrggbb' or '#rrggbbaa' (the web's notation) to floats 0..1"""
    h = color.lstrip('#')
    r, g, b = (int(h[i : i + 2], 16) / 255 for i in (0, 2, 4))
    a = int(h[6:8], 16) / 255 if len(h) == 8 else 1.0
    return r, g, b, a


# ── a premultiplied float canvas, the parts of canvas 2d the web uses ─


class Canvas:
    def __init__(self, w: int, h: int, ox: float = 0, oy: float = 0):
        self.w, self.h = w, h
        self.ox, self.oy = ox, oy  # scene point drawn at pixel (0, 0)
        self.px = np.zeros((h, w, 4), np.float32)  # premultiplied rgba

    def _grid(self):
        ys, xs = np.mgrid[0 : self.h, 0 : self.w].astype(np.float32)
        return xs + 0.5 + self.ox, ys + 0.5 + self.oy

    def over(self, src: np.ndarray, alpha: float = 1.0):
        """source-over a premultiplied layer the canvas's size"""
        src = src * alpha
        self.px = src + self.px * (1 - src[..., 3:4])

    def fill(self, cover: np.ndarray, color):
        """cover (0..1 per pixel) filled with one colour, or a per-pixel colour array"""
        if isinstance(color, str):
            r, g, b, a = rgba(color)
            col = np.array([r * a, g * a, b * a, a], np.float32)
            layer = cover[..., None] * col
        else:
            layer = cover[..., None] * color
        self.over(layer)

    def glow(self, cx, cy, r, color, sx=1.0, sy=1.0, alpha=1.0):
        """ctx radial gradient color -> color@0 over radius r (scaled by sx, sy)"""
        xs, ys = self._grid()
        d = np.sqrt(((xs - cx) / (r * sx)) ** 2 + ((ys - cy) / (r * sy)) ** 2)
        cover = np.clip(1 - d, 0, 1) * alpha
        self.fill(cover, color)

    def _mask(self, draw_fn) -> np.ndarray:
        img = Image.new('L', (self.w * SS, self.h * SS), 0)
        draw_fn(ImageDraw.Draw(img), lambda x, y: ((x - self.ox) * SS, (y - self.oy) * SS))
        img = img.resize((self.w, self.h), Image.Resampling.BOX)
        return np.asarray(img, np.float32) / 255

    def oval(self, cx, cy, rx, ry, color, alpha=1.0):
        m = self._mask(lambda d, p: d.ellipse([*p(cx - rx, cy - ry), *p(cx + rx, cy + ry)], fill=255))
        self.fill(m * alpha, color)

    def poly(self, pts, color, alpha=1.0):
        m = self._mask(lambda d, p: d.polygon([p(x, y) for x, y in pts], fill=255))
        if isinstance(color, np.ndarray):
            self.fill(m * alpha, color)
        else:
            self.fill(m * alpha, color)

    def vwash(self, y0, y1, *colors) -> np.ndarray:
        """per-pixel premultiplied colours of a vertical linear gradient"""
        _, ys = self._grid()
        t = np.clip((ys - y0) / (y1 - y0), 0, 1)
        stops = [rgba(c) for c in colors]
        n = len(stops) - 1
        out = np.zeros((self.h, self.w, 4), np.float32)
        seg = np.minimum((t * n).astype(int), n - 1)
        f = t * n - seg
        for i in range(n):
            a, b = np.array(stops[i]), np.array(stops[i + 1])
            sel = seg == i
            mix = a + (b - a) * f[..., None]
            out[sel] = mix[sel]
        out[..., :3] *= out[..., 3:4]
        return out

    def image(self, img: Image.Image, x, y, w, h, alpha=1.0):
        """draw an rgba image into the box (scene coords)"""
        x0, y0 = x - self.ox, y - self.oy
        tw, th = max(1, round(w)), max(1, round(h))
        res = img.resize((tw, th), Image.Resampling.LANCZOS)
        layer = Image.new('RGBA', (self.w, self.h), (0, 0, 0, 0))
        px, py = round(x0), round(y0)
        # alpha_composite takes no negative offset: crop what hangs off the top/left
        res = res.crop((max(0, -px), max(0, -py), res.width, res.height))
        layer.alpha_composite(res, (max(0, px), max(0, py)))
        a = np.asarray(layer, np.float32) / 255
        a[..., :3] *= a[..., 3:4]
        self.over(a, alpha)

    def pil(self) -> Image.Image:
        px = self.px.copy()
        a = px[..., 3:4]
        px[..., :3] = np.where(a > 1e-6, px[..., :3] / np.maximum(a, 1e-6), 0)
        return Image.fromarray(np.clip(px * 255 + 0.5, 0, 255).astype(np.uint8), 'RGBA')


def save(img: Image.Image, path: Path):
    path.parent.mkdir(parents=True, exist_ok=True)
    img.save(path, optimize=True)


def both_scales(img: Image.Image, root: Path, rel: str) -> dict:
    """write fhd and hd copies, return the size the roku draws it at"""
    save(img, root / 'fhd' / rel)
    hd = img.resize((max(1, round(img.width * HD)), max(1, round(img.height * HD))), Image.Resampling.LANCZOS)
    save(hd, root / 'hd' / rel)
    return {'w': img.width, 'h': img.height}


def mirror(img: Image.Image) -> Image.Image:
    return img.transpose(Image.Transpose.FLIP_LEFT_RIGHT)


# ── the server pack ───────────────────────────────────────────────────


def pack_tiles(bake: Path, out: Path) -> list[dict]:
    meta = json.loads((bake / 'raw' / 'bake.json').read_text())
    tiles = []
    for m in meta['made']:
        img = Image.open(bake / 'raw' / m['file']).convert('RGBA')
        box = img.getchannel('A').point(lambda a: 255 if a > 2 else 0).getbbox()
        if not box:
            continue  # nothing on this layer here (water away from the bays)
        x0, y0, x1, y1 = box
        crop = img.crop(box)
        rel = f"tiles/{m['file']}"
        both_scales(crop, out, rel)
        tiles.append({'i': m['tile'], 'layer': m['layer'], 'variant': m['variant'], 'file': rel, 'x': x0, 'y': y0, 'w': x1 - x0, 'h': y1 - y0})
    return tiles


def cut(sheet: Image.Image, rect) -> Image.Image:
    sx, sy, sw, sh = rect
    return sheet.crop((sx, sy, sx + sw, sy + sh))


def sprite(img: Image.Image, width: float, out: Path, rel: str) -> dict:
    """the cutout at the width the web draws it (cutout(): height follows)"""
    h = width * img.height / img.width
    res = img.resize((max(1, round(width)), max(1, round(h))), Image.Resampling.LANCZOS)
    return both_scales(res, out, rel)


def pack_vehicle(sheet: Image.Image, rect, width: float, dir_: int, out: Path, rel: str) -> dict:
    """journey.ts traffic(): the car with its shadow, its pool of light on the
    road, its head- and tail-lights, baked as one sprite. the web draws it in
    a frame mirrored by -dir; the anchor is the car's ground point."""
    sx, sy, sw, sh = rect
    height = width * sh / sw
    # the car's local frame: x from -1.3w to 0.7w, y from -height-30 to +12
    left, right = -1.32 * width, 0.72 * width
    top, bottom = -height - 32, 12
    c = Canvas(math.ceil(right - left), math.ceil(bottom - top), left, top)
    c.oval(0, -2, width * 0.5, 6, '#09061699')
    c.glow(-width * 0.68, 0, width * 0.61, '#ffdc9649', 1, 0.075)
    c.image(cut(sheet, rect), -width / 2, -height, width, height)
    c.glow(-width * 0.46, -19, 40, '#ffeab899')
    c.oval(-width * 0.46, -19, 3, 3, '#fff5d3')
    c.glow(width * 0.46, -20, 21, '#ff414691')
    img = c.pil()
    ax = -left
    if -dir_ < 0:  # c.scale(-dir, 1) mirrors the dir > 0 lane
        img = mirror(img)
        ax = img.width - ax
    size = both_scales(img, out, rel)
    size.update({'ax': round(ax, 1), 'ay': round(-top, 1)})
    return size


def pack_sprites(checkout: Path, out: Path) -> dict:
    art = checkout / 'webui' / 'static' / 'screensaver'
    plan = json.loads((art / 'journey.json').read_text())
    sheets: dict[str, Image.Image] = {}

    def sheet(name):
        if name not in sheets:
            sheets[name] = Image.open(art / f'{name}.png').convert('RGBA')
        return sheets[name]

    s: dict = {}
    # traffic: every vehicle the deal can hand each lane
    lanes = plan['lanes']
    for li, lane in enumerate(lanes):
        d = 1 if lane['speed'] > 0 else -1
        for name in ('fleet', 'commuters', 'workday', 'visitors'):
            if name == 'visitors' and d < 0:
                continue  # visitors only pass in the dir > 0 lane
            for idx, rect in enumerate(plan[name]):
                width = lane['width'] * plan['sizes'][name][idx]
                rel = f'sprites/car-{li}-{name}-{idx}.png'
                s[f'car-{li}-{name}-{idx}'] = {'file': rel, **pack_vehicle(sheet(name), rect, width, d, out, rel)}
    # sky traffic (skyPass ids 0..3: jet, satellite, blimp, dragon), journey.ts skyTraffic()
    for i, rect in enumerate(plan['skyTraffic']):
        width = [118, 49, 184, 132][i]
        img = cut(sheet('parks'), rect if i != 3 else [1244, 752, 518, 110])
        rel = f'sprites/sky-{i}.png'
        s[f'sky-{i}'] = {'file': rel, **sprite(img, width, out, rel)}
    # the banner pass (city-life banner()): flying car, balloon, biplane
    for key, rect, width in (('cameo-car', plan['cameos'][1], 136), ('cameo-balloon', plan['cameos'][3], 78), ('biplane', plan['county'][5], 150)):
        sheet_name = 'county' if key == 'biplane' else 'cameos'
        rel = f'sprites/{key}.png'
        s[key] = {'file': rel, **sprite(cut(sheet(sheet_name), rect), width, out, rel)}
    # the ufo and the herd (city-life herd())
    rel = 'sprites/ufo.png'
    s['ufo'] = {'file': rel, **sprite(cut(sheet('county'), plan['county'][4]), 191, out, rel)}
    for idx in range(6):
        rect = plan['herd'][idx] if idx < 3 else plan['county'][idx - 3]
        img = cut(sheet('herd' if idx < 3 else 'county'), rect)
        size = [87, 81, 59, 89, 63, 84][idx]
        for flip in (False, True):
            rel = f'sprites/cow-{idx}{"-m" if flip else ""}.png'
            s[f'cow-{idx}{"-m" if flip else ""}'] = {'file': rel, **sprite(mirror(img) if flip else img, size, out, rel)}
    # street finds (streetFind()): curios then keepsakes from index 3
    n_curios = len(plan['curios'])
    for k in range(len(plan['find']['city'])):
        width = plan['curioSizes'][k]
        img = cut(sheet('curios'), plan['curios'][k]) if k < n_curios else cut(sheet('keepsakes'), plan['keepsakes'][k - n_curios + 3])
        rel = f'sprites/find-{k}.png'
        s[f'find-{k}'] = {'file': rel, **sprite(img, width, out, rel)}
    # the express (railway()): engine and coach
    rail = plan['railway']
    for key, rect, width in (('engine', rail['engine'], 356), ('coach', rail['coach'], 380)):
        rel = f'sprites/{key}.png'
        s[key] = {'file': rel, **sprite(cut(sheet('railway'), rect), width, out, rel)}
    # the castle hill: castle at 0.8 over its foothill at 0.91, one sprite.
    # both centre on `hill`; the castle's base sits 170 above the foothill's
    castle = cut(sheet('railway'), rail['castle'])
    foot = cut(sheet('parks'), plan['parks'][1])
    cw, ch = 1390, 1390 * castle.height / castle.width
    fw, fh = 1780, 1780 * foot.height / foot.width
    track = rail['track']
    top = min(track - 155 - ch, track + 15 - fh)
    c = Canvas(math.ceil(fw), math.ceil(track + 15 - top), -fw / 2, top)
    c.image(castle, -cw / 2, track - 155 - ch, cw, ch, alpha=0.8)
    c.image(foot, -fw / 2, track + 15 - fh, fw, fh, alpha=0.91)
    rel = 'sprites/castle.png'
    s['castle'] = {'file': rel, 'top': round(top, 1), **both_scales(c.pil(), out, rel)}
    # the cove cabin (stamp: left = cabin - 192, bottom = track + 6, width 1030)
    rel = 'sprites/cove.png'
    s['cove'] = {'file': rel, **sprite(Image.open(art / 'cove.png').convert('RGBA'), 1030, out, rel)}
    # the lighthouse (stamp light: left a - 134, bottom 712, width 324), the
    # liner (harbor: left a - 398, bottom 738, width 796), the sea serpent
    for key, width in (('light', 324), ('harbor', 796), ('serpent', 166)):
        rel = f'sprites/{key}.png'
        s[key] = {'file': rel, **sprite(Image.open(art / f'{key}.png').convert('RGBA'), width, out, rel)}
    # far planes: towers (parallax 0.56) and the ridge (both directions)
    towers = Image.open(art / 'towers.png').convert('RGBA')
    rel = 'sprites/towers.png'
    s['towers'] = {'file': rel, **sprite(towers, 1240, out, rel)}  # drawn up to 2470: the far plane is soft anyway
    ridge = Image.open(art / 'ridge.png').convert('RGBA')
    ridge = ridge.crop((32, 0, ridge.width - 32, ridge.height))
    for key, img in (('ridge', ridge), ('ridge-m', mirror(ridge))):
        rel = f'sprites/{key}.png'
        s[key] = {'file': rel, **sprite(img, 1170, out, rel)}  # drawn at 1860 / 2340
    cirrus = Image.open(art / 'cirrus.png').convert('RGBA')
    for key, img in (('cirrus', cirrus), ('cirrus-m', mirror(cirrus))):
        rel = f'sprites/{key}.png'
        s[key] = {'file': rel, **sprite(img, 680, out, rel)}
    return s


def noise(i: float) -> float:
    """city-life noise(), in doubles like the web (a roku's floats are single:
    its own sin() would roll different animals than the bake did)"""
    return (math.sin(i * 91.172) * 9283) % 1


def ramp_events(plan: dict, seed: int) -> dict:
    """what the bake decided that the roku must match: city-life herd()'s
    saucer visit, one per lap, on the bake's own lap (0)"""
    spacing, route = plan['block'], plan['route']
    out = {}
    for i, d in enumerate(route):
        if d != 'valley':
            continue
        if noise(i * 43 + seed + 7) >= 0.68:
            continue  # no visit this lap: the cow stays in the bake
        key = 0 * 5 + 3 + 0 + seed  # lap 0, field k = 1, first cow
        idx = key % 6
        out['herd'] = {
            'x': i * spacing + 1440 + 1030,  # u = x + 1440 k + 1030 + 126 n
            'y': round(851 + noise(key + 32) * 39, 2),
            'id': idx,
            'size': [87, 81, 59, 89, 63, 84][idx],
            'flip': key % 2 == 1,
            'district': i,
        }
    return out


def plan_subset(checkout: Path) -> dict:
    art = checkout / 'webui' / 'static' / 'screensaver'
    plan = json.loads((art / 'journey.json').read_text())
    keep = ('route', 'block', 'buffer', 'speed', 'lanes', 'railway', 'findPeriod', 'findStart', 'findDuration', 'coastOverlap', 'beaconPeriod', 'curioSizes', 'transitions', 'boatSizes', 'herd', 'lamps')
    sub = {k: plan[k] for k in keep}
    sub['find'] = plan['find']['city']
    sub['sizes'] = plan['sizes']
    sub['herdRects'] = [plan['herd'][i] if i < 3 else plan['county'][i - 3] for i in range(6)]
    return sub


# ── the channel's own effects (images/city/) ──────────────────────────


def effects(dest: Path) -> dict:
    """the canvas work the roku can't do, baked once. sizes are scene px."""
    e: dict = {}

    def put(name, img):
        save(img, dest / f'{name}.png')
        e[name] = {'w': img.width, 'h': img.height}

    # city(): the three sky washes, 0..965, stops spread over 0..825.
    # a roku stretches a 4 px column across the screen
    for name, colors in (
        ('wash-base', ('#23305770', '#5e568aa0', '#f2969dc0', '#ffc393')),
        ('wash-day', ('#407bab', '#91c3da', '#ffe2c0')),
        ('wash-cloud', ('#444963', '#99a1b0')),
    ):
        c = Canvas(4, 965)
        c.over(c.vwash(0, 825, *colors))
        put(name, c.pil())
    # festive.ts marquee(): the theater board's warm wash, top to bottom;
    # stretched over the board (SoulCity.brs scMarquee)
    c = Canvas(4, 64)
    c.over(c.vwash(0, 64, '#ffe6b4', '#fff9e4', '#ffedc9'))
    put('marquee', c.pil())
    # the engine's two-colour sky (skyAt): a white fade the roku tints with
    # the hour's top colour over a rectangle of its bottom colour
    c = Canvas(4, 1080)
    c.over(c.vwash(0, 1080, '#ffffffff', '#ffffff00'))
    put('fade', c.pil())
    # a plain radial glow, tinted per use (blendColor) like the web's glow()
    c = Canvas(128, 128, -64, -64)
    c.glow(0, 0, 64, '#ffffff')
    put('glow', c.pil())
    # the sun and the moon with their halos (city(): disc 63, halo 194)
    for name, day in (('sun', True), ('moon', False)):
        c = Canvas(388, 388, -194, -194)
        c.glow(0, 0, 194, '#ffb0578a' if day else '#fbe8cd48')
        disc = Canvas(388, 388, -194, -194)
        grad = disc.vwash(-64, 64, '#fffbef', '#ff9966' if day else '#ffe3c0')
        m = disc._mask(lambda d, p: d.ellipse([*p(-63, -63), *p(63, 63)], fill=255))
        if not day:
            cut_ = disc._mask(lambda d, p: d.ellipse([*p(-23 - 60, -13 - 60), *p(-23 + 60, -13 + 60)], fill=255))
            m = m * (1 - cut_)
        disc.fill(m, grad)
        if not day:
            for k in range(1, 32):
                a = k * 2.4
                r = 57 * math.sqrt(hashf(k))
                spot = Canvas(388, 388, -194, -194)
                spot.oval(r * math.cos(a), r * math.sin(a), 3 + hashf(k + 6) * 9, 3 + hashf(k + 6) * 8, '#77599916')
                spot.px *= m[..., None]
                disc.over(spot.px)
        c.over(disc.px)
        put(name, c.pil())
    # the three rolling hills (city(): j = 0..2). the web's sum of sines
    # never repeats; the roku tiles one period, so the wavelengths are
    # rounded to divide 1596 (254*tau = 1596 exactly; 77*tau 484 -> 532;
    # 18*tau 113 -> 114). same shape, same amplitude, a 1596 px loop
    period = 1596
    for j, color in enumerate(('#60517b', '#443761', '#2b2848')):
        top = 625 + j * 80 - 77 - 29 - 7 - 2
        c = Canvas(period, 980 - top, 0, top)
        pts = [(0, 980)]
        for u in range(0, period + 1, 4):
            y = 625 + j * 80 + math.sin(2 * math.pi * u / period + j) * 77 + math.sin(2 * math.pi * u / 532) * 29 + math.sin(2 * math.pi * u / 114) * 7
            pts.append((u, y))
        pts.append((period, 980))
        c.poly(pts, color)
        img = c.pil()
        put(f'hill-{j}', img)
        e[f'hill-{j}']['top'] = top
    # lamp light, one per lamp kind (road(): the cone, the halo, the pool)
    tops = []
    for kind, (base, sc) in enumerate(zip((710, 665, 809), (0.209, 0.255, 0.48))):
        top = 957 - base * sc
        tops.append(top)
        c = Canvas(270, math.ceil(1070 - (top - 60)), -135, top - 60)
        sy = (992 - top) / 130
        c.glow(0, top + 53 * sy, 94, '#ffb95724', 1, sy)
        cone = c.vwash(top, 997, '#ffce834a', '#ffb56109')
        c.poly([(-7, top), (7, top), (125, 994), (-125, 994)], cone)
        c.oval(0, top, 5, 4, '#fff2ba')
        c.glow(0, 966, 123, '#ffcc795c', 1, 0.17)
        c.glow(0, top, 58, '#ffd98aab')
        c.glow(0, 968, 98, '#ffae583c')
        put(f'lamp-{kind}', c.pil())
        e[f'lamp-{kind}'].update({'top': round(top - 60, 1)})
    # the lighthouse beam (bay(): a wedge, bright at the lamp, gone at 1)
    c = Canvas(512, 160, 0, -80)
    xs, ys = c._grid()
    fade = np.interp(xs / 512, [0, 0.8, 1], [0xC9 / 255, 0x3A / 255, 0])
    col = np.zeros((c.h, c.w, 4), np.float32)
    base = np.array(rgba('#fff6bd')[:3], np.float32)
    col[..., :3] = base * fade[..., None]
    col[..., 3] = fade
    c.poly([(0, -3), (512, -80), (512, 80), (0, 3)], col)
    put('beam', c.pil())
    # the saucer's tractor beam (herd(): 30 wide at the ship, 164 at the cow)
    c = Canvas(168, 320, -84, 0)
    wash = c.vwash(0, 320, '#70ffed90', '#acffd430')
    c.poly([(-15, 0), (15, 0), (82, 320), (-82, 320)], wash)
    c.oval(0, 316, 82, 10, '#aeffd880')
    put('tractor', c.pil())
    # one goose (migration(): a 2 px stroke through five points, wings up)
    c = Canvas(24, 10, -12, -5)
    pts = [(-10, -3), (-4, -2), (0, 2), (5, -2), (11, -3)]
    for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
        steps = 8
        for k in range(steps + 1):
            f = k / steps
            c.oval(x0 + (x1 - x0) * f, y0 + (y1 - y0) * f, 1, 1, '#28203d')
    put('bird', c.pil())
    # stars (the engine's two star layers, 90 + 50), one screen's worth
    # a 480 x 336 field the roku repeats 4 x 2 over the upper sky
    c = Canvas(480, 336)
    rnd = np.random.default_rng(11)
    for count, size in ((12, 1.2), (7, 1.6)):
        for _ in range(count):
            x, y = rnd.uniform(0, 480), rnd.uniform(0, 336)
            c.oval(x, y, size / 2, size / 2, '#ffffff', alpha=float(rnd.uniform(0.35, 0.9)))
    put('stars', c.pil())
    return e


def pad(checkout: Path, out: Path) -> str | None:
    """the city's mood (audio.ts), rendered once: the scene's chords, each
    note two triangle voices detuned -4 and +3 cents, 9 s a chord with
    2.5 s crossfades, through a 900 Hz lowpass, at the web's ceiling
    (0.055 x the scene's volume). one 36 s loop; the score's motifs are
    not in it. a wav, since a roku plays pcm without a decoder"""
    import wave

    art = checkout / 'webui' / 'static' / 'screensaver'
    scenes = json.loads((art / 'manifest.json').read_text())['scenes']
    city = next((sc for sc in scenes if sc.get('id') == 'city'), None)
    if not city or not city.get('audio'):
        return None
    audio = city['audio']
    chords = audio['chords']
    rate, chord_s, fade_s = 22050, 9.0, 2.5
    total = int(rate * chord_s * len(chords))
    t = np.arange(total + int(rate * fade_s)) / rate
    mix = np.zeros_like(t)
    for at, freqs in enumerate(chords):
        start = at * chord_s
        env = np.clip((t - start) / fade_s, 0, 1) * np.clip((start + chord_s + fade_s - t) / fade_s, 0, 1)
        env[t < start] = 0
        tone = np.zeros_like(t)
        for f in freqs:
            for cents in (-4, 3):
                ph = (f * 2 ** (cents / 1200) * t) % 1
                tone += 4 * np.abs(ph - 0.5) - 1  # triangle
        mix += tone * env
    # the last chord's fade-out lands on the loop's start
    tail = mix[total:]
    mix = mix[:total]
    mix[: len(tail)] += tail
    # a two-pole lowpass at 900 hz, q 0.4 (the web's biquad)
    w0 = 2 * math.pi * 900 / rate
    alpha = math.sin(w0) / (2 * 0.4)
    b0, b1, b2 = (1 - math.cos(w0)) / 2, 1 - math.cos(w0), (1 - math.cos(w0)) / 2
    a0, a1, a2 = 1 + alpha, -2 * math.cos(w0), 1 - alpha
    y = np.zeros_like(mix)
    x1 = x2 = y1 = y2 = 0.0
    for n in range(2):  # twice round so the loop's start has settled
        for i, x in enumerate(mix):
            v = (b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2) / a0
            x2, x1, y2, y1 = x1, x, y1, v
            y[i] = v
    y *= 0.055 * float(audio.get('volume', 0.5))
    pcm = np.clip(y * 32767, -32768, 32767).astype('<i2')
    rel = 'audio/city-pad.wav'
    (out / 'audio').mkdir(parents=True, exist_ok=True)
    with wave.open(str(out / rel), 'wb') as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(rate)
        wf.writeframes(pcm.tobytes())
    return rel


def hashf(i: float) -> float:
    return (math.sin(i * 73.41 + 97) * 19373) % 1


def main(argv):
    if len(argv) < 4:
        print(__doc__)
        return 2
    checkout, bake, out = Path(argv[1]), Path(argv[2]), Path(argv[3])
    channel = Path(argv[4]) if len(argv) > 4 else Path(__file__).resolve().parents[2]
    meta = json.loads((bake / 'raw' / 'bake.json').read_text())
    pack = {
        'version': 1,
        'tile': meta['tile'],
        'tiles': meta['tiles'],
        'seed': meta['seed'],
        'frozen': meta['frozen'],
        'plan': plan_subset(checkout),
        'events': ramp_events(json.loads((checkout / 'webui/static/screensaver/journey.json').read_text()), meta['seed']),
        'layers': pack_tiles(bake, out),
        'sprites': pack_sprites(checkout, out),
        'audio': pad(checkout, out),
    }
    (out / 'city.json').write_text(json.dumps(pack, separators=(',', ':')))
    fx = effects(channel / 'images' / 'city')
    (channel / 'images' / 'city' / 'effects.json').write_text(json.dumps(fx, indent=1))
    total = sum(p.stat().st_size for p in out.rglob('*') if p.is_file())
    print(f"packed {len(pack['layers'])} tiles, {len(pack['sprites'])} sprites, {total / 1e6:.1f} MB in {out}")
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
