// Echo Volume backend: fala com a Amazon via alexa-remote2 e expõe uma API local em 127.0.0.1
const http = require('http');
const fs = require('fs');
const path = require('path');
const os = require('os');
const Alexa = require('alexa-remote2');

const PORT = +(process.env.ECHO_PORT || 37641);
const PROXY_PORT = +(process.env.ECHO_PROXY_PORT || 37642);
const DATA_DIR = path.join(os.homedir(), 'Library', 'Application Support', 'EchoVolume');
const COOKIE_FILE = path.join(DATA_DIR, 'cookie.json');
fs.mkdirSync(DATA_DIR, { recursive: true });

// Optional region settings: copy config.example.json to
// ~/Library/Application Support/EchoVolume/config.json (never commit your copy).
// Amazon credentials are NEVER stored here: you sign in through the local login proxy
// and the resulting session cookie is saved in DATA_DIR/cookie.json (mode 600).
const CONFIG = (() => {
  try { return JSON.parse(fs.readFileSync(path.join(DATA_DIR, 'config.json'), 'utf8')); } catch { return {}; }
})();
const AMAZON_PAGE = process.env.ECHO_AMAZON_PAGE || CONFIG.amazonPage || 'amazon.com.br';
const LANGUAGE = process.env.ECHO_LANGUAGE || CONFIG.language || 'pt-BR';

const log = (...a) => console.log(new Date().toISOString(), ...a);

let alexa = null;
let state = 'starting'; // starting | login | ready | error
let lastError = null;
const volumes = {}; // serial -> { volume, muted }

function loadCookie() {
  try { return JSON.parse(fs.readFileSync(COOKIE_FILE, 'utf8')); } catch { return null; }
}
function saveCookie(data) {
  try { fs.writeFileSync(COOKIE_FILE, JSON.stringify(data), { mode: 0o600 }); } catch (e) { log('save cookie fail', e.message); }
}

function start() {
  if (alexa) { try { alexa.stop(); } catch {} }
  alexa = new Alexa();
  state = 'starting';
  lastError = null;
  const cookie = loadCookie();

  alexa.on('cookie', () => { if (alexa.cookieData) saveCookie(alexa.cookieData); });
  alexa.on('ws-volume-change', (p) => {
    if (p && p.deviceSerialNumber) volumes[p.deviceSerialNumber] = { volume: p.volume, muted: !!p.isMuted };
  });

  // init às vezes nunca responde (ex.: sem rede no boot) → reinicia sozinho
  const initWatchdog = setTimeout(() => {
    if (state === 'starting') { log('init travado, reiniciando'); process.exit(0); }
  }, 90000);

  alexa.init({
    cookie: cookie || undefined,
    formerRegistrationData: cookie || undefined,
    proxyOnly: true,
    proxyOwnIp: '127.0.0.1',
    proxyPort: PROXY_PORT,
    proxyListenBind: '127.0.0.1',
    amazonPage: AMAZON_PAGE,
    baseAmazonPage: 'amazon.com',
    amazonPageProxyLanguage: LANGUAGE.replace('-', '_'),
    acceptLanguage: LANGUAGE,
    deviceAppName: 'Echo Volume Mac',
    useWsMqtt: true,
    cookieRefreshInterval: 4 * 24 * 60 * 60 * 1000,
    logger: (process.env.ECHO_DEBUG || fs.existsSync(path.join(DATA_DIR, 'debug'))) ? log : undefined,
    proxyLogLevel: 'info',
  }, (err) => {
    clearTimeout(initWatchdog);
    if (err) {
      const msg = String(err.message || err);
      if (/Please open http/i.test(msg)) { state = 'login'; log('aguardando login'); return; }
      state = 'error'; lastError = msg; log('erro init', msg);
      // erro de rede (ex.: subiu no login antes do Wi-Fi): tenta de novo, o app relança o server
      if (/ENOTFOUND|EAI_AGAIN|ETIMEDOUT|ECONNRESET|ECONNREFUSED|ENETUNREACH|socket|network|timeout/i.test(msg)) {
        setTimeout(() => process.exit(0), 20000);
      }
      return;
    }
    if (alexa.cookieData) saveCookie(alexa.cookieData);
    state = 'ready';
    log('pronto,', Object.keys(alexa.serialNumbers).length, 'dispositivos');
    refreshVolumes();
  });
}

