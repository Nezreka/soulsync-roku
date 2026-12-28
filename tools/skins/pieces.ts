/**
 * the skins' stages cut into pieces a roku can put together: what stands still
 * as one picture, and each thing that moves as its own. drawn with the web
 * player's own code (soulsync, webui/src/routes/player/-skins), so a needle is
 * over the same groove here.
 *
 * a piece has a layer for each colour a skin can change. the web only ever
 * mixes those with black and white, so every pixel is so much of this colour,
 * so much of that one and the rest: export.mjs reads the shares off by painting
 * it with one colour white and the others black. tinted and laid over each
 * other the layers give the same picture back.
 */

import { alpha, BLACK, darker, lighter, type Rgba, WHITE } from '@skins/color';
import { vinyl } from '@skins/decks';
import { around, cover, disc, hoop, linear, type Pen, polar, radial, rounded, shade, slab, stroke, vuPlate, vuShape } from '@skins/pen';
import { SHELF } from '@skins/shelf';
import { dial, knob, radio } from '@skins/stages/meters';
import { base, rainbow } from '@skins/stages/round';
import { bigReel, body, hub, machine, run, shell } from '@skins/stages/tape';
import { arm, deck, record, shape } from '@skins/stages/vinyl';

export { SHELF };

export interface Fake {
  skin: { parts: Record<string, string> };
  light: boolean;
  ground: Rgba;
  part(name: string, otherwise: string): Rgba;
  key: string;
}
export interface Piece {
  name: string;
  w: number;
  h: number;
  /** the colours of the skin that are in it */
  parts: string[];
  /** where it's put, and the point it turns around, in its own picture */
  at: [number, number];
  pivot?: [number, number];
  /** which way a colour that isn't mixed but chosen goes (luminance) */
  bright?: boolean;
  /** drawn half as big, shown twice */
  half?: boolean;
  /** not cropped: other things count on its size */
  whole?: boolean;
  paint(g: Pen, look: Fake): void;
}

const S = 800;
const scene = (look: Fake, over = {}) => ({ look, title: '', artist: '', art: null, playing: true, at: 0, off: false, held: false, duration: 0, wave: [], live: true, lean: { x: 0, y: 0 }, ...over }) as never;
const clear: Rgba = [0, 0, 0, 0];

/** the meters of a deck: plates, one needle, and what's over the needles */
function meters(name: string, x: number, y: number, boxes: { x: number; y: number; w: number; h: number }[], parts: [string, string, string]): Piece[] {
  // the glass has an edge that lies half outside its box
  const rim = 3;
  const w = Math.max(...boxes.map((b) => b.x + b.w)) + rim * 2;
  const h = Math.max(...boxes.map((b) => b.y + b.h)) + rim * 2;
  const face = (look: Fake) => ({ face: look.part(parts[0], ''), mark: look.part(parts[1], ''), needle: look.part(parts[2], '') });
  const b = boxes[0];
  const m = vuShape({ ...b, x: 0, y: 0 });
  const long = m.reach * 1.04;
  const from = b.h * 0.176;
  return [
    { name: `${name}-plates`, w, h, parts, at: [x - rim, y - rim], paint: (g, look) => (g.translate(rim, rim), boxes).forEach((one, i) => vuPlate(g, one, face(look), i ? 'RIGHT' : 'LEFT')) },
    {
      // pointing to the right, turned by the level
      name: `${name}-hand`, w: Math.ceil(long + 16), h: 40, parts: [parts[2]], at: [0, 0], pivot: [8, 20],
      paint: (g, look) => {
        stroke(g, 8 + from, 24, 8 + long, 24, b.h * 0.018, alpha(BLACK, 0.22), 'round');
        stroke(g, 8 + from, 20, 8 + long, 20, b.h * 0.014, look.part(parts[2], ''), 'round');
      },
    },
    {
      name: `${name}-glass`, w, h, parts: [parts[1]], at: [x - rim, y - rim],
      paint: (g, look) => {
        g.translate(rim, rim);
        for (const one of boxes) {
          const v = vuShape(one);
          g.save();
          rounded(g, one.x, one.y, one.w, one.h, one.h * 0.07);
          g.clip();
          disc(g, v.x, v.y, one.h * 0.17, darker(look.part(parts[1], ''), 0.2));
          g.restore();
          slab(g, one.x, one.y, one.w, one.h, one.h * 0.07, linear(g, one.x, one.y, one.x + one.w, one.y + one.h, [[0, alpha(WHITE, 0.2)], [0.38, alpha(WHITE, 0.03)], [1, alpha(WHITE, 0)]]), { wide: v.line * 1.4, paint: alpha(BLACK, 0.35) });
        }
      },
    },
  ];
}
const pair = (w: number, h: number) => {
  const gap = w * 0.03;
  const wide = (w - gap) / 2;
  return [{ x: 0, y: 0, w: wide, h }, { x: wide + gap, y: 0, w: wide, h }];
};
/** where a needle turns and how far it goes, for each box */
const turns = (x: number, y: number, boxes: { x: number; y: number; w: number; h: number }[]) =>
  boxes.map((b) => { const v = vuShape(b); return { x: x + v.x, y: y + v.y, bx: x + b.x, by: y + b.y, bw: b.w, bh: b.h }; });

