'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { create } = require('../server');
const { MemoryStore } = require('../store');

async function boot() {
  const srv = create({ store: new MemoryStore(), adminToken: 'adm1n' });
  await new Promise((r) => srv.listen(0, r));
  const base = `http://127.0.0.1:${srv.address().port}`;
  const call = async (m, p, body, token) => {
    const r = await fetch(base + p, { method: m, headers: { 'content-type': 'application/json', ...(token ? { authorization: 'Bearer ' + token } : {}) }, body: body ? JSON.stringify(body) : undefined });
    return { status: r.status, json: await r.json().catch(() => ({})) };
  };
  return { srv, call };
}

test('admin creates a user, app logs in, expiry and check work', async () => {
  const { srv, call } = await boot();
  assert.equal((await call('POST', '/api/users', { username: 'Bob', password: 'pass1', days: 30 })).status, 401);
  const c = await call('POST', '/api/users', { username: 'Bob', password: 'pass1', days: 30 }, 'adm1n');
  assert.equal(c.status, 201); assert.equal(c.json.user.username, 'bob');
  assert.equal((await call('POST', '/api/users', { username: 'bob', password: 'x1234' }, 'adm1n')).status, 409);

  const bad = await call('POST', '/login', { action: 'login', username: 'bob', password: 'nope' });
  assert.equal(bad.json.ok, false);
  const ok = await call('POST', '/login', { action: 'login', username: 'BOB', password: 'pass1' });
  assert.equal(ok.json.ok, true); assert.ok(ok.json.token.length > 40);
  const days = Math.round((new Date(ok.json.expiry) - Date.now()) / 864e5);
  assert.ok(days >= 29 && days <= 30, 'expiry about 30 days ' + days);

  assert.equal((await call('POST', '/check', { username: 'bob', token: ok.json.token })).json.ok, true);
  assert.equal((await call('POST', '/check', { username: 'bob', token: 'wrong' })).json.ok, false);
  srv.close();
});

test('expired, disabled, password change and delete', async () => {
  const { srv, call } = await boot();
  await call('POST', '/api/users', { username: 'amy', password: 'pass1', expiry: '2020-01-01' }, 'adm1n');
  const l = await call('POST', '/login', { username: 'amy', password: 'pass1' });
  assert.equal(l.json.ok, true); assert.ok(new Date(l.json.expiry) < new Date()); assert.match(l.json.message, /expired/i);
  // renew +30 days from now (expired date is in the past)
  const r = await call('PATCH', '/api/users/amy', { addDays: 30 }, 'adm1n');
  assert.ok(new Date(r.json.user.expiry) > new Date());
  // disable → check and login refuse, old token dies
  await call('PATCH', '/api/users/amy', { disabled: true }, 'adm1n');
  assert.equal((await call('POST', '/login', { username: 'amy', password: 'pass1' })).json.ok, false);
  await call('PATCH', '/api/users/amy', { disabled: false, password: 'newpw' }, 'adm1n');
  assert.equal((await call('POST', '/login', { username: 'amy', password: 'pass1' })).json.ok, false);
  assert.equal((await call('POST', '/login', { username: 'amy', password: 'newpw' })).json.ok, true);
  assert.equal((await call('GET', '/api/users', null, 'adm1n')).json.users.length, 1);
  assert.equal((await call('DELETE', '/api/users/amy', null, 'adm1n')).status, 200);
  assert.equal((await call('GET', '/api/users', null, 'adm1n')).json.users.length, 0);
  srv.close();
});

test('logging in on a second device signs the first one out', async () => {
  const { srv, call } = await boot();
  await call('POST', '/api/users', { username: 'kim', password: 'pass1', days: 10 }, 'adm1n');
  const a = await call('POST', '/login', { username: 'kim', password: 'pass1', deviceId: 'device-A' });
  assert.equal(a.json.ok, true);
  assert.equal((await call('POST', '/check', { username: 'kim', token: a.json.token })).json.ok, true);

  const b = await call('POST', '/login', { username: 'kim', password: 'pass1', deviceId: 'device-B' });
  assert.equal(b.json.ok, true);
  assert.notEqual(a.json.token, b.json.token);

  // device A's old token is now dead; device B's new one works
  const aNow = await call('POST', '/check', { username: 'kim', token: a.json.token });
  assert.equal(aNow.json.ok, false);
  assert.match(aNow.json.message, /another device|log in again/i);
  assert.equal((await call('POST', '/check', { username: 'kim', token: b.json.token })).json.ok, true);

  const u = (await call('GET', '/api/users', null, 'adm1n')).json.users.find((x) => x.username === 'kim');
  assert.equal(u.last_device, 'device-B');
  srv.close();
});

test('failed logins are rate limited, passwords are not returned', async () => {
  const { srv, call } = await boot();
  await call('POST', '/api/users', { username: 'zed', password: 'pass1', days: 5 }, 'adm1n');
  const list = await call('GET', '/api/users', null, 'adm1n');
  assert.ok(!JSON.stringify(list.json).includes('pass_hash'));
  let last;
  for (let i = 0; i < 10; i++) last = await call('POST', '/login', { username: 'zed', password: 'wrong' + i });
  assert.equal(last.status, 429);
  assert.equal((await call('POST', '/login', { username: 'zed', password: 'pass1' })).status, 429);
  srv.close();
});
