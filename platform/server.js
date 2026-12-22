'use strict';
// Janan Nodes — enroll VPS servers with one command, health-check them, and publish them to the Janan VPN app.
const http = require('node:http');
const net = require('node:net');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { MemoryStore, NeonStore } = require('./store');

const sha = (s) => crypto.createHash('sha256').update(s).digest('hex');
const safeEq = (a, b) => { const x = Buffer.from(String(a)), y = Buffer.from(String(b)); return x.length === y.length && crypto.timingSafeEqual(x, y); };
const ipOk = (s) => typeof s === 'string' && (net.isIPv4(s) || net.isIPv6(s));

function buildLink(n, e) {
  const q = new URLSearchParams({ encryption: 'none', flow: 'xtls-rprx-vision', security: 'reality', sni: e.sni, fp: 'chrome', pbk: e.pbk, sid: e.sid, type: 'tcp' });
  const host = net.isIPv6(e.ip) ? `[${e.ip}]` : e.ip;
  return `vless://${e.uuid}@${host}:${e.port}?${q.toString()}#${encodeURIComponent(`${n.flag ? n.flag + ' ' : ''}${n.name}`)}`;
}

function tcpCheck(host, port, ms = 6000) {
  return new Promise((resolve) => {
    const s = net.connect({ host, port });
    const done = (ok) => { s.destroy(); resolve(ok); };
    s.setTimeout(ms, () => done(false));
    s.once('connect', () => done(true));
    s.once('error', () => done(false));
  });
}