// ── the turntable ────────────────────────────────────────────────────
const D = deck(S);
const LABEL = D.r * 0.36;
const box = (r: number) => Math.ceil(r * 2);
const table: Piece[] = [false, true].map((bright) => ({
  name: bright ? 'vinyl-white' : 'vinyl-deck', w: S, h: S, parts: ['record', 'plate'], at: [0, 0] as [number, number], bright,
  paint: (g: Pen, look: Fake) => record(g, S, scene({ ...look, light: bright })),
}));
const armLong = vinyl.ARM * D.r;
table.push(
  { name: 'vinyl-pin', w: box(LABEL + 2), h: box(LABEL + 2), parts: [], at: [D.x - LABEL - 2, D.y - LABEL - 2], paint: (g) => {
    const c = LABEL + 2;
    hoop(g, c, c, LABEL, 1, alpha(BLACK, 0.35));
    disc(g, c, c, LABEL * 0.104, alpha(BLACK, 0.55));
    disc(g, c, c, LABEL * 0.072, linear(g, c - LABEL * 0.07, c - LABEL * 0.07, c + LABEL * 0.07, c + LABEL * 0.07, [[0, [241, 241, 241, 1]], [1, [142, 142, 146, 1]]]));
  } },
  // the ring where the needle runs, made smaller as it goes in
  { name: 'vinyl-ring', w: box(D.r), h: box(D.r), parts: ['accent'], at: [0, 0], paint: (g, look) => hoop(g, D.r, D.r, D.r - 2, 2.4, look.part('accent', '')) },
  { name: 'vinyl-foot', w: 130, h: 130, parts: ['arm'], at: [D.px - 65, D.py - 65], paint: (g, look) => {
    const r = D.r; const m = look.part('arm', '');
    disc(g, 65 + r * 0.02, 65 + r * 0.03, r * 0.17, alpha(BLACK, 0.35));
    disc(g, 65, 65, r * 0.16, linear(g, 65 - r * 0.16, 65 - r * 0.16, 65 + r * 0.16, 65 + r * 0.16, [[0, darker(m, 0.1)], [1, darker(m, 0.62)]]));
  } },
  { name: 'vinyl-shadow', w: Math.ceil(armLong * 1.1 + 130), h: 140, parts: [], at: [0, 0], pivot: [120, 70], paint: (g) => { g.translate(120, 70); shape(g, D.r, armLong, alpha(BLACK, 0.3), null); } },
  { name: 'vinyl-arm', w: Math.ceil(armLong * 1.1 + 130), h: 140, parts: ['arm'], at: [0, 0], pivot: [120, 70], paint: (g, look) => {
    const m = look.part('arm', ''); const r = D.r;
    g.translate(120, 70);
    shape(g, r, armLong, linear(g, 0, -r * 0.025, 0, r * 0.025, [[0, lighter(m, 0.4)], [0.5, m], [1, darker(m, 0.35)]]), m);
    disc(g, 0, 0, r * 0.085, linear(g, -r * 0.08, -r * 0.08, r * 0.08, r * 0.08, [[0, lighter(m, 0.5)], [1, darker(m, 0.3)]]));
  } },
);

