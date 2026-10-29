import { spawn, spawnSync } from 'node:child_process';
import { mkdir, writeFile } from 'node:fs/promises';
import { existsSync } from 'node:fs';
import { createServer } from 'node:net';
import { dirname, resolve, join } from 'node:path';
import assert from 'node:assert/strict';

// Real browser + real Dart HTTP/WebSocket server, with no npm dependencies.
// Uses a generated JPEG fixture, never a simulated Android capture.
const output = resolve('build/verification');
await mkdir(output, { recursive: true });
const browserPath = process.env.BROWSER_EXECUTABLE || 'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe';
assert(existsSync(browserPath), 'Set BROWSER_EXECUTABLE to a Chromium/Edge executable.');
const dartBat = spawnSync('where.exe', ['dart'], { encoding: 'utf8', windowsHide: true }).stdout.trim().split(/\r?\n/)[0];
const dartPath = process.env.DART_EXECUTABLE || join(dirname(dartBat), 'cache', 'dart-sdk', 'bin', 'dart.exe');
assert(existsSync(dartPath), 'Set DART_EXECUTABLE to dart.exe.');
const probe = createServer();
await new Promise((resolve) => probe.listen(0, '127.0.0.1', resolve));
const port = probe.address().port;
await new Promise((resolve) => probe.close(resolve));
const browser = spawn(browserPath, [
  '--headless=new', '--disable-gpu', '--no-first-run', '--no-default-browser-check',
  '--disable-background-timer-throttling', '--disable-renderer-backgrounding', '--disable-backgrounding-occluded-windows', '--mute-audio',
  `--remote-debugging-port=${port}`, `--user-data-dir=${join(output, `browser-${Date.now()}`)}`, 'about:blank',
], { windowsHide: true, stdio: 'ignore' });
let server;
let ws;
let sequence = 0;
const pending = new Map();
const errors = [];
const delay = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

async function waitFor(fn, label, timeout = 15000) {
  const start = Date.now();
  while (Date.now() - start < timeout) {
    try { if (await fn()) return; } catch (_) {}
    await delay(100);
  }
  throw new Error(`Timed out: ${label}`);
}
function command(method, params = {}) {
  const id = ++sequence;
  return new Promise((resolve, reject) => {
    const timeout = setTimeout(() => { pending.delete(id); reject(new Error(`CDP timeout: ${method}`)); }, 30000);
    pending.set(id, { resolve, reject, timeout });
    ws.send(JSON.stringify({ id, method, params }));
  });
}
async function evaluate(expression) {
  const value = await command('Runtime.evaluate', { expression, returnByValue: true, awaitPromise: true, userGesture: true });
  if (value.exceptionDetails) throw new Error(JSON.stringify(value.exceptionDetails));
  return value.result.value;
}
async function screenshot(name) {
  const { data } = await command('Page.captureScreenshot', { format: 'png', captureBeyondViewport: true });
  await writeFile(join(output, name), Buffer.from(data, 'base64'));
}
async function pressKey(key, code) {
  const codes = { ArrowLeft: 37, ArrowUp: 38, ArrowRight: 39, ArrowDown: 40, Enter: 13, Escape: 27, Backspace: 8 };
  const params = { key, windowsVirtualKeyCode: code || codes[key] || key.charCodeAt(0) };
  await command('Input.dispatchKeyEvent', { type: 'keyDown', ...params });
  await command('Input.dispatchKeyEvent', { type: 'keyUp', ...params });
}
async function selectTvDigit(digit) {
  const keys = ['1','2','3','4','5','6','7','8','9','delete','0','clear'];
  const current = keys.indexOf(await evaluate('document.activeElement.dataset.key'));
  const target = keys.indexOf(digit);
  assert(current >= 0 && target >= 0);
  const row = Math.floor(current / 3);
  const targetRow = Math.floor(target / 3);
  for (let i = 0; i < Math.abs(targetRow - row); i++) await pressKey(targetRow > row ? 'ArrowDown' : 'ArrowUp');
  const column = current % 3;
  const targetColumn = target % 3;
  for (let i = 0; i < Math.abs(targetColumn - column); i++) await pressKey(targetColumn > column ? 'ArrowRight' : 'ArrowLeft');
  assert.equal(await evaluate('document.activeElement.dataset.key'), digit, `Remote focus must reach ${digit}`);
  await pressKey('Enter');
}