function refreshVolumes() {
  return new Promise((resolve) => {
    if (state !== 'ready') return resolve();
    alexa.getAllDeviceVolumes((err, res) => {
      if (!err && res && Array.isArray(res.volumes)) {
        for (const v of res.volumes) volumes[v.dsn] = { volume: v.speakerVolume, muted: !!v.speakerMuted };
      }
      resolve();
    });
  });
}

// só aparelhos que tocam som (Echo, Echo Dot, Show, Studio, grupos de alto-falantes)
function deviceList() {
  return Object.values(alexa.serialNumbers || {})
    .filter((d) => d.capabilities && d.capabilities.includes('VOLUME_SETTING'))
    .filter((d) => d.deviceFamily !== 'VOX') // VOX = app Alexa no celular/PC, não é alto-falante
    .map((d) => ({
      serial: d.serialNumber,
      name: d.accountName,
      family: d.deviceFamily,
      type: d.deviceType,
      online: !!d.online,
      group: d.deviceFamily === 'WHA',
      volume: volumes[d.serialNumber] ? volumes[d.serialNumber].volume : null,
      muted: volumes[d.serialNumber] ? volumes[d.serialNumber].muted : false,
    }))
    .sort((a, b) => (a.group - b.group) || (b.online - a.online) || a.name.localeCompare(b.name, 'pt'));
}

function setVolume(serial, volume) {
  return new Promise((resolve, reject) => {
    const v = Math.max(0, Math.min(100, Math.round(volume)));
    alexa.sendSequenceCommand(serial, 'volume', v, (err) => {
      if (err) return reject(err);
      volumes[serial] = { volume: v, muted: v === 0 };
      resolve(v);
    });
  });
}

function textCommand(serial, text) {
  return new Promise((resolve, reject) => {
    alexa.sendSequenceCommand(serial, 'textCommand', text, (err) => (err ? reject(err) : resolve()));
  });
}

function playerInfo(serial) {
  return new Promise((resolve, reject) => {
    alexa.getPlayerInfo(serial, (err, res) => {
      if (err) return reject(err);
      const p = (res && res.playerInfo) || {};
      const info = p.infoText || {};
      resolve({
        state: p.state || null, // PLAYING | PAUSED | IDLE | null
        title: info.title || null,
        artist: info.subText1 || null,
        provider: (p.provider && p.provider.providerName) || null,
        art: (p.mainArt && p.mainArt.url) || null,
      });
    });
  });
}

function mediaCommand(serial, action) {
  return new Promise((resolve, reject) => {
    alexa.sendCommand(serial, action, null, (err) => (err ? reject(err) : resolve()));
  });
}

function bluetoothList(serial) {
  return new Promise((resolve, reject) => {
    alexa.getBluetooth(false, (err, res) => {
      if (err) return reject(err);
      const st = ((res && res.bluetoothStates) || []).find((b) => b.deviceSerialNumber === serial);
      const list = ((st && st.pairedDeviceList) || []).map((d) => ({
        address: d.address,
        name: d.friendlyName || d.address,
        connected: !!d.connected,
      }));
      resolve(list);
    });
  });
}

function bluetoothSet(serial, address, connect) {
  return new Promise((resolve, reject) => {
    const fn = connect ? 'connectBluetooth' : 'disconnectBluetooth';
    alexa[fn](serial, address, (err) => (err ? reject(err) : resolve()));
  });
}