// ── the cassette ─────────────────────────────────────────────────────
const C = shell(S);
const TAPE_Y = Math.round((S - (C.h + S * 0.05 + 240)) / 2);
const CM = pair(S, 240);
const CMY = Math.round(TAPE_Y + C.h + S * 0.05);
const tape: Piece[] = [
  { name: 'tape-body', w: S + 8, h: Math.ceil(C.h + 16), parts: ['shell', 'label', 'lines'], at: [0, TAPE_Y], paint: (g, look) => {
    slab(g, C.w * 0.006, C.h * 0.02, C.w, C.h, C.w * 0.028, alpha(BLACK, 0.35));
    body(g, C, look as never);
  } },
  { name: 'tape-window', w: Math.ceil(C.window.w + 2), h: Math.ceil(C.window.h + 2), parts: ['window'], at: [C.window.x, TAPE_Y + C.window.y], paint: (g, look) => slab(g, 0, 0, C.window.w, C.window.h, S * 0.02, look.part('window', '')) },
  { name: 'tape-wound', w: box(C.full), h: box(C.full), parts: [], at: [0, 0], paint: (g) => {
    disc(g, C.full, C.full, C.full, [59, 36, 23, 1]);
    for (let q = C.full; q > C.hub * 1.25; q -= S * 0.007) hoop(g, C.full, C.full, q, S * 0.0022, alpha(WHITE, 0.055));
  } },
  { name: 'tape-frame', w: Math.ceil(C.window.w + 2), h: Math.ceil(C.window.h + 2), parts: ['shell', 'label', 'lines'], at: [C.window.x, TAPE_Y + C.window.y], paint: (g, look) => {
    g.save();
    g.translate(-C.window.x, -C.window.y);
    body(g, C, look as never);
    g.restore();
    g.globalCompositeOperation = 'destination-out';
    slab(g, 0, 0, C.window.w, C.window.h, S * 0.02, WHITE);
    g.globalCompositeOperation = 'source-over';
  } },
  { name: 'tape-hub', w: 90, h: 90, parts: ['reel'], at: [0, 0], pivot: [45, 45], paint: (g, look) => hub(g, 45, 45, C.hub, look.part('reel', ''), 0) },
  { name: 'tape-shine', w: Math.ceil(C.window.w + 4), h: Math.ceil(C.window.h + 4), parts: [], at: [C.window.x - 2, TAPE_Y + C.window.y - 2], paint: (g) => {
    const b = C.window;
    slab(g, 2, 2, b.w, b.h, S * 0.02, linear(g, 2, 2, b.w, b.h, [[0, alpha(WHITE, 0.18)], [0.4, alpha(WHITE, 0)]]), { wide: 1.4, paint: alpha(BLACK, 0.45) });
  } },
  ...meters('tape', 0, CMY, CM, ['label', 'pen', 'lines']),
];

