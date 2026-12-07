// Render an authored shot list offline. The app receives media and plain text only.
const { chromium } = require('playwright');
const { spawn, execFileSync } = require('node:child_process');
const { once } = require('node:events');
const fs = require('node:fs/promises');
const path = require('node:path');
const os = require('node:os');

async function render(source, vault, output) {
  execFileSync('python3', ['-c', 'import jsonschema']);
  execFileSync('python3', [path.join(__dirname, 'check_shot_list.py'), '--vault', vault, source], { stdio: 'inherit' });
  const lesson = JSON.parse(await fs.readFile(source));
  const scratch = await fs.mkdtemp(path.join(os.tmpdir(), 'noesis-render-'));
  const browser = await chromium.launch({ executablePath: process.env.CHROME_BIN || undefined });
  let encoder;
  try {
    const page = await browser.newPage();
    await page.setContent('<canvas></canvas>');
    await page.addScriptTag({ path: path.join(__dirname, 'canvas.js') });
    await page.evaluate(doc => {
      const canvas = document.querySelector('canvas');
      const drawFrame = prepare(canvas, doc);
      window.frameAt = time => {
        drawFrame(time);
        return canvas.toDataURL('image/png').split(',')[1];
      };
    }, lesson);
    const frameAt = async time => Buffer.from(await page.evaluate(t => window.frameAt(t), time), 'base64');
    encoder = spawn(process.env.FFMPEG_BIN || 'ffmpeg', [
      '-hide_banner', '-loglevel', 'error', '-framerate', String(lesson.fps), '-f', 'image2pipe', '-i', '-',
      '-an', '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-movflags', '+faststart', path.join(scratch, 'animation.mp4')
    ], { stdio: ['pipe', 'inherit', 'inherit'] });
    const completion = once(encoder, 'close');
    completion.catch(() => {}); // Observed below, including early encoder exit.
    let pipeError;
    encoder.stdin.on('error', error => { pipeError = error; });
    const frames = lesson.durationS * lesson.fps;
    for (let frame = 0; frame < frames; frame++) {
      const png = await frameAt(frame / lesson.fps);
      if (pipeError || encoder.exitCode !== null) throw pipeError || new Error('Encoder exited before the final frame');
      await new Promise((resolve, reject) => encoder.stdin.write(png, error => error ? reject(error) : resolve()));
    }
    encoder.stdin.end();
    const [code] = await completion;
    if (code !== 0) throw new Error('ffmpeg failed with code ' + code);
    const beats = [];
    for (const shot of lesson.shots) {
      const still = shot.shotId + '.png';
      await fs.writeFile(path.join(scratch, still), await frameAt(shot.t1 - 1 / lesson.fps));
      beats.push({ name: shot.beat, caption: shot.caption.text, start: shot.t0, still, claims: shot.claimIds });
    }
    const metadata = { id: lesson.shotListId, title: lesson.concept.label, prediction: lesson.prediction.prompt,
      transfer: lesson.transfer.prompt, answer: lesson.transfer.referenceAnswer, beats };
    await fs.writeFile(path.join(scratch, 'lesson.js'), 'window.demoLessons.push(' + JSON.stringify(metadata, null, 2) + ');\n');
    await fs.mkdir(output, { recursive: true });
    for (const file of await fs.readdir(scratch)) await fs.copyFile(path.join(scratch, file), path.join(output, file));
  } finally {
    if (encoder && encoder.exitCode === null) encoder.kill();
    await browser.close();
    await fs.rm(scratch, { recursive: true, force: true });
  }
}
if (process.argv.length !== 5) {
  console.error('Usage: node render.cjs SHOTLIST VAULT OUTPUT_DIRECTORY');
  process.exitCode = 2;
} else render(...process.argv.slice(2)).catch(error => { console.error(error.message); process.exitCode = 1; });
