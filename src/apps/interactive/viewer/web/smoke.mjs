// Headless Chrome smoke test for the browser vsrViewer: loads a URL, prints
// the page's console, and takes screenshots (every 10 s and at the end).
//
//   node smoke.mjs URL [SECONDS] [OUT_PREFIX]
//
// GPU=1 runs Chrome with the real GPU and WebGPU (for visionaray_owl, which
// renders through fakeOwl's WebGPU backend); otherwise Chrome uses
// SwiftShader, which is enough for the visionaray (CPU) device.
// CHROME=<path> picks the browser, CDP_PORT the DevTools port (default 9333).
import { spawn } from 'node:child_process';
import { writeFileSync, mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const [url, secs = '20', out = 'smoke'] = process.argv.slice(2);
if (!url) {
  console.error('usage: node smoke.mjs URL [SECONDS] [OUT_PREFIX]');
  process.exit(2);
}
const chromePath = process.env.CHROME
  || (process.platform === 'darwin'
    ? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
    : 'google-chrome');
const port = Number(process.env.CDP_PORT || 9333);
const gpuFlags = process.env.GPU === '1'
  ? ['--enable-unsafe-webgpu', '--enable-gpu', '--ignore-gpu-blocklist']
  : ['--enable-unsafe-swiftshader', '--use-angle=swiftshader'];
const profile = mkdtempSync(join(process.env.TMPDIR || tmpdir(), 'vela-smoke-'));
const chrome = spawn(chromePath, [
  '--headless=new', `--user-data-dir=${profile}`, '--no-first-run',
  `--remote-debugging-port=${port}`, '--window-size=1600,1000', ...gpuFlags,
  'about:blank'], { stdio: ['ignore', 'ignore', 'pipe'] });
const quit = (code) => {
  chrome.kill();
  setTimeout(() => {
    rmSync(profile, { recursive: true, force: true });
    process.exit(code);
  }, 500);
};

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
let targets;
for (let i = 0; i < 50 && !targets; ++i) {
  try { targets = await (await fetch(`http://127.0.0.1:${port}/json`)).json(); }
  catch { await sleep(200); }
}
if (!targets) {
  console.error(`no Chrome DevTools on port ${port} (is ${chromePath} right?)`);
  quit(1);
} else {
  const page = targets.find((t) => t.type === 'page');
  const ws = new WebSocket(page.webSocketDebuggerUrl);
  await new Promise((r) => ws.addEventListener('open', r));
  let id = 0;
  const pending = new Map();
  const send = (method, params = {}) => new Promise((res) => {
    const i = ++id;
    pending.set(i, res);
    ws.send(JSON.stringify({ id: i, method, params }));
  });
  let errors = 0;
  ws.addEventListener('message', (ev) => {
    const m = JSON.parse(ev.data);
    if (m.id && pending.has(m.id)) {
      pending.get(m.id)(m.result ?? m.error);
      pending.delete(m.id);
    } else if (m.method === 'Runtime.consoleAPICalled') {
      console.log(`[${m.params.type}]`,
        m.params.args.map((a) => a.value ?? a.description ?? '').join(' '));
    } else if (m.method === 'Runtime.exceptionThrown') {
      ++errors;
      const d = m.params.exceptionDetails;
      console.log('[exception]', d.exception?.description ?? d.text);
    } else if (m.method === 'Log.entryAdded') {
      console.log(`[log:${m.params.entry.level}]`, m.params.entry.text);
    }
  });
  await send('Runtime.enable');
  await send('Log.enable');
  await send('Page.enable');
  await send('Emulation.setDeviceMetricsOverride',
    { width: 1600, height: 1000, deviceScaleFactor: 1, mobile: false });
  await send('Page.navigate', { url });
  const total = Number(secs);
  for (let t = 1; t <= total; ++t) {
    await sleep(1000);
    if (t === total || t % 10 === 0) {
      const shot = await send('Page.captureScreenshot', { format: 'png' });
      writeFileSync(`${out}_${t}s.png`, Buffer.from(shot.data, 'base64'));
      console.log(`[smoke] ${out}_${t}s.png`);
    }
  }
  ws.close();
  quit(errors ? 1 : 0);
}