try {
  await waitFor(async () => (await fetch(`http://127.0.0.1:${port}/json/version`)).ok, 'browser startup');
  const target = await (await fetch(`http://127.0.0.1:${port}/json/new?about:blank`, { method: 'PUT' })).json();
  ws = new WebSocket(target.webSocketDebuggerUrl);
  await new Promise((resolve, reject) => { ws.onopen = resolve; ws.onerror = reject; });
  ws.onmessage = ({ data }) => {
    const message = JSON.parse(data);
    if (message.method === 'Runtime.exceptionThrown') errors.push(message.params.exceptionDetails);
    const request = pending.get(message.id);
    if (!request) return;
    pending.delete(message.id);
    clearTimeout(request.timeout);
    if (message.error) request.reject(new Error(JSON.stringify(message.error)));
    else request.resolve(message.result);
  };
  await command('Page.enable');
  await command('Page.bringToFront');
  console.log('Browser ready');
  await command('Runtime.enable');
  await command('Emulation.setDeviceMetricsOverride', { width: 1440, height: 1000, deviceScaleFactor: 1, mobile: false });
  const jpeg = await evaluate(`(() => {
    const c = document.createElement('canvas'); c.width = 480; c.height = 800;
    const x = c.getContext('2d'); const g = x.createLinearGradient(0,0,480,800);
    g.addColorStop(0,'#173c40'); g.addColorStop(1,'#0c1822'); x.fillStyle = g; x.fillRect(0,0,480,800);
    x.fillStyle='#61e3d5'; x.font='bold 36px sans-serif'; x.fillText('RapidNet',40,100);
    x.fillStyle='#e5f0f4'; x.font='26px sans-serif'; x.fillText('Imagen de prueba',40,165);
    x.font='18px sans-serif'; x.fillText('Receptor local verificado',40,205);
    x.strokeStyle='#61e3d5'; x.lineWidth=3; x.strokeRect(40,280,400,370);
    x.fillStyle='#9aaebb'; x.font='16px sans-serif'; x.fillText('Esta imagen no es una captura Android.',40,720);
    return c.toDataURL('image/jpeg',0.85).split(',')[1];
  })()`);
  const fixture = join(output, 'test-screen.jpg');
  await writeFile(fixture, Buffer.from(jpeg, 'base64'));
  server = spawn(dartPath, ['run', 'tool/receiver_preview.dart', fixture, '--30fps', '--audio'], { windowsHide: true, stdio: ['pipe', 'pipe', 'pipe'] });
  let serverOutput = '';
  server.stdout.on('data', (data) => { serverOutput += data.toString(); });
  server.stderr.on('data', (data) => { serverOutput += data.toString(); });
  await waitFor(() => /(?:Código|C.digo): (\d{8})/.test(serverOutput), 'Dart receiver startup', 60000).catch((error) => { throw new Error(`${error.message}\n${serverOutput}`); });
  const pin = serverOutput.match(/(?:Código|C.digo): (\d{8})/)[1];
  let remoteSequence = 0;
  async function controlTv(action, value) {
    const request = ++remoteSequence;
    const prefix = `Control ${request}: `;
    server.stdin.write(JSON.stringify({ request, action, value }) + '\n');
    await waitFor(() => serverOutput.split(/\r?\n/).some((line) => line.startsWith(prefix)), `phone command ${action}`);
    const line = serverOutput.split(/\r?\n/).find((line) => line.startsWith(prefix));
    const result = JSON.parse(line.slice(prefix.length));
    assert.equal(result.ok, true, `Phone command ${action}: ${result.message}`);
    return result;
  }
  console.log('Local receiver ready');
  await command('Page.navigate', { url: 'http://127.0.0.1:8787' });
  await waitFor(() => evaluate("document.readyState === 'complete' && !!document.getElementById('connect')"), 'receiver page');
  await screenshot('receiver-desktop.png');
  assert.equal(await evaluate('document.documentElement.scrollWidth <= innerWidth'), true);
  await evaluate("document.getElementById('pin').value = '00000000'; document.getElementById('pair-form').requestSubmit()");
  await waitFor(() => evaluate("document.getElementById('error').textContent.includes('incorrecto')"), 'invalid code rejection');
  await evaluate(`document.getElementById('pin').value = '${pin}'; document.getElementById('pair-form').requestSubmit()`);
  await waitFor(() => evaluate("!document.getElementById('screen').hidden && document.getElementById('screen').width === 480"), 'JPEG decoding and canvas display');
  assert.equal(await evaluate("document.getElementById('screen').height"), 800);
  console.log('Pairing and JPEG verified');
  const rafRate = await evaluate('new Promise(resolve => { let count=0; const begin=performance.now(); function tick(){ count++; if(performance.now()-begin < 600) requestAnimationFrame(tick); else resolve(count*1000/(performance.now()-begin)); } requestAnimationFrame(tick); })');
  console.log(`Browser animation scheduler: ${rafRate.toFixed(1)} fps`);
  await waitFor(() => evaluate('rapidNetPlayback.audioPackets >= 10 && rapidNetPlayback.lastRms > .01 && rapidNetPlayback.audioContext.state === "running"'), 'PCM audio playback');
  const before = await evaluate('({ frames: rapidNetPlayback.renderedFrames, time: performance.now() })');
  await delay(2000);
  const after = await evaluate('({ frames: rapidNetPlayback.renderedFrames, time: performance.now(), lead: rapidNetPlayback.maxAudioLead, sources: rapidNetPlayback.sources.size, queue: rapidNetPlayback.queue.map(x=>({ts:x.timestampUs,at:rapidNetPlayback.localTime(x.timestampUs)})), audioTs:rapidNetPlayback.lastAudioTimestamp, videoTs:rapidNetPlayback.lastVideoTimestamp, baseTs:rapidNetPlayback.baseSenderUs, baseMs:rapidNetPlayback.baseLocalMs, visibility: document.visibilityState })');
  const fps = (after.frames - before.frames) * 1000 / (after.time - before.time);
  assert(fps >= 24, `Receiver rendering too slow: ${fps.toFixed(1)} fps ${JSON.stringify({before, after})}`);
  assert(after.lead < .4 && after.sources < 20, 'Audio must stay bounded and live');
  await evaluate("document.getElementById('rotate').click()");
  assert.equal(await evaluate("document.getElementById('screen').width"), 800);
  assert.equal(await evaluate("document.getElementById('screen').height"), 480);
  await evaluate("document.getElementById('audio').click()");
  assert.equal(await evaluate('rapidNetPlayback.muted'), true);
  await evaluate("document.getElementById('audio').click()");
  assert.equal(await evaluate('rapidNetPlayback.muted'), false);
  await screenshot('receiver-connected.png');
  await evaluate("document.getElementById('disconnect').click()");
  assert.equal(await evaluate("document.getElementById('screen').hidden && document.getElementById('screen').width === 1"), true);
  assert.equal(await evaluate('rapidNetPlayback.sources.size'), 0);
  await command('Emulation.setDeviceMetricsOverride', { width: 390, height: 844, deviceScaleFactor: 1, mobile: true });
  await screenshot('receiver-mobile.png');
  assert.equal(await evaluate('document.documentElement.scrollWidth <= innerWidth'), true);
  await evaluate(`document.getElementById('pin').value = '${pin}'; document.getElementById('pair-form').requestSubmit()`);
  await waitFor(() => evaluate("!document.getElementById('screen').hidden"), 'reconnect');
  await evaluate("document.getElementById('disconnect').click()");

  // Emulate the API gaps of older TV engines, without claiming a physical TV test.
  await command('Page.addScriptToEvaluateOnNewDocument', { source: `
    window.createImageBitmap = undefined;
    DataView.prototype.getBigUint64 = undefined;
    Element.prototype.requestFullscreen = undefined;
    Element.prototype.webkitRequestFullscreen = undefined;
  ` });
  await command('Emulation.setDeviceMetricsOverride', { width: 1280, height: 720, deviceScaleFactor: 1, mobile: false });
  await command('Page.navigate', { url: 'http://127.0.0.1:8787/tv' });
  await waitFor(() => evaluate("document.readyState === 'complete' && document.body.classList.contains('tv-mode') && !!window.rapidNetPlayback"), 'TV receiver startup');
  assert.equal(await evaluate('document.documentElement.scrollWidth <= innerWidth && document.documentElement.scrollHeight <= innerHeight'), true, 'TV pairing must fit a 720p viewport');
  await screenshot('receiver-tv-pairing.png');
  await command('Emulation.setDeviceMetricsOverride', { width: 960, height: 540, deviceScaleFactor: 1, mobile: false });
  assert.equal(await evaluate('document.documentElement.scrollWidth <= innerWidth && document.documentElement.scrollHeight <= innerHeight'), true, 'TV pairing must fit a 540p logical viewport');
  await command('Emulation.setDeviceMetricsOverride', { width: 1280, height: 720, deviceScaleFactor: 1, mobile: false });
  assert.equal(await evaluate('document.activeElement.dataset.key'), '1');
  await pressKey('ArrowDown');
  assert.equal(await evaluate('document.activeElement.dataset.key'), '4');
  await pressKey('ArrowRight');
  assert.equal(await evaluate('document.activeElement.dataset.key'), '5');
  await pressKey('Enter');
  assert.equal(await evaluate("document.getElementById('pin').value"), '5');
  await pressKey('Backspace');
  assert.equal(await evaluate("document.getElementById('pin').value"), '');
  for (const digit of pin) await selectTvDigit(digit);
  assert.equal(await evaluate("document.getElementById('pin').value.replace(/ /g,'')"), pin);
  for (let step = 0; step < 5 && await evaluate('document.activeElement.id') !== 'connect'; step++) await pressKey('ArrowDown');
  assert.equal(await evaluate('document.activeElement.id'), 'connect');
  await pressKey('Enter');
  await waitFor(() => evaluate("document.body.classList.contains('is-viewing') && !document.getElementById('screen').hidden && rapidNetPlayback.lastRms > .01"), 'TV pairing with real remote key events and PCM audio');
  assert.equal(await evaluate("document.getElementById('screen').width"), 480);
  const tvBefore = await evaluate('rapidNetPlayback.renderedFrames');
  await delay(1000);
  assert(await evaluate('rapidNetPlayback.renderedFrames') - tvBefore >= 20, 'TV image fallback must continue rendering');
  assert.equal(await evaluate("document.getElementById('receiver-name').textContent"), 'TV 1');
  await controlTv('volume', .35);
  assert.equal(await evaluate('rapidNetPlayback.volume'), .35);
  assert(Math.abs(await evaluate('rapidNetPlayback.gain.gain.value') - .35) < .001);
  await controlTv('mute', true);
  assert.equal(await evaluate('rapidNetPlayback.muted && rapidNetPlayback.gain.gain.value === 0'), true);
  await controlTv('mute', false);
  assert(Math.abs(await evaluate('rapidNetPlayback.gain.gain.value') - .35) < .001);
  await controlTv('fit', 'cover');
  assert.equal(await evaluate("getComputedStyle(document.getElementById('screen')).objectFit"), 'cover');
  await controlTv('fit', 'contain');
  await controlTv('showControls');
  await controlTv('right');
  assert.equal(await evaluate('document.activeElement.id'), 'rotate');
  await controlTv('select');
  assert.equal(await evaluate("document.getElementById('screen').width"), 800);
  for (let i = 0; i < 3; i++) await controlTv('rotate');
  assert.equal(await evaluate("document.getElementById('screen').width"), 480);
  await controlTv('right');
  assert.equal(await evaluate('document.activeElement.id'), 'fullscreen');
  const fullscreenHint = await controlTv('select');
  assert(fullscreenHint.message.includes('control de la TV'), 'Remote must explain the local gesture needed for browser fullscreen');
  await controlTv('hideControls');
  assert.equal(await evaluate("document.body.classList.contains('controls-hidden')"), true);
  await controlTv('back');
  assert.equal(await evaluate('document.activeElement.id'), 'audio');
  await screenshot('receiver-phone-remote.png');
  // Return focus to the stage for the existing physical-remote checks.
  await controlTv('hideControls');
  await pressKey('Enter');
  assert.equal(await evaluate('document.activeElement.id'), 'audio');
  await pressKey('ArrowRight');
  assert.equal(await evaluate('document.activeElement.id'), 'rotate');
  await pressKey('Enter');
  assert.equal(await evaluate("document.getElementById('screen').width"), 800);
  await pressKey('ArrowRight');
  assert.equal(await evaluate('document.activeElement.id'), 'fullscreen');
  await pressKey('Enter');
  await waitFor(() => evaluate("document.body.classList.contains('controls-hidden')"), 'TV controls hidden without Fullscreen API');
  assert.equal(await evaluate("document.getElementById('stage').getBoundingClientRect().height"), 720);
  await screenshot('receiver-tv-connected.png');
  await pressKey('Enter');
  assert.equal(await evaluate('document.activeElement.id'), 'audio');
  await pressKey('Enter');
  assert.equal(await evaluate('rapidNetPlayback.muted'), true);
  await pressKey('Escape');
  assert.equal(await evaluate("document.body.classList.contains('controls-hidden') && !document.getElementById('viewer').hidden"), true, 'TV Back must hide controls without disconnecting');
  await pressKey('Backspace');
  assert.equal(await evaluate('document.activeElement.id'), 'audio');
  await screenshot('receiver-tv-controls.png');
  for (let step = 0; step < 4; step++) await pressKey('ArrowRight');
  assert.equal(await evaluate('document.activeElement.id'), 'disconnect');
  await pressKey('Enter');
  assert.equal(await evaluate("!document.body.classList.contains('is-viewing') && !document.getElementById('pairing').hidden && rapidNetPlayback.sources.size === 0"), true);
  for (let i = 0; i < pin.length; i++) {
    // Some remotes provide keyCode but no meaningful KeyboardEvent.key.
    await pressKey(i < 4 ? 'Unidentified' : pin[i], pin.charCodeAt(i));
  }
  assert.equal(await evaluate("document.getElementById('pin').value.replace(/ /g,'')"), pin);
  await evaluate("document.getElementById('connect').focus()");
  await pressKey('Enter');
  await waitFor(() => evaluate("!document.getElementById('screen').hidden"), 'TV reconnect with physical number keys');
  await controlTv('disconnect');
  await waitFor(() => evaluate("!document.getElementById('pairing').hidden && rapidNetPlayback.sources.size === 0"), 'phone disconnect confirmed before closing the TV socket');
  for (const digit of pin) await pressKey(digit);
  await evaluate("document.getElementById('connect').focus()");
  await pressKey('Enter');
  await waitFor(() => evaluate("!document.getElementById('screen').hidden"), 'TV reconnect after phone disconnect');
  server.stdin.write('stop\n');
  await waitFor(() => evaluate("!document.getElementById('pairing').hidden && document.getElementById('error').textContent.includes('detuvo')"), 'graceful sender stop');
  assert.equal(await evaluate("document.getElementById('screen').hidden && document.getElementById('screen').width === 1"), true);
  assert.deepEqual(errors, []);
  console.log(`PASS: PCM playback and mute, ${fps.toFixed(1)} rendered fps, rotation, pairing, wrong PIN, JPEG, ACK, disconnect, reconnect, sender stop, desktop/mobile/TV layout, physical remote and phone control commands with ACK, gain volume, mute, image fit, per-TV disconnect, image fallback without BigInt or Fullscreen API, no JS exceptions.`);
  console.log(`Screenshots: ${output}`);
} finally {
  if (ws) ws.close();
  if (server) server.kill();
  browser.kill();
}