// ── the studio machine ───────────────────────────────────────────────
const RW = 784;
const RX = 8;
const RR = RW * 0.23;
const CORE = RR * 0.34;
const RM = pair(RW * 0.88, S * 0.265);
const RMX = RX + RW * 0.06;
const RMY = S * 0.685;
const reel: Piece[] = [
  { name: 'reel-deck', w: S, h: S, parts: ['plate'], at: [0, 0], paint: (g, look) => {
    g.translate(RX, 0);
    slab(g, 0, S * 0.012, RW, S * 0.988, RW * 0.045, alpha(BLACK, 0.35));
    machine(g, RW, S, look as never);
  } },
  { name: 'reel-heads', w: S, h: 100, parts: ['reel', 'tape'], at: [0, 410], paint: (g, look) => {
    g.translate(RX, -410);
    // without the two slanted runs, those move
    const y = RW * 0.585;
    run(g, RW, look as never, { x: RW * 0.182, y, r: 0 }, { x: RW * 0.818, y, r: 0 }, 0, 0);
  } },
  { name: 'reel-back', w: box(RR * 1.2), h: box(RR * 1.2), parts: ['reel'], at: [0, 0], paint: (g, look) => {
    const c = RR * 1.2;
    shade(g, c, c, RR, 0.4);
    disc(g, c, c, RR, alpha(darker(look.part('reel', ''), 0.55), 0.55));
  } },
  { name: 'reel-wound', w: box(RR * 0.94), h: box(RR * 0.94), parts: ['tape'], at: [0, 0], paint: (g, look) => {
    const c = RR * 0.94;
    disc(g, c, c, c, look.part('tape', ''));
    for (let q = c; q > CORE; q -= RR * 0.035) hoop(g, c, c, q, 1, alpha(WHITE, 0.05));
  } },
  { name: 'reel-arms', w: box(RR + 3), h: box(RR + 3), parts: ['reel'], at: [0, 0], pivot: [RR + 3, RR + 3], paint: (g, look) => {
    const c = RR + 3;
    // the tape behind it is a piece of its own. the light on the metal turns with it here
    const flat = { ...look, part: (n: string, o: string) => (n === 'tape' ? clear : look.part(n, o)) };
    const own = document.createElement('canvas');
    own.width = own.height = box(c);
    const p = own.getContext('2d')!;
    bigReel(p, { x: c, y: c, r: RR }, CORE, 0, 0, flat as never);
    g.save();
    g.globalCompositeOperation = 'source-over';
    // only the arms and the core: what's behind them is reel-back's
    armsOnly(g, c);
    g.drawImage(own, 0, 0);
    g.restore();
    hoop(g, c, c, RR, RR * 0.014, darker(look.part('reel', ''), 0.35));
  } },
  ...meters('reel', RMX, RMY, RM, ['face', 'mark', 'needle']),
];
function armsOnly(g: Pen, c: number) {
  const half = 0.8;
  const near = half * 0.62;
  g.beginPath();
  g.arc(c, c, RR, 0, Math.PI * 2);
  g.closePath();
  for (let i = 0; i < 3; i++) {
    const a = (i * 2 * Math.PI) / 3;
    const [sx, sy] = polar(c, c, RR * 0.9, a - half);
    g.moveTo(sx, sy);
    g.arc(c, c, RR * 0.9, a - half, a + half);
    g.arc(c, c, CORE * 1.2, a + near, a - near, true);
    g.closePath();
  }
  g.clip('evenodd');
}

// ── the disc ─────────────────────────────────────────────────────────
const DR = S / 2 - 6;
const cd: Piece[] = [
  { name: 'disc-plate', w: S, h: S, parts: ['disc'], at: [0, 0], paint: (g, look) => {
    const c = look.part('disc', '');
    shade(g, 400, 400, DR, 0.5, 1.05);
    disc(g, 400, 400, DR, linear(g, 400 - DR, 400 - DR, 400 + DR, 400 + DR, [[0, lighter(c, 0.35)], [0.5, c], [1, darker(c, 0.18)]]));
  } },
  // the colours light breaks into are soft: half the size will do. a printed disc has them fainter
  { name: 'disc-light', w: S / 2, h: S / 2, half: true, parts: ['shine'], at: [0, 0], paint: (g, look) => rainbow(g, 200, 200, (DR * 0.956) / 2, 0, 0.5, look.part('shine', '')) },
  { name: 'disc-hub', w: S, h: S, parts: ['disc', 'ground'], at: [0, 0], paint: (g, look) => {
    const c = look.part('disc', '');
    disc(g, 400, 400, DR * 0.3, alpha(c, 0.92));
    hoop(g, 400, 400, DR * 0.3, 1, alpha(WHITE, 0.35));
    hoop(g, 400, 400, DR * 0.21, DR * 0.02, darker(c, 0.12));
    disc(g, 400, 400, DR * 0.115, look.part('ground', ''));
    hoop(g, 400, 400, DR * 0.115, 1.2, alpha(BLACK, 0.35));
  } },
];

// ── two big needles ──────────────────────────────────────────────────
const PAD = S * 0.045;
const VH = (S - PAD * 3) / 2;
const VB = [{ x: 0, y: 0, w: S - PAD * 2, h: VH }, { x: 0, y: PAD + VH, w: S - PAD * 2, h: VH }];
const big: Piece[] = [
  { name: 'meters-case', w: S, h: S, parts: ['case'], at: [0, 0], paint: (g, look) => {
    const c = look.part('case', '');
    slab(g, 0.5, 0.5, S - 1, S - 1, S * 0.05, linear(g, 0, 0, 0, S, [[0, lighter(c, 0.12)], [0.5, c], [1, darker(c, 0.3)]]), { wide: 1, paint: alpha(WHITE, 0.1) });
  } },
  ...meters('meters', PAD, PAD, VB, ['face', 'mark', 'needle']),
];

