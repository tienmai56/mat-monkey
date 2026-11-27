// Renders index.html frame by frame and encodes an Instagram-ready MP4 (1080x1920, 30fps, H.264).
// Usage: node render.cjs [out.mp4]        full render
//        node render.cjs --stills 1,4.5    PNG stills at the given seconds (for checking)
const { chromium } = require('playwright');
const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');

const FPS = 30;
const args = process.argv.slice(2);
const scratch = process.env.FRAMES_DIR || path.join(require('os').tmpdir(), 'mm-' + path.basename(__dirname) + '-frames');

(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: 1080, height: 1920 }, deviceScaleFactor: 1 });
  await page.goto('file://' + path.join(__dirname, 'index.html'));
  await page.evaluate(() => document.fonts.ready);
  const stage = await page.$('#stage');

  if (args[0] === '--stills') {
    const outDir = process.env.STILLS_DIR || scratch;
    fs.mkdirSync(outDir, { recursive: true });
    for (const s of args[1].split(',').map(Number)) {
      await page.evaluate((t) => window.render(t), s);
      await stage.screenshot({ path: path.join(outDir, `still-${s.toFixed(2)}.png`) });
    }
    console.log('stills in', outDir);
  } else {
    const out = path.resolve(args[0] || path.join(__dirname, path.basename(__dirname) + '.mp4'));
    fs.rmSync(scratch, { recursive: true, force: true });
    fs.mkdirSync(scratch, { recursive: true });
    const total = Math.round((await page.evaluate(() => window.DURATION)) * FPS);
    for (let f = 0; f < total; f++) {
      await page.evaluate((t) => window.render(t), f / FPS);
      await stage.screenshot({ path: path.join(scratch, `f${String(f).padStart(4, '0')}.png`) });
      if (f % 60 === 0) process.stdout.write(`frame ${f}/${total}\n`);
    }
    // Silent AAC track included: some upload paths handle a video with an audio stream more reliably.
    execFileSync('ffmpeg', ['-y', '-loglevel', 'error', '-framerate', String(FPS), '-i', path.join(scratch, 'f%04d.png'),
      '-f', 'lavfi', '-i', 'anullsrc=channel_layout=stereo:sample_rate=48000',
      '-c:v', 'libx264', '-profile:v', 'high', '-pix_fmt', 'yuv420p', '-crf', '16', '-preset', 'slow', '-r', String(FPS),
      '-c:a', 'aac', '-b:a', '128k', '-shortest', '-movflags', '+faststart', out], { stdio: 'inherit' });
    console.log('wrote', out);
  }
  await browser.close();
})();
