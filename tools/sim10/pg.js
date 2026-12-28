// A very small Postgres client (simple query protocol, unix socket, trust sign-in): no package to install. One query at a time per connection.
'use strict';
const net = require('net');
class PgError extends Error { constructor(f) { super(f.M); this.code = f.C; this.where = f.W; this.detail = f.D; } }
class Pg {
  constructor(port = process.env.PGP || 55601) { this.port = port; this.buf = Buffer.alloc(0); this.q = []; this.cur = null; this.onNotice = null; }
  connect() { return new Promise((ok, no) => {
    this.s = net.connect(`/tmp/.s.PGSQL.${this.port}`); this.s.on('error', e => { no(e); this.dead = e; this.cur && this.cur.no(e); }); this.s.on('close', () => { this.dead = this.dead || new Error('closed'); this.cur && this.cur.no(this.dead); });
    const p = Buffer.from('user\0postgres\0database\0postgres\0application_name\0sim10\0\0'); const h = Buffer.alloc(8); h.writeInt32BE(8 + p.length, 0); h.writeInt32BE(196608, 4);
    this.cur = { ok: () => ok(this), no, res: [] }; this.s.on('data', d => this.data(d)); this.s.write(Buffer.concat([h, p])); }); }
  data(d) {
    this.buf = this.buf.length ? Buffer.concat([this.buf, d]) : d; let o = 0; const b = this.buf;
    while (b.length - o >= 5) { const n = b.readInt32BE(o + 1); if (b.length - o < n + 1) break; this.msg(String.fromCharCode(b[o]), b.subarray(o + 5, o + 1 + n)); o += n + 1; }
    this.buf = b.subarray(o);
  }
  msg(t, m) {
    const c = this.cur;
    if (t === 'D' && c) { let o = 2; const n = m.readInt16BE(0), r = []; for (let i = 0; i < n; i++) { const l = m.readInt32BE(o); o += 4; if (l < 0) r.push(null); else { r.push(m.toString('utf8', o, o + l)); o += l; } } c.res.push(r); }
    else if (t === 'E' && c) c.err = c.err || new PgError(this.fields(m)); else if (t === 'N') { if (this.onNotice) this.onNotice(this.fields(m)); }
    else if (t === 'Z') { this.state = String.fromCharCode(m[0]); this.cur = null; if (c) c.err ? c.no(c.err) : c.ok(c.res); this.next(); }
  }
  fields(m) { const f = {}; let o = 0; while (m[o]) { const k = String.fromCharCode(m[o]); const e = m.indexOf(0, o + 1); f[k] = m.toString('utf8', o + 1, e); o = e + 1; } return f; }
  next() { if (this.cur || !this.q.length) return; const c = this.q.shift(); this.cur = c; const t = Buffer.from(c.sql + '\0'); const h = Buffer.alloc(5); h[0] = 81; h.writeInt32BE(t.length + 4, 1); this.s.write(Buffer.concat([h, t])); }
  query(sql) { if (this.dead) return Promise.reject(this.dead); return new Promise((ok, no) => { this.q.push({ sql, ok, no, res: [] }); this.next(); }); }   // rows of every statement, one after another
  async one(sql) { const r = await this.query(sql); return r.length ? r[r.length - 1][0] : null; }
  async json(sql) { return JSON.parse(await this.one(`select coalesce(json_agg(t), '[]')::text from (${sql}) t`)); }
  end() { this.s.end(); }
}
const lit = v => v === null || v === undefined ? 'null' : (typeof v === 'string' && v.includes('\\') ? ' E' : '') + "'" + String(v).replace(/\\/g, '\\\\').replace(/'/g, "''") + "'";
const open = async p => { const c = new Pg(p); await c.connect(); return c; };
module.exports = { Pg, open, lit };
