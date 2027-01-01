'use strict';
// Janan VPN login server — dependency-free (Node 20+).
//   POST /login   {"action":"login","username","password"}  → {"ok":true,"expiry":"…","token":"…"}
//   POST /check   {"action":"check","username","token"}      → {"ok":true,"expiry":"…"}
//   Admin (Authorization: Bearer ADMIN_TOKEN): /admin page, /api/users …
const http = require('node:http');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { MemoryStore, NeonStore } = require('./store');

const sha = (s) => crypto.createHash('sha256').update(s).digest('hex');

function hashPassword(pw) {
  const salt = crypto.randomBytes(16);
  const h = crypto.scryptSync(pw, salt, 32);
  return `s1$${salt.toString('hex')}$${h.toString('hex')}`;
}
function verifyPassword(pw, stored) {
  const [v, salt, hash] = String(stored).split('$');
  if (v !== 's1' || !salt || !hash) return false;
  const h = crypto.scryptSync(pw, Buffer.from(salt, 'hex'), 32);
  const want = Buffer.from(hash, 'hex');
  return want.length === h.length && crypto.timingSafeEqual(h, want);
}
function safeEq(a, b) {
  const x = Buffer.from(String(a)), y = Buffer.from(String(b));
  return x.length === y.length && crypto.timingSafeEqual(x, y);
}

