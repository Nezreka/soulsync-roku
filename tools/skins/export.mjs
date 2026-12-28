/**
 * draws the pieces of the skins (pieces.ts) with the web player's code and
 * writes them as pictures for the channel.
 *
 *   node tools/skins/export.mjs <soulsync checkout> <folder with the skin fonts>
 *
 * writes images/skins/*.png, images/skins/round_*.png and source/player/
 * skinpieces.brs (where every piece goes, and our own skins). run it again when
 * the web player's stages change. needs the checkout's webui/node_modules.
 */

import { createRequire } from 'node:module';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const [soulsync, fonts] = process.argv.slice(2);
const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(here, '../..');
const webui = path.join(soulsync, 'webui');
const need = createRequire(path.join(webui, 'package.json'));
const { build } = await import(pathToFileURL(need.resolve('vite')).href);
const { chromium } = need('@playwright/test');

const skins = path.join(webui, 'src/routes/player/-skins');
const made = await build({
  configFile: false,
  logLevel: 'error',
  root: here,
  resolve: { alias: { '@skins': skins, '@': path.join(webui, 'src') } },
  plugins: [
    {
      name: 'everything can be asked for',
      transform(code, id) {
        if (!id.replaceAll('\\', '/').includes('/-skins/')) return;
        let out = code.replace(/^(function|const) (\w+)/gm, 'export $1 $2');
        // which colours can be read on each other is worked out on the roku
        out = out.replace(/export const on = [^;]+;/, 'export const on = (_ground, ink) => ink;');
        out = out.replace(/export function luminance\([^)]*\)[^{]*\{/, '$& if (globalThis.PROBE) return globalThis.PROBE.bright ? 1 : 0;');
        return { code: out, map: null };
      },
    },
  ],
  build: { write: false, minify: false, lib: { entry: path.join(here, 'pieces.ts'), formats: ['iife'], name: 'SKINS' } },
});
const code = (Array.isArray(made) ? made[0] : made).output[0].code;

const browser = await chromium.launch();
const page = await browser.newPage();
page.on('pageerror', (e) => console.error('page:', e.message));
const font = fs.readFileSync(path.join(fonts, 'RobotoCondensed.ttf')).toString('base64');
await page.setContent(`<style>@font-face{font-family:'Roboto Condensed';font-weight:100 900;src:url(data:font/ttf;base64,${font})}</style>`);
await page.addScriptTag({ content: code });
await page.evaluate(() => Promise.all(['400', '600', '700'].map((w) => document.fonts.load(`${w} 40px 'Roboto Condensed'`, 'VU0'))));

const all = await page.evaluate(() => {
  const { CORNERS, PIECES, PLACES, ROUND, SHELF } = window.SKINS;
  const png = (w, h, px) => {
    const c = document.createElement('canvas');
    c.width = w;
    c.height = h;
    const g = c.getContext('2d');
    g.putImageData(new ImageData(px, w, h), 0, 0);
    return c.toDataURL('image/png').split(',')[1];
  };
  /** painted with ``white`` white and every other colour of the skin black */
  const probe = (p, white) => {
    globalThis.PROBE = { bright: !!p.bright };
    const c = document.createElement('canvas');
    c.width = p.w;
    c.height = p.h;
    const g = c.getContext('2d', { willReadFrequently: true });
    p.paint(g, {
      skin: { parts: {} },
      light: !!p.bright,
      ground: [0, 0, 0, 1],
      key: '',
      part: (name) => (name === white ? [255, 255, 255, 1] : [0, 0, 0, 1]),
    });
    const d = g.getImageData(0, 0, p.w, p.h).data;
    delete globalThis.PROBE;
    return d;
  };
  const files = {};
  const pieces = {};
  let worst = [0];
  for (const p of PIECES) {
    p.w = Math.ceil(p.w);
    p.h = Math.ceil(p.h);
    const bare = probe(p, '');
    const lit = p.parts.map((name) => probe(p, name));
    const n = p.w * p.h;
    // each colour's share of a pixel, and what no colour changes
    const share = p.parts.map(() => new Float32Array(n));
    let [x0, y0, x1, y1] = [p.w, p.h, 0, 0];
    const layers = p.parts.map(() => new Uint8ClampedArray(n * 4));
    const rest = new Uint8ClampedArray(n * 4);
    for (let i = 0; i < n; i++) {
      const a = bare[i * 4 + 3] / 255;
      if (!a) continue;
      const [x, y] = [i % p.w, Math.floor(i / p.w)];
      if (x < x0) x0 = x;
      if (x > x1) x1 = x;
      if (y < y0) y0 = y;
      if (y > y1) y1 = y;
      let sum = 0;
      for (const [k, d] of lit.entries()) {
        let v = 0;
        for (let c = 0; c < 3; c++) v += (d[i * 4 + c] - bare[i * 4 + c]) / 765;
        share[k][i] = Math.max(0, v * a);
        sum += share[k][i];
      }
      if (sum > a) {
        if (sum - a > worst[0]) worst = [sum - a, p.name, x, y];
        for (const s of share) s[i] *= a / sum;
        sum = a;
      }
      // from the top one down: what a layer has to cover for its share to be right under the ones above
      let left = 1;
      for (let k = p.parts.length - 1; k >= 0; k--) {
        const t = left > 0.0001 ? Math.min(1, share[k][i] / left) : 0;
        layers[k].set([255, 255, 255, Math.round(t * 255)], i * 4);
        left *= 1 - t;
      }
      const w = a - sum;
      const t = left > 0.0001 ? Math.min(1, w / left) : 0;
      if (t > 0.002) for (let c = 0; c < 3; c++) rest[i * 4 + c] = Math.min(255, (bare[i * 4 + c] * a) / w);
      rest[i * 4 + 3] = Math.round(t * 255);
    }
    if (p.whole) [x0, y0, x1, y1] = [0, 0, p.w - 1, p.h - 1];
    const [w, h] = [x1 - x0 + 1, y1 - y0 + 1];
    const cut = (px) => {
      const out = new Uint8ClampedArray(w * h * 4);
      for (let y = 0; y < h; y++) out.set(px.subarray(((y + y0) * p.w + x0) * 4, ((y + y0) * p.w + x0 + w) * 4), y * w * 4);
      return out;
    };
    const own = [];
    const add = (part, px) => {
      const c = cut(px);
      if (!c.some((v, i) => i % 4 === 3 && v > 1)) return;
      const f = part ? `${p.name}_${part}` : p.name;
      files[f] = png(w, h, c);
      own.push([f, part]);
    };
    add('', rest);
    p.parts.forEach((part, k) => add(part, layers[k]));
    const k = p.half ? 2 : 1;
    pieces[p.name] = { x: Math.round(p.at[0]) + x0 * k, y: Math.round(p.at[1]) + y0 * k, w: w * k, h: h * k, layers: own, ...(p.pivot ? { px: p.pivot[0] - x0, py: p.pivot[1] - y0 } : {}) };
  }
  for (const [name, side] of Object.entries(ROUND)) {
    const c = document.createElement('canvas');
    c.width = c.height = side;
    const g = c.getContext('2d');
    g.fillStyle = '#fff';
    g.beginPath();
    g.arc(side / 2, side / 2, side / 2, 0, Math.PI * 2);
    g.fill();
    files[`round_${name}`] = c.toDataURL('image/png').split(',')[1];
  }
  const sheet = (w, h, paint) => {
    const c = document.createElement('canvas');
    [c.width, c.height] = [w, h];
    paint(c.getContext('2d'));
    return c.toDataURL('image/png').split(',')[1];
  };
  for (const n of CORNERS)
    files[`round_corner${n}`] = sheet(800, 800, (g) => {
      g.fillStyle = '#fff';
      g.beginPath();
      g.roundRect(0, 0, 800, 800, (n / 360) * 800);
      g.fill();
    });
  // what the cover throws on the page, a quarter of its size (it's all blur)
  files['cover-shadow'] = sheet(240, 240, (g) => {
    g.shadowColor = 'rgba(0, 0, 0, 0.4)';
    g.shadowBlur = 16;
    g.shadowOffsetX = 1000;
    g.shadowOffsetY = 4;
    g.beginPath();
    g.roundRect(-980, 20, 200, 200, 12);
    g.fill();
  });
  // the poster runs out before the words beside and under it
  files.round_poster = sheet(557, 540, (g) => {
    const over = (to, from, till) => {
      const l = g.createLinearGradient(0, 0, ...to);
      l.addColorStop(from, '#fff');
      l.addColorStop(till, 'rgba(255, 255, 255, 0)');
      g.fillStyle = l;
      g.fillRect(0, 0, 557, 540);
    };
    over([557, 0], 0.46, 0.94);
    g.globalCompositeOperation = 'destination-in';
    over([0, 540], 0.38, 0.68);
  });
  // film grain, the same every time it's made
  files.grain = sheet(240, 240, (g) => {
    const d = g.createImageData(240, 240);
    let seed = 7;
    for (let i = 0; i < d.data.length; i += 4) {
      seed = (seed * 16807) % 2147483647;
      const v = (seed % 256) > 127 ? 255 : 0;
      d.data.set([v, v, v, 255], i);
    }
    g.putImageData(d, 0, 0);
  });
  return { files, pieces, places: PLACES, rounds: ROUND, shelf: SHELF, worst };
});
await browser.close();

const out = path.join(root, 'images/skins');
fs.rmSync(out, { recursive: true, force: true });
fs.mkdirSync(out, { recursive: true });
let bytes = 0;
for (const [name, data] of Object.entries(all.files)) {
  const b = Buffer.from(data, 'base64');
  bytes += b.length;
  fs.writeFileSync(path.join(out, `${name}.png`), b);
}
const round = (v) => (typeof v === 'number' ? Math.round(v * 100) / 100 : v);
const tidy = (o) => JSON.parse(JSON.stringify(o, (_k, v) => round(v)));
fs.writeFileSync(path.join(out, 'pieces.json'), JSON.stringify(tidy({ pieces: all.pieces, places: all.places, rounds: all.rounds })));
fs.writeFileSync(path.join(out, 'shelf.json'), JSON.stringify(all.shelf));
console.log(`${Object.keys(all.files).length} pictures, ${(bytes / 1024).toFixed(0)} KB, ${all.shelf.length} skins, worst share over ${all.worst}`);
