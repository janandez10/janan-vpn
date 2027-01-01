'use strict';
// Storage backends: Neon Postgres over HTTPS (production) and memory (tests / no database configured).
const crypto = require('node:crypto');

class MemoryStore {
  constructor() { this.users = new Map(); this.sessions = new Map(); this.seq = 1; }
  async init() {}
  async getUser(name) { const u = this.users.get(name); return u ? { ...u } : null; }
  async listUsers() { return [...this.users.values()].map((u) => ({ ...u })).sort((a, b) => a.username.localeCompare(b.username)); }
  async createUser(u) {
    if (this.users.has(u.username)) return false;
    this.users.set(u.username, { id: this.seq++, disabled: false, note: '', created_at: new Date().toISOString(), last_login: null, ...u });
    return true;
  }
  async updateUser(name, patch) {
    const u = this.users.get(name); if (!u) return false;
    Object.assign(u, patch); return true;
  }
  async deleteUser(name) {
    const u = this.users.get(name); if (!u) return false;
    this.users.delete(name);
    for (const [h, s] of this.sessions) if (s.user_id === u.id) this.sessions.delete(h);
    return true;
  }
  async addSession(hash, userId) { this.sessions.set(hash, { user_id: userId }); }
  async userBySession(hash) {
    const s = this.sessions.get(hash); if (!s) return null;
    for (const u of this.users.values()) if (u.id === s.user_id) return { ...u };
    return null;
  }
  async dropSessions(userId) { for (const [h, s] of this.sessions) if (s.user_id === userId) this.sessions.delete(h); }
}

class NeonStore {
  constructor(url) {
    const u = new URL(url);
    this.endpoint = `https://${u.host}/sql`;
    this.conn = url;
  }
  async q(query, params = []) {
    const r = await fetch(this.endpoint, {
      method: 'POST',
      headers: { 'content-type': 'application/json', 'Neon-Connection-String': this.conn },
      body: JSON.stringify({ query, params }),
      signal: AbortSignal.timeout(20000),
    });
    const j = await r.json().catch(() => ({}));
    if (!r.ok) throw new Error(`database error ${r.status}: ${j.message || ''}`);
    return j.rows || [];
  }
  async init() {
    await this.q(`CREATE TABLE IF NOT EXISTS users (id serial PRIMARY KEY, username text UNIQUE NOT NULL, pass_hash text NOT NULL,
      expiry timestamptz, disabled boolean NOT NULL DEFAULT false, note text NOT NULL DEFAULT '',
      created_at timestamptz NOT NULL DEFAULT now(), last_login timestamptz)`);
    await this.q(`CREATE TABLE IF NOT EXISTS sessions (token_hash text PRIMARY KEY, user_id integer NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      created_at timestamptz NOT NULL DEFAULT now())`);
    // Added later: which device last logged in, so only one device can be signed in at a time (see server.js /login).
    await this.q(`ALTER TABLE users ADD COLUMN IF NOT EXISTS last_device text`);
  }
  async getUser(name) { return (await this.q('SELECT * FROM users WHERE username=$1', [name]))[0] || null; }
  async listUsers() { return this.q('SELECT id,username,expiry,disabled,note,created_at,last_login FROM users ORDER BY username'); }
  async createUser(u) {
    const r = await this.q('INSERT INTO users (username,pass_hash,expiry,note) VALUES ($1,$2,$3,$4) ON CONFLICT (username) DO NOTHING RETURNING id',
      [u.username, u.pass_hash, u.expiry, u.note || '']);
    return r.length > 0;
  }
  async updateUser(name, patch) {
    const keys = Object.keys(patch); if (!keys.length) return true;
    const allowed = ['pass_hash', 'expiry', 'disabled', 'note', 'last_login', 'last_device'];
    const sets = [], vals = [];
    for (const k of keys) { if (!allowed.includes(k)) continue; vals.push(patch[k]); sets.push(`${k}=$${vals.length}`); }
    vals.push(name);
    const r = await this.q(`UPDATE users SET ${sets.join(',')} WHERE username=$${vals.length} RETURNING id`, vals);
    return r.length > 0;
  }
  async deleteUser(name) { return (await this.q('DELETE FROM users WHERE username=$1 RETURNING id', [name])).length > 0; }
  async addSession(hash, userId) {
    await this.q('INSERT INTO sessions (token_hash,user_id) VALUES ($1,$2) ON CONFLICT DO NOTHING', [hash, userId]);
  }
  async userBySession(hash) {
    return (await this.q('SELECT u.* FROM sessions s JOIN users u ON u.id=s.user_id WHERE s.token_hash=$1', [hash]))[0] || null;
  }
  async dropSessions(userId) { await this.q('DELETE FROM sessions WHERE user_id=$1', [userId]); }
}

module.exports = { MemoryStore, NeonStore };