function body(req) {
  return new Promise((resolve) => {
    let s = '';
    req.on('data', (c) => (s += c));
    req.on('end', () => { try { resolve(JSON.parse(s || '{}')); } catch { resolve({}); } });
  });
}
function send(res, code, obj) {
  res.writeHead(code, { 'Content-Type': 'application/json' });
  res.end(JSON.stringify(obj));
}

http.createServer(async (req, res) => {
  try {
    const url = new URL(req.url, 'http://x');
    if (req.method === 'GET' && url.pathname === '/status') {
      return send(res, 200, { state, error: lastError, loginUrl: `http://127.0.0.1:${PROXY_PORT}/` });
    }
    if (req.method === 'GET' && url.pathname === '/devices') {
      if (state !== 'ready') return send(res, 409, { state });
      if (url.searchParams.get('refresh')) await refreshVolumes();
      return send(res, 200, { devices: deviceList() });
    }
    if (req.method === 'POST' && url.pathname === '/volume') {
      if (state !== 'ready') return send(res, 409, { state });
      const b = await body(req);
      const v = await setVolume(b.serial, b.volume);
      return send(res, 200, { ok: true, volume: v });
    }
    // o app relança o processo sozinho; reiniciar o processo inteiro libera a porta do proxy de login
    if (req.method === 'POST' && url.pathname === '/command') {
      if (state !== 'ready') return send(res, 409, { state });
      const b = await body(req);
      const text = String(b.text || '').trim().slice(0, 300);
      if (!text) return send(res, 400, { error: 'texto vazio' });
      await textCommand(b.serial, text);
      return send(res, 200, { ok: true });
    }
    if (req.method === 'GET' && url.pathname === '/player') {
      if (state !== 'ready') return send(res, 409, { state });
      return send(res, 200, await playerInfo(url.searchParams.get('serial')));
    }
    if (req.method === 'GET' && url.pathname === '/player-raw') {
      if (state !== 'ready') return send(res, 409, { state });
      const serial = url.searchParams.get('serial');
      const dev = alexa.find(serial);
      const q = `deviceSerialNumber=${dev.serialNumber}&deviceType=${dev.deviceType}`;
      const get = (p) => new Promise((r) => alexa.httpsGet(p, (e, d) => r(e ? { error: String(e.message || e) } : d)));
      return send(res, 200, {
        player: await get(`/api/np/player?${q}&screenWidth=1392&_=%t`),
        media: await get(`/api/media/state?${q}&screenWidth=1392&_=%t`),
        sessions: await get('/api/np/list-media-sessions'),
      });
    }
    if (req.method === 'POST' && url.pathname === '/player') {
      if (state !== 'ready') return send(res, 409, { state });
      const b = await body(req);
      if (!['play', 'pause', 'next', 'previous'].includes(b.action)) return send(res, 400, { error: 'ação inválida' });
      await mediaCommand(b.serial, b.action);
      return send(res, 200, { ok: true });
    }
    if (req.method === 'GET' && url.pathname === '/bluetooth') {
      if (state !== 'ready') return send(res, 409, { state });
      return send(res, 200, { devices: await bluetoothList(url.searchParams.get('serial')) });
    }
    if (req.method === 'POST' && url.pathname === '/bluetooth') {
      if (state !== 'ready') return send(res, 409, { state });
      const b = await body(req);
      await bluetoothSet(b.serial, b.address, !!b.connect);
      return send(res, 200, { ok: true });
    }
    if (req.method === 'POST' && url.pathname === '/restart') { send(res, 200, { ok: true }); return setTimeout(() => process.exit(0), 100); }
    if (req.method === 'POST' && url.pathname === '/logout') {
      try { fs.unlinkSync(COOKIE_FILE); } catch {}
      send(res, 200, { ok: true }); return setTimeout(() => process.exit(0), 100);
    }
    send(res, 404, { error: 'not found' });
  } catch (e) {
    send(res, 500, { error: String(e.message || e) });
  }
}).listen(PORT, '127.0.0.1', () => { log('API em http://127.0.0.1:' + PORT); start(); });

process.on('uncaughtException', (e) => log('uncaught', e && e.message));
