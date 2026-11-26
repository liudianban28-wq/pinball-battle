// 逐帧抽视频画面：CDP 驱动本机 Edge，把录屏按固定间隔扒成 PNG
//   node _工具/_vid.mjs [起秒] [止秒] [步长] [输出目录]
// 需要 Edge 已开 --remote-debugging-port=9222
import fs from 'node:fs';

const T0 = parseFloat(process.argv[2] || '0');
const T1 = parseFloat(process.argv[3] || '6');
const DT = parseFloat(process.argv[4] || '0.15');
const OUT = process.argv[5] || 'D:/我的项目/弹球对战/_工具/_tmp/三叉戟视频/seq/';
const URL_ = 'file:///C:/Users/liudianban/Downloads/_vid.html';
const PORT = 9222;
const sleep = (ms) => new Promise(r => setTimeout(r, ms));

async function main() {
  fs.mkdirSync(OUT, { recursive: true });
  const r = await fetch(`http://127.0.0.1:${PORT}/json/list`);
  const list = await r.json();
  const page = list.find(t => t.type === 'page') || list[0];
  const ws = new WebSocket(page.webSocketDebuggerUrl);
  let id = 0;
  const pending = new Map();
  const logs = [];
  ws.onmessage = (ev) => {
    const m = JSON.parse(ev.data);
    if (m.id && pending.has(m.id)) { pending.get(m.id)(m); pending.delete(m.id); return; }
    if (m.method === 'Runtime.exceptionThrown') {
      logs.push('[异常] ' + (m.params.exceptionDetails.exception?.description || m.params.exceptionDetails.text));
    }
  };
  const send = (method, params = {}) => new Promise(res => {
    const i = ++id; pending.set(i, res);
    ws.send(JSON.stringify({ id: i, method, params }));
  });
  await new Promise(r => { ws.onopen = r; });
  await send('Runtime.enable');
  await send('Page.enable');
  await send('Network.enable');
  await send('Network.setCacheDisabled', { cacheDisabled: true });
  await send('Emulation.setDeviceMetricsOverride',
    { width: 1920, height: 846, deviceScaleFactor: 1, mobile: false });
  await send('Page.navigate', { url: URL_ });

  for (let i = 0; i < 60; i++) {
    await sleep(300);
    const c = await send('Runtime.evaluate', { expression: 'window.ready === true', returnByValue: true });
    if (c.result?.result?.value === true) break;
  }
  const meta = await send('Runtime.evaluate',
    { expression: 'JSON.stringify([dur, vw, vh])', returnByValue: true });
  console.log('视频信息：', meta.result?.result?.value);

  let n = 0;
  for (let t = T0; t <= T1 + 1e-6; t += DT) {
    const tt = Math.round(t * 1000) / 1000;
    const s = await send('Runtime.evaluate',
      { expression: `window.seek(${tt})`, awaitPromise: true, returnByValue: true });
    if (s.result?.exceptionDetails) { console.log('seek 失败', tt, JSON.stringify(s.result.exceptionDetails).slice(0, 200)); continue; }
    await sleep(40);
    const shot = await send('Page.captureScreenshot', { format: 'png' });
    const name = `t${tt.toFixed(2).padStart(6, '0')}.png`;
    fs.writeFileSync(OUT + name, Buffer.from(shot.result.data, 'base64'));
    n++;
    process.stdout.write('.');
  }
  console.log('\n共 ' + n + ' 帧 -> ' + OUT);
  for (const l of logs.slice(0, 10)) console.log('  ' + l);
  ws.close();
}
main().catch(e => { console.error('失败：', e.message); process.exit(1); });
