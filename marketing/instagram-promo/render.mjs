// Renders the promo to MP4: Playwright seeks the page frame by frame, ffmpeg encodes, music.py scores it.
//
//   python3 -m http.server 8765 --bind 127.0.0.1   (from the repository root)
//   node marketing/instagram-promo/render.mjs [outDir] [--workers 3] [--fps 30]
//
// Writes mat-monkey-promo.mp4 (marimba groove), mat-monkey-promo-anime.mp4 (anime-adventure style),
// mat-monkey-promo-effects-only.mp4 and cover.png.
import { createRequire } from 'module';
import { spawn, execFileSync } from 'child_process';
import fs from 'fs';
import path from 'path';
import { fileURLToPath } from 'url';

const require = createRequire(import.meta.url);
const { chromium } = require('playwright');
const here = path.dirname(fileURLToPath(import.meta.url));
const args = process.argv.slice(2);
const opt = (name, dflt) => { const i = args.indexOf(name); return i >= 0 ? args[i + 1] : dflt; };
const outDir = path.resolve(args[0] && !args[0].startsWith('--') ? args[0] : path.join(here, 'out'));
const WORKERS = +opt('--workers', 3);
const FPS = +opt('--fps', 30);
const URL = opt('--url', 'http://127.0.0.1:8765/marketing/instagram-promo/index.html?render');
fs.mkdirSync(outDir, { recursive: true });
const tmp = fs.mkdtempSync(path.join(outDir, 'tmp-'));

async function openPage(browser) {
  const page = await browser.newPage({ viewport: { width: 1080, height: 1920 }, deviceScaleFactor: 1 });
  page.on('pageerror', e => console.error('page error:', e));
  await page.goto(URL, { waitUntil: 'networkidle' });
  await page.waitForFunction(() => window.MM_READY === true, null, { timeout: 30000 });
  return page;
}

async function renderSegment(browser, w, from, to) {
  const page = await openPage(browser);
  const file = path.join(tmp, `seg-${w}.mp4`);
  const ff = spawn('ffmpeg', ['-y', '-loglevel', 'error', '-f', 'image2pipe', '-framerate', String(FPS), '-c:v', 'mjpeg', '-i', '-',
    '-c:v', 'libx264', '-preset', 'slow', '-crf', '17', '-pix_fmt', 'yuv420p', '-profile:v', 'high', '-r', String(FPS), file], { stdio: ['pipe', 'inherit', 'inherit'] });
  const done = new Promise((res, rej) => ff.on('close', c => c === 0 ? res() : rej(new Error('ffmpeg ' + c))));
  for (let f = from; f < to; f++) {
    await page.evaluate(t => window.seek(t), f / FPS);
    const buf = await page.screenshot({ type: 'jpeg', quality: 95 });
    if (!ff.stdin.write(buf)) await new Promise(r => ff.stdin.once('drain', r));
    if ((f - from) % 150 === 0) console.log(`worker ${w}: frame ${f}/${to}`);
  }
  ff.stdin.end();
  await done;
  await page.close();
  return file;
}

const t0 = Date.now();
const browser = await chromium.launch();
const probe = await openPage(browser);
const duration = await probe.evaluate(() => window.DURATION);
const cues = await probe.evaluate(() => window.SFX);
fs.writeFileSync(path.join(tmp, 'cues.json'), JSON.stringify(cues));
await probe.evaluate(() => window.seek(3.6));
await probe.screenshot({ path: path.join(outDir, 'cover.png') });
await probe.close();

const total = Math.round(duration * FPS);
const per = Math.ceil(total / WORKERS);
const segs = await Promise.all(Array.from({ length: WORKERS }, (_, w) => renderSegment(browser, w, w * per, Math.min(total, (w + 1) * per))));
await browser.close();

const list = path.join(tmp, 'list.txt');
fs.writeFileSync(list, segs.map(s => `file '${s}'`).join('\n'));
const silent = path.join(tmp, 'video.mp4');
execFileSync('ffmpeg', ['-y', '-loglevel', 'error', '-f', 'concat', '-safe', '0', '-i', list, '-c', 'copy', silent]);

execFileSync('python3', [path.join(here, 'music.py'), path.join(tmp, 'cues.json'), tmp], { stdio: 'inherit' });
// -14 LUFS / -1 dBTP matches Instagram's playback normalization, so nothing gets turned down or squashed.
// The effects-only cut is mostly silence, so it keeps music.py's level instead.
const mux = (wav, out, af = []) => execFileSync('ffmpeg', ['-y', '-loglevel', 'error', '-i', silent, '-i', wav, '-map', '0:v', '-map', '1:a',
  '-c:v', 'copy', ...af, '-c:a', 'aac', '-b:a', '192k', '-ar', '48000', '-shortest', '-movflags', '+faststart', out]);
mux(path.join(tmp, 'soundtrack.wav'), path.join(outDir, 'mat-monkey-promo.mp4'), ['-af', 'loudnorm=I=-14:TP=-1.5:LRA=11']);
mux(path.join(tmp, 'soundtrack-anime.wav'), path.join(outDir, 'mat-monkey-promo-anime.mp4'), ['-af', 'loudnorm=I=-14:TP=-1.5:LRA=11']);
mux(path.join(tmp, 'effects-only.wav'), path.join(outDir, 'mat-monkey-promo-effects-only.mp4'));
fs.copyFileSync(path.join(tmp, 'soundtrack.wav'), path.join(outDir, 'soundtrack.wav'));
console.log(`done in ${((Date.now() - t0) / 1000).toFixed(0)}s → ${outDir}`);
console.log(`temporary segments left in ${tmp} (safe to delete)`);