// ── the radio ────────────────────────────────────────────────────────
const T = dial(S, S);
const EYE = Math.ceil(T.knob.r * 0.86 * 1.16 + 2);
const EYES = 12;
const EYE_WIDE = 4;
const tuner: Piece[] = [
  { name: 'tuner-case', w: S, h: Math.ceil(T.tall + 2), parts: ['case', 'face'], at: [0, T.top], paint: (g, look) => {
    g.translate(0, -T.top);
    slab(g, 0, T.top + T.tall * 0.014, S, T.tall * 0.986, S * 0.06, alpha(BLACK, 0.35));
    const bare = { ...look, part: (n: string, o: string) => (n === 'mark' ? clear : look.part(n, o)) };
    radio(g, S, T, bare as never, scene(look));
  } },
  { name: 'tuner-needle', w: 24, h: Math.ceil(T.glass.h), parts: ['needle'], at: [0, T.glass.y], pivot: [12, 0], paint: (g, look) => {
    const c = look.part('needle', ''); const h = T.glass.h;
    stroke(g, 12, h * 0.1, 12, h * 0.9, S * 0.018, alpha(c, 0.35), 'round');
    stroke(g, 12, h * 0.07, 12, h * 0.93, S * 0.006, c, 'round');
  } },
  { name: 'tuner-shine', w: Math.ceil(T.glass.w), h: Math.ceil(T.glass.h), parts: [], at: [T.glass.x, T.glass.y], paint: (g) =>
    slab(g, 0, 0, T.glass.w, T.glass.h, S * 0.02, linear(g, 0, 0, T.glass.w, T.glass.h, [[0, alpha(WHITE, 0.24)], [0.36, alpha(WHITE, 0)]])) },
  { name: 'tuner-dark', w: Math.ceil(T.glass.w), h: Math.ceil(T.glass.h), parts: [], at: [T.glass.x, T.glass.y], paint: (g) => slab(g, 0, 0, T.glass.w, T.glass.h, S * 0.02, alpha(BLACK, 0.45)) },
  { name: 'tuner-eye', w: EYE * 2 * EYE_WIDE, h: (EYE * 2 * EYES) / EYE_WIDE, whole: true, parts: [], at: [T.eye.x - EYE, T.eye.y - EYE], paint: (g) => {
    for (let i = 0; i < EYES; i++) eye(g, EYE + (i % EYE_WIDE) * EYE * 2, EYE + Math.floor(i / EYE_WIDE) * EYE * 2, T.knob.r * 0.86, i / (EYES - 1));
  } },
  { name: 'tuner-knob', w: Math.ceil(T.knob.r * 2.4), h: Math.ceil(T.knob.r * 2.4), parts: ['case'], at: [T.knob.x - T.knob.r * 1.2, T.knob.y - T.knob.r * 1.2], paint: (g, look) => {
    const { r } = T.knob; const c = look.part('case', ''); const x = r * 1.2;
    shade(g, x, x, r, 0.5);
    const face = (from: number, to: number) => linear(g, x - r, x - r, x + r, x + r, [[0, lighter(c, from)], [1, darker(c, to)]]);
    disc(g, x, x, r, face(0.55, 0.2));
    disc(g, x, x, r * 0.8, face(0.38, 0.05));
  } },
  { name: 'tuner-turn', w: box(T.knob.r + 2), h: box(T.knob.r + 2), parts: [], at: [0, 0], pivot: [T.knob.r + 2, T.knob.r + 2], paint: (g) => {
    const { r } = T.knob; const c = r + 2;
    for (let i = 0; i < 36; i++) {
      const a = (i * Math.PI) / 18;
      stroke(g, ...polar(c, c, r * 0.9, a), ...polar(c, c, r * 0.99, a), r * 0.035, alpha(BLACK, 0.3));
    }
    stroke(g, ...polar(c, c, r * 0.48, -Math.PI / 2), ...polar(c, c, r * 0.72, -Math.PI / 2), r * 0.07, alpha(WHITE, 0.85), 'round');
  } },
];
function eye(g: Pen, x: number, y: number, r: number, level: number) {
  disc(g, x, y, r * 1.16, [10, 10, 10, 1]);
  disc(g, x, y, r, [6, 20, 12, 1]);
  const dark = ((150 - 138 * level) * Math.PI) / 180;
  const green: Rgba = [75, 255, 154, 1];
  g.beginPath();
  g.moveTo(x, y);
  g.arc(x, y, r * 0.92, Math.PI / 2 + dark / 2, Math.PI / 2 + 2 * Math.PI - dark / 2);
  g.closePath();
  g.fillStyle = radial(g, x, y, r, [[0, alpha(green, 0.95)], [1, alpha(green, 0.55)]]);
  g.fill();
  disc(g, x, y, r * 0.34, [5, 5, 5, 1]);
  hoop(g, x, y, r, 1.4, alpha(WHITE, 0.1));
}

