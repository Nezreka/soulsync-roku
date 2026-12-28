/**
 * a picture of every skin as the roku is told to draw it, without a roku:
 *
 *   node tools/skins/preview.mjs <soulsync checkout> <cover.jpg> <out folder> [skin ids]
 *
 * runs source/player/skinlogic.brs in the desktop harness and puts its lists on
 * a canvas. needs tools/harness/node_modules (brs) and the checkout's
 * webui/node_modules (playwright).
 */

import { execFileSync } from 'node:child_process';
import { createRequire } from 'node:module';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const [soulsync, art, out, ...only] = process.argv.slice(2);
const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const pkg = fs.mkdtempSync(path.join(os.tmpdir(), 'skins-'));
fs.writeFileSync(path.join(pkg, 'manifest'), 'title=t\n');
for (const f of ['pieces.json', 'shelf.json']) fs.copyFileSync(path.join(root, 'images/skins', f), path.join(pkg, f));
const said = execFileSync(
  process.execPath,
  [path.join(root, 'tools/harness/node_modules/brs/bin/cli.js'), '-r', pkg, ...['source/player/nodeutil.brs', 'source/player/skinlogic.brs', 'tools/skins/preview.brs'].map((f) => path.join(root, f))],
  { maxBuffer: 1 << 28, encoding: 'utf8' },
);
fs.rmSync(pkg, { recursive: true });
const skins = said.split('\n').filter((l) => l.startsWith('SKIN ')).map((l) => JSON.parse(l.slice(5))).filter((s) => !only.length || only.includes(s.id));
if (!skins.length) throw new Error(said.slice(0, 2000));

const { chromium } = createRequire(path.join(soulsync, 'webui/package.json'))('@playwright/test');
const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: 1920, height: 1080 } });
const uri = (f, type) => `data:${type};base64,${fs.readFileSync(f).toString('base64')}`;
const fonts = ['condensed', 'serif', 'mono', 'hand', 'script'].map((n) => `@font-face{font-family:sk-${n};src:url(${uri(path.join(root, `fonts/Skin-${n}.ttf`), 'font/ttf')})}`);
fonts.push(`@font-face{font-family:sk-sans;src:url(${uri(path.join(root, 'fonts/Roboto-Bold.ttf'), 'font/ttf')})}`);
await page.setContent(`<style>${fonts.join('')}</style>`);
const pictures = {};
for (const f of fs.readdirSync(path.join(root, 'images/skins'))) if (f.endsWith('.png')) pictures[`skins/${f.slice(0, -4)}`] = uri(path.join(root, 'images/skins', f), 'image/png');
pictures.cover = uri(art, 'image/jpeg');
await page.evaluate(async (all) => {
  await Promise.all(['sans', 'condensed', 'serif', 'mono', 'hand', 'script'].map((f) => document.fonts.load(`20px sk-${f}`)));
  window.pics = {};
  await Promise.all(Object.entries(all).map(async ([k, src]) => { const i = new Image(); i.src = src; await i.decode(); window.pics[k] = i; }));
  const rgba = (c) => [1, 3, 5, 7].map((i) => Number.parseInt(c.slice(i + 1, i + 3), 16));
  const css = (c, k = 1) => { const [r, g, b, a] = rgba(c); return `rgba(${r},${g},${b},${(a / 255) * k})`; };
  const tint = (img, color) => {
    if (/^0xffffff/i.test(color)) return img;
    const c = document.createElement('canvas'); [c.width, c.height] = [img.width, img.height];
    const g = c.getContext('2d'); g.drawImage(img, 0, 0); g.globalCompositeOperation = 'multiply';
    const [r, gg, b] = rgba(color); g.fillStyle = `rgb(${r},${gg},${b})`; g.fillRect(0, 0, c.width, c.height);
    g.globalCompositeOperation = 'destination-in'; g.drawImage(img, 0, 0); return c;
  };
  window.draw = (s) => {
    const c = document.createElement('canvas'); [c.width, c.height] = [800, 800];
    const g = c.getContext('2d'); g.fillStyle = css(s.ground); g.fillRect(0, 0, 800, 800);
    const now = {}; for (const [id, f, v] of s.pose) (now[id] ??= {})[f] = v;
    const put = (n) => {
      const p = (n.id && now[n.id]) || {};
      if (p.visible === false) return;
      g.save(); g.globalAlpha *= p.opacity ?? n.fade ?? 1;
      if (n.k === 'group') {
        const [x, y] = p.translation ?? [n.x, n.y]; g.translate(x, y); g.rotate(-(p.rotation ?? n.rot ?? 0)); if (p.scale) g.scale(...p.scale); else if (n.zoom) g.scale(n.zoom, n.zoom);
        if (n.clip) { g.beginPath(); g.rect(...n.clip); g.clip(); }
        n.kids.forEach(put);
      } else if (n.k === 'pic') {
        const i = window.pics[n.file]; if (!i) throw new Error(n.file);
        g.globalAlpha *= rgba(n.color)[3] / 255; g.drawImage(tint(i, n.color), n.x, n.y, p.width ?? n.w, n.h);
      } else if (n.k === 'rect') { g.fillStyle = css(n.color); if (n.id !== 'veil') g.fillRect(n.x, n.y, p.width ?? n.w, n.h); }
      else if (n.k === 'round') { g.fillStyle = css(n.color); g.beginPath(); g.roundRect(n.x, n.y, n.w, n.h, n.r); g.fill(); }
      else if (n.k === 'cover') {
        const k = document.createElement('canvas'); k.width = k.height = 800; const q = k.getContext('2d'); q.drawImage(window.pics.cover, 0, 0, 800, 800);
        if (n.cut) { q.globalCompositeOperation = 'destination-in'; q.drawImage(window.pics[`skins/round_${n.cut}`], 0, 0, 800, 800); }
        g.drawImage(k, n.x, n.y, n.w, n.h);
      } else if (n.k === 'words') {
        g.font = `${n.size}px sk-${n.font}`; g.fillStyle = css(n.color); g.textAlign = n.align; g.textBaseline = 'middle';
        g.fillText(n.text, n.align === 'center' ? n.x + n.w / 2 : n.x, n.y, n.w);
      }
      g.restore();
    };
    s.nodes.forEach(put);
    return c.toDataURL('image/png').split(',')[1];
  };
}, pictures);
fs.mkdirSync(out, { recursive: true });
for (const s of skins) fs.writeFileSync(path.join(out, `${s.id}.png`), Buffer.from(await page.evaluate((x) => window.draw(x), s), 'base64'));
await browser.close();
console.log(`${skins.length} skins drawn`);