function create({ store, adminToken, publicUrl, baseConfigUrl, fetchImpl = fetch, checker = tcpCheck } = {}) {
  const tpl = fs.readFileSync(path.join(__dirname, 'install.sh.tpl'), 'utf8');
  const adminHtml = fs.readFileSync(path.join(__dirname, 'admin.html'), 'utf8');
  const fails = new Map();
  const throttle = (key, max = 12) => { const now = Date.now(); const a = (fails.get(key) || []).filter((t) => now - t < 600000); fails.set(key, a); return a.length >= max; };
  const bump = (key) => { (fails.get(key) || fails.set(key, []).get(key)).push(Date.now()); };

  const apiBase = (req) => (publicUrl || `https://${req.headers.host}`).replace(/\/+$/, '');
  const send = (res, code, body, type) => {
    const isStr = typeof body === 'string';
    res.writeHead(code, { 'content-type': type || (isStr ? 'text/plain; charset=utf-8' : 'application/json'), 'cache-control': 'no-store' });
    res.end(isStr ? body : JSON.stringify(body));
  };
  const readJson = (req) => new Promise((resolve, reject) => {
    let n = 0; const c = [];
    req.on('data', (d) => { n += d.length; if (n > 20000) { reject(new Error('too large')); req.destroy(); } else c.push(d); });
    req.on('end', () => { try { resolve(c.length ? JSON.parse(Buffer.concat(c).toString()) : {}); } catch { reject(new Error('bad json')); } });
    req.on('error', reject);
  });
  const view = (n) => ({ id: n.id, name: n.name, flag: n.flag, note: n.note, ip: n.ip, port: n.port, enabled: !!n.enabled, enrolled: !!n.link,
    online: !!n.link && Number(n.fails) === 0 && !!n.last_ok, fails: Number(n.fails), last_check: n.last_check, last_ok: n.last_ok, created_at: n.created_at,
    ...(n.link ? { link: n.link } : {}) });

  const publishable = (n) => n.enabled && n.link && Number(n.fails) < 3;

  async function checkNode(n) {
    if (!n.link || !n.ip) return n;
    const ok = await checker(n.ip, Number(n.port));
    const patch = ok ? { fails: 0, last_check: new Date().toISOString(), last_ok: new Date().toISOString() } : { fails: Number(n.fails) + 1, last_check: new Date().toISOString() };
    await store.update(n.id, patch);
    return { ...n, ...patch };
  }

  let baseCache = { at: 0, json: null };
  async function baseConfig() {
    if (!baseConfigUrl) return {};
    if (baseCache.json && Date.now() - baseCache.at < 300000) return baseCache.json;
    try {
      const r = await fetchImpl(baseConfigUrl, { signal: AbortSignal.timeout(10000) });
      if (r.ok) { baseCache = { at: Date.now(), json: await r.json() }; return baseCache.json; }
    } catch {}
    return baseCache.json || {};
  }

  async function handle(req, res) {
    const url = new URL(req.url, 'http://x');
    const p = url.pathname.replace(/\/+$/, '') || '/';
    const ip = (req.headers['x-forwarded-for'] ? String(req.headers['x-forwarded-for']).split(',')[0].trim() : req.socket.remoteAddress) || '?';

    if (p === '/health') return send(res, 200, { ok: true });
    if (p === '/') return send(res, 200, { ok: true, service: 'janan-nodes' });
    if (p === '/admin' && req.method === 'GET') return send(res, 200, adminHtml, 'text/html; charset=utf-8');

    // App config: the repo's config (profiles, notices, login URL…) + the enrolled servers.
    if (p === '/config.json' && req.method === 'GET') {
      const base = await baseConfig();
      const nodes = (await store.list()).filter(publishable);
      const links = [...new Set([...(Array.isArray(base.servers) ? base.servers : []), ...nodes.map((n) => n.link)])];
      const stamp = sha(links.join('\n')).slice(0, 8);
      return send(res, 200, { ...base, configVersion: `${base.configVersion || '1.0.0'}+${stamp}`, servers: links });
    }

    // One-line installer for a VPS: curl -fsSL <host>/install/<token> | bash
    let m = p.match(/^\/install\/([a-f0-9]{48})$/);
    if (m && req.method === 'GET') {
      if (throttle('i|' + ip, 30)) return send(res, 429, 'echo "Too many requests"; exit 1\n');
      const n = await store.byToken(sha(m[1]));
      if (!n) { bump('i|' + ip); return send(res, 404, 'echo "This install link is not valid (or was replaced)."; exit 1\n'); }
      return send(res, 200, tpl.replace('__API__', apiBase(req)).replace('__TOKEN__', m[1]), 'text/x-shellscript; charset=utf-8');
    }

    if (p === '/api/enroll' && req.method === 'POST') {
      if (throttle('e|' + ip, 20)) return send(res, 429, { ok: false, message: 'Too many attempts' });
      const b = await readJson(req);
      const n = typeof b.token === 'string' && /^[a-f0-9]{48}$/.test(b.token) ? await store.byToken(sha(b.token)) : null;
      if (!n) { bump('e|' + ip); return send(res, 401, { ok: false, message: 'Invalid token' }); }
      const port = Number(b.port);
      if (!ipOk(b.ip) || !Number.isInteger(port) || port < 1 || port > 65535) return send(res, 400, { ok: false, message: 'Bad ip or port' });
      if (!/^[0-9a-f-]{36}$/i.test(String(b.uuid)) || !/^[A-Za-z0-9_-]{20,60}$/.test(String(b.pbk)) || !/^[0-9a-f]{2,16}$/.test(String(b.sid)) || !/^[a-z0-9.-]{3,100}$/i.test(String(b.sni)))
        return send(res, 400, { ok: false, message: 'Bad server parameters' });
      const link = buildLink(n, { ip: b.ip, port, uuid: b.uuid, pbk: b.pbk, sid: b.sid, sni: b.sni });
      await store.update(n.id, { ip: b.ip, port, link, fails: 0, last_ok: null });
      checkNode({ ...n, ip: b.ip, port, link }).catch(() => {});
      return send(res, 200, { ok: true, message: `Registered ${n.name}` });
    }

    // ── admin API ──
    if (p.startsWith('/api/')) {
      const auth = String(req.headers.authorization || '');
      if (throttle('a|' + ip, 12)) return send(res, 429, { error: 'Too many attempts' });
      if (!adminToken || !auth.startsWith('Bearer ') || !safeEq(auth.slice(7), adminToken)) { bump('a|' + ip); return send(res, 401, { error: 'Admin token required' }); }

      if (p === '/api/nodes' && req.method === 'GET') return send(res, 200, { nodes: (await store.list()).map(view) });
      if (p === '/api/nodes' && req.method === 'POST') {
        const b = await readJson(req);
        const name = String(b.name || '').trim().slice(0, 60);
        if (!name) return send(res, 400, { error: 'Give the server a name' });
        const token = crypto.randomBytes(24).toString('hex');
        const id = await store.create({ name, flag: String(b.flag || '').slice(0, 8), note: String(b.note || '').slice(0, 200), token_hash: sha(token) });
        return send(res, 201, { id, token, command: `curl -fsSL ${apiBase(req)}/install/${token} | bash` });
      }
      m = p.match(/^\/api\/nodes\/(\d+)(?:\/(check|reinstall))?$/);
      if (m) {
        const n = await store.get(m[1]);
        if (!n) return send(res, 404, { error: 'No such server' });
        if (m[2] === 'check' && req.method === 'POST') return send(res, 200, { node: view(await checkNode(n)) });
        if (m[2] === 'reinstall' && req.method === 'POST') {
          const token = crypto.randomBytes(24).toString('hex');
          await store.update(n.id, { token_hash: sha(token), link: '', fails: 0, last_ok: null });
          return send(res, 200, { token, command: `curl -fsSL ${apiBase(req)}/install/${token} | bash` });
        }
        if (req.method === 'DELETE') { await store.remove(n.id); return send(res, 200, { ok: true }); }
        if (req.method === 'PATCH') {
          const b = await readJson(req); const patch = {};
          if (b.name !== undefined) patch.name = String(b.name).trim().slice(0, 60) || n.name;
          if (b.flag !== undefined) patch.flag = String(b.flag).slice(0, 8);
          if (b.note !== undefined) patch.note = String(b.note).slice(0, 200);
          if (b.enabled !== undefined) patch.enabled = !!b.enabled;
          if ((patch.name !== undefined || patch.flag !== undefined) && n.link) {
            const u = new URL(n.link.replace('vless://', 'http://'));
            patch.link = buildLink({ name: patch.name ?? n.name, flag: patch.flag ?? n.flag },
              { ip: n.ip, port: n.port, uuid: decodeURIComponent(u.username), pbk: u.searchParams.get('pbk'), sid: u.searchParams.get('sid'), sni: u.searchParams.get('sni') });
          }
          await store.update(n.id, patch);
          return send(res, 200, { node: view(await store.get(n.id)) });
        }
      }
      return send(res, 404, { error: 'Not found' });
    }
    return send(res, 404, 'Not found');
  }

  const server = http.createServer((req, res) => {
    handle(req, res).catch((e) => {
      const code = e.message === 'bad json' ? 400 : e.message === 'too large' ? 413 : 500;
      if (code === 500) console.error('error:', e.message);
      if (!res.headersSent) send(res, code, { ok: false, message: code === 500 ? 'Server error' : e.message });
    });
  });
  server.checkAll = async () => { for (const n of await store.list()) { if (n.link) await checkNode(n).catch(() => {}); } };
  return server;
}

module.exports = { create, buildLink };

if (require.main === module) {
  const port = Number(process.env.PORT) || 8791;
  const adminToken = process.env.ADMIN_TOKEN || '';
  if (!adminToken) console.warn('ADMIN_TOKEN is not set — the admin page and API are disabled.');
  const store = process.env.DATABASE_URL ? new NeonStore(process.env.DATABASE_URL) : new MemoryStore();
  if (!process.env.DATABASE_URL) console.warn('DATABASE_URL is not set — memory only (servers are lost on restart).');
  store.init().then(() => {
    const srv = create({ store, adminToken, publicUrl: process.env.PUBLIC_URL || '',
      baseConfigUrl: process.env.BASE_CONFIG_URL || 'https://raw.githubusercontent.com/janandez10/janan-vpn/main/config/servers.json' });
    srv.listen(port, () => console.log(`janan-nodes on :${port}`));
    setInterval(() => srv.checkAll().catch(() => {}), 5 * 60 * 1000).unref();
  }).catch((e) => { console.error('Database init failed:', e.message); process.exit(1); });
}