function create({ store, adminToken, trustProxy = false } = {}) {
  const fails = new Map(); // ip|user → [timestamps]
  const WINDOW = 10 * 60 * 1000, MAX_FAILS = 8;
  const adminHtml = fs.readFileSync(path.join(__dirname, 'admin.html'), 'utf8');

  const ipOf = (req) => (trustProxy && req.headers['x-forwarded-for'] ? String(req.headers['x-forwarded-for']).split(',')[0].trim() : req.socket.remoteAddress) || '?';
  const recent = (key) => { const now = Date.now(); const a = (fails.get(key) || []).filter((t) => now - t < WINDOW); fails.set(key, a); return a; };
  const locked = (key) => recent(key).length >= MAX_FAILS;
  const fail = (key) => { recent(key).push(Date.now()); };

  const send = (res, code, obj, extra = {}) => {
    const body = typeof obj === 'string' ? obj : JSON.stringify(obj);
    res.writeHead(code, { 'content-type': typeof obj === 'string' ? 'text/html; charset=utf-8' : 'application/json', 'cache-control': 'no-store', ...extra });
    res.end(body);
  };

  const readJson = (req) => new Promise((resolve, reject) => {
    let n = 0; const chunks = [];
    req.on('data', (c) => { n += c.length; if (n > 20000) { reject(new Error('too large')); req.destroy(); } else chunks.push(c); });
    req.on('end', () => { try { resolve(chunks.length ? JSON.parse(Buffer.concat(chunks).toString('utf8')) : {}); } catch { reject(new Error('bad json')); } });
    req.on('error', reject);
  });

  const nameOk = (s) => typeof s === 'string' && /^[a-z0-9_.@-]{3,40}$/.test(s);
  const normName = (s) => String(s || '').trim().toLowerCase();
  const view = (u) => ({ username: u.username, expiry: u.expiry ? new Date(u.expiry).toISOString() : null, disabled: !!u.disabled, note: u.note || '',
    created_at: u.created_at, last_login: u.last_login || null, last_device: u.last_device || null });
  const expiryFrom = (b, base) => {
    if (b.expiry === null || b.expiry === '') return { value: null };
    if (b.expiry) { const d = new Date(b.expiry); if (isNaN(d)) return { error: 'Bad expiry date' };
      return { value: String(b.expiry).length <= 10 ? new Date(d.getTime() + 86400000 - 1000).toISOString() : d.toISOString() }; }
    if (b.days !== undefined) { const n = Number(b.days); if (!Number.isFinite(n) || n < 0 || n > 3650) return { error: 'Days must be 0-3650' };
      return { value: new Date(Date.now() + n * 86400000).toISOString() }; }
    if (b.addDays !== undefined) { const n = Number(b.addDays); if (!Number.isFinite(n) || n < -3650 || n > 3650) return { error: 'addDays must be between -3650 and 3650' };
      const from = base && new Date(base) > new Date() ? new Date(base) : new Date();
      return { value: new Date(from.getTime() + n * 86400000).toISOString() }; }
    return { none: true };
  };

  async function handle(req, res) {
    const url = new URL(req.url, 'http://x');
    const p = url.pathname.replace(/\/+$/, '') || '/';

    if (p === '/health') return send(res, 200, { ok: true });
    if (p === '/' ) return send(res, 200, { ok: true, service: 'janan-auth' });
    if (p === '/admin' && req.method === 'GET') return send(res, 200, adminHtml);

    // ── public: app login ──
    if ((p === '/login' || p === '/check') && req.method === 'POST') {
      const b = await readJson(req);
      const ip = ipOf(req);
      const uname = normName(b.username);
      const key = `${ip}|${uname}`;
      if (locked(key) || locked(ip + '|*')) return send(res, 429, { ok: false, message: 'Too many attempts. Try again in a few minutes.' });
      const bad = (msg) => { fail(key); fail(ip + '|*'); return send(res, 200, { ok: false, message: msg }); };
      const u = uname ? await store.getUser(uname) : null;
      const isCheck = p === '/check' || b.action === 'check';
      if (isCheck) {
        const su = u && b.token ? await store.userBySession(sha(String(b.token))) : null;
        if (!u || !su || su.username !== u.username) return bad('You were signed out (this account may have signed in on another device). Please log in again.');
        if (u.disabled) return send(res, 200, { ok: false, message: 'This account is disabled. Contact the admin.' });
        return send(res, 200, { ok: true, expiry: u.expiry ? new Date(u.expiry).toISOString() : null, ...(isExpired(u) ? { message: 'Your account has expired.' } : {}) });
      }
      if (!u || typeof b.password !== 'string' || !verifyPassword(b.password, u.pass_hash)) return bad('Wrong username or password');
      if (u.disabled) return send(res, 200, { ok: false, message: 'This account is disabled. Contact the admin.' });
      fails.delete(key);
      // One device at a time: logging in anywhere drops every other session for this account,
      // so whichever device was previously signed in gets signed out next time it checks in.
      await store.dropSessions(u.id);
      const token = crypto.randomBytes(32).toString('hex');
      await store.addSession(sha(token), u.id);
      const deviceId = typeof b.deviceId === 'string' ? b.deviceId.trim().slice(0, 80) : '';
      await store.updateUser(u.username, { last_login: new Date().toISOString(), ...(deviceId ? { last_device: deviceId } : {}) });
      return send(res, 200, { ok: true, token, expiry: u.expiry ? new Date(u.expiry).toISOString() : null,
        message: isExpired(u) ? 'Your account has expired.' : 'Welcome' });
    }

    // ── admin API ──
    if (p.startsWith('/api/')) {
      const auth = String(req.headers.authorization || '');
      const ip = ipOf(req);
      if (locked('admin|' + ip)) return send(res, 429, { error: 'Too many attempts' });
      if (!adminToken || !auth.startsWith('Bearer ') || !safeEq(auth.slice(7), adminToken)) { fail('admin|' + ip); return send(res, 401, { error: 'Admin token required' }); }

      if (p === '/api/users' && req.method === 'GET') return send(res, 200, { users: (await store.listUsers()).map(view) });

      if (p === '/api/users' && req.method === 'POST') {
        const b = await readJson(req);
        const name = normName(b.username);
        if (!nameOk(name)) return send(res, 400, { error: 'Username: 3-40 letters, numbers, . _ - @' });
        if (typeof b.password !== 'string' || b.password.length < 4) return send(res, 400, { error: 'Password must be at least 4 characters' });
        const e = expiryFrom(b);
        if (e.error) return send(res, 400, { error: e.error });
        const ok = await store.createUser({ username: name, pass_hash: hashPassword(b.password), expiry: e.none ? null : e.value, note: String(b.note || '').slice(0, 200) });
        if (!ok) return send(res, 409, { error: 'That username already exists' });
        return send(res, 201, { user: view(await store.getUser(name)) });
      }

      const m = p.match(/^\/api\/users\/([^/]+)$/);
      if (m) {
        const name = normName(decodeURIComponent(m[1]));
        const u = await store.getUser(name);
        if (!u) return send(res, 404, { error: 'No such user' });
        if (req.method === 'DELETE') { await store.deleteUser(name); return send(res, 200, { ok: true }); }
        if (req.method === 'PATCH') {
          const b = await readJson(req);
          const patch = {};
          if (b.password !== undefined) {
            if (typeof b.password !== 'string' || b.password.length < 4) return send(res, 400, { error: 'Password must be at least 4 characters' });
            patch.pass_hash = hashPassword(b.password);
          }
          const e = expiryFrom(b, u.expiry);
          if (e.error) return send(res, 400, { error: e.error });
          if (!e.none) patch.expiry = e.value;
          if (b.disabled !== undefined) patch.disabled = !!b.disabled;
          if (b.note !== undefined) patch.note = String(b.note).slice(0, 200);
          await store.updateUser(name, patch);
          if (patch.pass_hash || patch.disabled) await store.dropSessions(u.id);
          return send(res, 200, { user: view(await store.getUser(name)) });
        }
      }
      return send(res, 404, { error: 'Not found' });
    }
    return send(res, 404, { ok: false, message: 'Not found' });
  }

  const isExpired = (u) => u.expiry && new Date(u.expiry) < new Date();

  const server = http.createServer((req, res) => {
    handle(req, res).catch((e) => {
      const code = e.message === 'bad json' ? 400 : e.message === 'too large' ? 413 : 500;
      if (code === 500) console.error('error:', e.message);
      if (!res.headersSent) send(res, code, { ok: false, message: code === 500 ? 'Server error, try again' : e.message });
    });
  });
  return server;
}

module.exports = { create, hashPassword, verifyPassword };

if (require.main === module) {
  const port = Number(process.env.PORT) || 8790;
  const adminToken = process.env.ADMIN_TOKEN || '';
  if (!adminToken) console.warn('ADMIN_TOKEN is not set — the admin page and API are disabled.');
  const store = process.env.DATABASE_URL ? new NeonStore(process.env.DATABASE_URL) : new MemoryStore();
  if (!process.env.DATABASE_URL) console.warn('DATABASE_URL is not set — using memory only (users are lost on restart).');
  store.init().then(() => {
    create({ store, adminToken, trustProxy: process.env.TRUST_PROXY === 'true' }).listen(port, () => console.log(`janan-auth on :${port}`));
  }).catch((e) => { console.error('Database init failed:', e.message); process.exit(1); });
}