// ── the ring around the cover ────────────────────────────────────────
const OR = S * 0.395;
const OW = S * 0.014;
const OC = S * 0.33;
const orbit: Piece[] = [
  { name: 'orbit-shade', w: S, h: S, parts: [], at: [0, 0], paint: (g) => shade(g, 400, 400 + S * 0.008, OC, 0.4, 1.1) },
  { name: 'orbit-ring', w: box(OR + 8), h: box(OR + 8), parts: ['ink'], at: [400 - OR - 8, 400 - OR - 8], paint: (g, look) => hoop(g, OR + 8, OR + 8, OR, OW, look.part('ink', '')) },
  // the right half of the way round: two of these, turned behind an edge, are any part of it
  { name: 'orbit-half', w: box(OR + 8), h: box(OR + 8), parts: ['accent'], at: [0, 0], pivot: [OR + 8, OR + 8], paint: (g, look) => {
    g.beginPath(); g.rect(OR + 8, 0, OR + 8, box(OR + 8)); g.clip();
    hoop(g, OR + 8, OR + 8, OR, OW, look.part('accent', ''));
  } },
  // what's heard: a bar with round ends, as long as it's loud
  { name: 'orbit-ray', w: 40, h: 8, parts: ['accent'], at: [0, 0], paint: (g, look) => stroke(g, 4, 4, 36, 4, 7, look.part('accent', ''), 'round') },
  { name: 'orbit-knob', w: 36, h: 36, parts: ['ink'], at: [0, 0], pivot: [18, 18], paint: (g, look) => disc(g, 18, 18, S * 0.021, look.part('ink', '')) },
];

// ── the snow globe ───────────────────────────────────────────────────
const GW = 720;
const GX = 40;
const GR = GW * 0.46;
const globe: Piece[] = [
  { name: 'globe-base', w: S, h: S, parts: ['base'], at: [0, 0], paint: (g, look) => { g.translate(GX, 0); base(g, GW, S, look.part('base', '')); } },
  { name: 'globe-glass', w: box(GR + 4), h: box(GR + 4), parts: [], at: [400 - GR - 4, -4], paint: (g) => {
    const x = GR + 4; const y = GR + 4; const r = GR;
    disc(g, x, y, r * 0.97, radial(g, x, y, r * 0.97, [[0, alpha(BLACK, 0)], [0.62, alpha(BLACK, 0)], [0.9, alpha(BLACK, 0.2)], [1, alpha(BLACK, 0.52)]]));
    hoop(g, x, y, r * 0.975, 1.6, alpha(WHITE, 0.34));
    disc(g, x - r * 0.42, y - r * 0.5, r * 0.4, radial(g, x - r * 0.42, y - r * 0.5, r * 0.4, [[0, alpha(WHITE, 0.46)], [1, alpha(WHITE, 0)]]));
    g.beginPath();
    g.arc(x, y, r * 0.86, (20 * Math.PI) / 180, (76 * Math.PI) / 180);
    g.lineWidth = r * 0.028; g.lineCap = 'round'; g.strokeStyle = 'rgba(255, 255, 255, 0.26)'; g.stroke();
  } },
  { name: 'globe-flake', w: 16, h: 16, parts: ['snow'], at: [0, 0], paint: (g, look) => disc(g, 8, 8, 7, look.part('snow', '')) },
];

