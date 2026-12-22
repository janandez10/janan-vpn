'use strict';
// Storage: Neon Postgres over HTTPS (production) or memory (tests).
class MemoryStore {
  constructor() { this.nodes = new Map(); this.seq = 1; }
  async init() {}
  async list() { return [...this.nodes.values()].map((n) => ({ ...n })).sort((a, b) => a.id - b.id); }
  async get(id) { const n = this.nodes.get(Number(id)); return n ? { ...n } : null; }
  async byToken(hash) { for (const n of this.nodes.values()) if (n.token_hash === hash) return { ...n }; return null; }
  async create(n) { const id = this.seq++; this.nodes.set(id, { id, ip: '', port: 443, link: '', enabled: true, fails: 0, last_check: null, last_ok: null, note: '', created_at: new Date().toISOString(), ...n }); return id; }
  async update(id, patch) { const n = this.nodes.get(Number(id)); if (!n) return false; Object.assign(n, patch); return true; }
  async remove(id) { return this.nodes.delete(Number(id)); }
}

class NeonStore {
  constructor(url) { this.endpoint = `https://${new URL(url).host}/sql`; this.conn = url; }
  async q(query, params = []) {
    const r = await fetch(this.endpoint, { method: 'POST', headers: { 'content-type': 'application/json', 'Neon-Connection-String': this.conn },
      body: JSON.stringify({ query, params }), signal: AbortSignal.timeout(20000) });
    const j = await r.json().catch(() => ({}));
    if (!r.ok) throw new Error(`database error ${r.status}: ${j.message || ''}`);
    return j.rows || [];
  }
  async init() {
    await this.q(`CREATE TABLE IF NOT EXISTS nodes (id serial PRIMARY KEY, name text NOT NULL, flag text NOT NULL DEFAULT '', note text NOT NULL DEFAULT '',
      token_hash text UNIQUE NOT NULL, ip text NOT NULL DEFAULT '', port integer NOT NULL DEFAULT 443, link text NOT NULL DEFAULT '',
      enabled boolean NOT NULL DEFAULT true, fails integer NOT NULL DEFAULT 0, last_check timestamptz, last_ok timestamptz,
      created_at timestamptz NOT NULL DEFAULT now())`);
  }
  async list() { return this.q('SELECT * FROM nodes ORDER BY id'); }
  async get(id) { return (await this.q('SELECT * FROM nodes WHERE id=$1', [Number(id)]))[0] || null; }
  async byToken(h) { return (await this.q('SELECT * FROM nodes WHERE token_hash=$1', [h]))[0] || null; }
  async create(n) {
    return (await this.q('INSERT INTO nodes (name,flag,note,token_hash) VALUES ($1,$2,$3,$4) RETURNING id', [n.name, n.flag || '', n.note || '', n.token_hash]))[0].id;
  }
  async update(id, patch) {
    const allowed = ['name', 'flag', 'note', 'ip', 'port', 'link', 'enabled', 'fails', 'last_check', 'last_ok', 'token_hash'];
    const sets = [], vals = [];
    for (const k of Object.keys(patch)) { if (!allowed.includes(k)) continue; vals.push(patch[k]); sets.push(`${k}=$${vals.length}`); }
    if (!sets.length) return true;
    vals.push(Number(id));
    return (await this.q(`UPDATE nodes SET ${sets.join(',')} WHERE id=$${vals.length} RETURNING id`, vals)).length > 0;
  }
  async remove(id) { return (await this.q('DELETE FROM nodes WHERE id=$1 RETURNING id', [Number(id)])).length > 0; }
}

module.exports = { MemoryStore, NeonStore };
