'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { create } = require('../server');
const { MemoryStore } = require('../store');

async function boot(extra = {}) {
  const store = new MemoryStore();
  const srv = create({ store, adminToken: 'adm1n', publicUrl: 'https://nodes.example', checker: async () => true,
    baseConfigUrl: 'http://base.test/c.json', fetchImpl: async () => ({ ok: true, json: async () => ({ configVersion: '1.0.66', servers: [], profiles: [{ id: 'a' }], authUrl: 'https://auth' }) }), ...extra });
  await new Promise((r) => srv.listen(0, r));
  const base = `http://127.0.0.1:${srv.address().port}`;
  const call = async (m, p, body, token) => {
    const r = await fetch(base + p, { method: m, headers: { 'content-type': 'application/json', ...(token ? { authorization: 'Bearer ' + token } : {}) }, body: body ? JSON.stringify(body) : undefined });
    const text = await r.text(); let json = {}; try { json = JSON.parse(text); } catch {}
    return { status: r.status, json, text };
  };
  return { srv, call, store };
}
const enrollBody = (token, over = {}) => ({ token, ip: '203.0.113.9', port: 443, uuid: '11111111-2222-3333-4444-555555555555', pbk: 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOP', sid: 'a1b2c3d4e5f60718', sni: 'www.microsoft.com', ...over });

test('create → install script → enroll → published in app config', async () => {
  const { srv, call } = await boot();
  assert.equal((await call('POST', '/api/nodes', { name: 'X' })).status, 401);
  const c = await call('POST', '/api/nodes', { name: 'Airtel V2RAY', flag: '🇺🇬' }, 'adm1n');
  assert.equal(c.status, 201);
  assert.match(c.json.command, /^curl -fsSL https:\/\/nodes\.example\/install\/[a-f0-9]{48} \| bash$/);

  const s = await call('GET', `/install/${c.json.token}`);
  assert.equal(s.status, 200); assert.ok(s.text.includes(`TOKEN="${c.json.token}"`)); assert.ok(s.text.includes('API="https://nodes.example"'));
  const f = path.join(os.tmpdir(), 'jn-install.sh'); fs.writeFileSync(f, s.text);
  assert.equal(spawnSync('bash', ['-n', f]).status, 0, 'installer is valid bash');
  assert.equal((await call('GET', `/install/${'0'.repeat(48)}`)).status, 404);

  // before enrollment nothing is published
  let cfg = await call('GET', '/config.json');
  assert.deepEqual(cfg.json.servers, []); assert.equal(cfg.json.authUrl, 'https://auth'); assert.equal(cfg.json.profiles.length, 1);

  assert.equal((await call('POST', '/api/enroll', enrollBody('f'.repeat(48)))).status, 401);
  assert.equal((await call('POST', '/api/enroll', enrollBody(c.json.token, { ip: 'not-an-ip' }))).status, 400);
  const e = await call('POST', '/api/enroll', enrollBody(c.json.token));
  assert.equal(e.json.ok, true);

  cfg = await call('GET', '/config.json');
  assert.equal(cfg.json.servers.length, 1);
  const link = cfg.json.servers[0];
  const u = new URL(link.replace('vless://', 'http://'));
  assert.equal(u.hostname, '203.0.113.9'); assert.equal(u.port, '443'); assert.equal(u.username, '11111111-2222-3333-4444-555555555555');
  assert.equal(u.searchParams.get('security'), 'reality'); assert.equal(u.searchParams.get('flow'), 'xtls-rprx-vision');
  assert.equal(u.searchParams.get('pbk'), 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOP'); assert.equal(decodeURIComponent(u.hash.slice(1)), '🇺🇬 Airtel V2RAY');
  assert.match(cfg.json.configVersion, /^1\.0\.66\+[0-9a-f]{8}$/);

  // hide / show / rename change what is published
  const id = c.json.id;
  await call('PATCH', `/api/nodes/${id}`, { enabled: false }, 'adm1n');
  assert.equal((await call('GET', '/config.json')).json.servers.length, 0);
  await call('PATCH', `/api/nodes/${id}`, { enabled: true, name: 'Renamed' }, 'adm1n');
  const again = (await call('GET', '/config.json')).json.servers[0];
  assert.equal(decodeURIComponent(new URL(again.replace('vless://', 'http://')).hash.slice(1)), '🇺🇬 Renamed');
  assert.notEqual(cfg.json.configVersion, (await call('GET', '/config.json')).json.configVersion);
  srv.close();
});

test('offline nodes drop out after 3 failed checks; reinstall and delete work', async () => {
  let up = true;
  const { srv, call } = await boot({ checker: async () => up });
  const c = await call('POST', '/api/nodes', { name: 'N1' }, 'adm1n');
  await call('POST', '/api/enroll', enrollBody(c.json.token));
  await new Promise((r) => setTimeout(r, 50));
  assert.equal((await call('GET', '/config.json')).json.servers.length, 1);
  up = false;
  for (let i = 0; i < 2; i++) await call('POST', `/api/nodes/${c.json.id}/check`, null, 'adm1n');
  assert.equal((await call('GET', '/config.json')).json.servers.length, 1, 'still published after 2 failures');
  const r3 = await call('POST', `/api/nodes/${c.json.id}/check`, null, 'adm1n');
  assert.equal(r3.json.node.online, false);
  assert.equal((await call('GET', '/config.json')).json.servers.length, 0, 'dropped after 3 failures');
  up = true; await call('POST', `/api/nodes/${c.json.id}/check`, null, 'adm1n');
  assert.equal((await call('GET', '/config.json')).json.servers.length, 1, 'back when it recovers');

  const re = await call('POST', `/api/nodes/${c.json.id}/reinstall`, null, 'adm1n');
  assert.notEqual(re.json.token, c.json.token);
  assert.equal((await call('POST', '/api/enroll', enrollBody(c.json.token))).status, 401, 'old token is dead');
  assert.equal((await call('GET', '/config.json')).json.servers.length, 0);
  assert.equal((await call('DELETE', `/api/nodes/${c.json.id}`, null, 'adm1n')).status, 200);
  assert.equal((await call('GET', '/api/nodes', null, 'adm1n')).json.nodes.length, 0);
  srv.close();
});

test('base servers from the repo config are kept and bad admin tokens are throttled', async () => {
  const { srv, call } = await boot({ fetchImpl: async () => ({ ok: true, json: async () => ({ configVersion: '2', servers: ['vless://x@h:1#base'] }) }) });
  assert.deepEqual((await call('GET', '/config.json')).json.servers, ['vless://x@h:1#base']);
  let last; for (let i = 0; i < 14; i++) last = await call('GET', '/api/nodes', null, 'wrong');
  assert.equal(last.status, 429);
  srv.close();
});