// ── the instant photo ────────────────────────────────────────────────
const PH = S * 0.96;
const PW = PH * 0.822;
const PP = PH * 0.052;
const PT = PH * 0.06;
const PSIDE = PW - PP * 2;
const photo: Piece[] = [
  { name: 'photo-paper', w: S, h: S, parts: ['paper'], at: [0, 0], paint: (g, look) => {
    const c = look.part('paper', '');
    g.translate(400, 400); g.rotate((-2.4 * Math.PI) / 180); g.translate(-PW / 2, -PH / 2);
    g.save();
    g.shadowColor = 'rgba(0, 0, 0, 0.45)'; g.shadowBlur = PH * 0.06; g.shadowOffsetY = PH * 0.018;
    rounded(g, 0, 0, PW, PH, 4);
    g.fillStyle = linear(g, 0, 0, 0, PH, [[0, lighter(c, 0.12)], [1, darker(c, 0.05)]]);
    g.fill();
    g.restore();
    // a hole: the picture lies behind it, so its edge is as smooth as this one's
    g.save(); g.globalCompositeOperation = 'destination-out'; g.fillRect(PP, PT, PSIDE, PSIDE); g.restore();
    g.lineWidth = 1.5; g.strokeStyle = 'rgba(0, 0, 0, 0.22)'; g.strokeRect(PP + 0.5, PT + 0.5, PSIDE - 1, PSIDE - 1);
  } },
];

// ── what the backgrounds are made of ─────────────────────────────────
const back: Piece[] = [
  // the light of a glow, and dark at the foot so the buttons keep a calm ground
  { name: 'back-light', w: 256, h: 256, parts: ['light'], at: [0, 0], paint: (g, look) => disc(g, 128, 128, 128, radial(g, 128, 128, 128, [[0, look.part('light', '')], [1, alpha(look.part('light', ''), 0)]])) },
  { name: 'back-fade', w: 16, h: 540, parts: ['light'], at: [0, 0], paint: (g, look) => { g.fillStyle = linear(g, 0, 0, 0, 540, [[0, look.part('light', '')], [1, alpha(look.part('light', ''), 0)]]); g.fillRect(0, 0, 16, 540); } },
];

export const PIECES: Piece[] = [...table, ...tape, ...reel, ...cd, ...big, ...tuner, ...orbit, ...globe, ...photo, ...back];

/** round corners for the cover, by the skin's number */
export const CORNERS = [4, 14, 22, 30, 60, 100, 200];
/** round pictures to cut a cover with */
export const ROUND = { label: box(LABEL), disc: box(DR * 0.955), orbit: box(OC), globe: box(GR * 0.97) };

/** where things are, for source/player/skinlogic.brs */
export const PLACES = {
  vinyl: { x: D.x, y: D.y, r: D.r, px: D.px, py: D.py, label: LABEL },
  tape: { y: TAPE_Y, h: C.h, left: [C.left.x, TAPE_Y + C.left.y], right: [C.right.x, TAPE_Y + C.right.y], hub: C.hub, full: C.full, window: [C.window.x, TAPE_Y + C.window.y, C.window.w, C.window.h], hands: turns(0, CMY, CM) },
  reel: { left: [RX + RW * 0.26, RW * 0.265], right: [RX + RW * 0.74, RW * 0.265], r: RR, core: CORE, full: RR * 0.94, from: [RX + RW * 0.182, RW * 0.585], to: [RX + RW * 0.818, RW * 0.585], line: RW * 0.008, hands: turns(RMX, RMY, RM) },
  meters: { hands: turns(PAD, PAD, VB) },
  disc: { r: DR },
  tuner: { from: T.from, to: T.to, glass: [T.glass.x, T.glass.y, T.glass.w, T.glass.h], knob: [T.knob.x, T.knob.y, T.knob.r], eye: EYE * 2, eyes: EYES, eyewide: EYE_WIDE },
  orbit: { r: OR, wide: OW, cover: OC },
  globe: { x: 400, y: GR, r: GR, title: S - GW * 0.09, wide: GW * 0.52, size: GW * 0.05 },
  photo: { w: PW, h: PH, pad: PP, top: PT, side: PSIDE },
};
void around; void cover;
