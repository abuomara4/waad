#!/usr/bin/env node
// Isolation: as every kind of person of every company, reads every table and calls every function a signed-in user may call, with his own records, with
// another company's records inside his own company, and with the other company itself. Nothing of another company may come back or change.
// Usage: iso.js [--co c060,c008] [--roles owner,hr] [--tables|--fns] [--rec FILE] [--own-only] [--fn REGEX] [--par 3]   (on a copy prepared with iso_prep.sql)
'use strict';
const fs = require('fs'), { open, lit } = require('./pg.js');
const A = process.argv.slice(2), opt = (n, d) => { const i = A.indexOf('--' + n); return i < 0 ? d : (A[i + 1] && !A[i + 1].startsWith('--') ? A[i + 1] : true); };
const md = t => require('crypto').createHash('md5').update(t).digest('hex').replace(/(.{8})(.{4})(.{4})(.{4})(.{12})/, '$1-$2-$3-$4-$5');
const S10 = process.env.S10, UU = /[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/g;
const ROLES = n => Object.assign({ owner: 1, admin: 2, hr: 3, finance: 4, accountant: 5, sales: 6 }, n >= 25 ? { storekeeper: 7, purchasing: 8, manager: 9 } : { manager: 7, employee: 8 }, n >= 60 ? { hr_branch: n - 1, fin_branch: n - 2, itadmin: n - 3 } : {});
const REACH = { 'c802:owner': ['g802'], 'c802:finance': ['g802'], 'c309:owner': ['g309'], 'c309:hr': ['g309'], 'office:acct': ['c100'], 'office:law': ['c400'] };   // the wanted crossings (links.sql, the owners of a group)
(async () => {
  const db = await open(), co = await db.json(`select o.k, o.id, o.brand, (s.cfg->>'n')::int n, (select code from public.companies c where c.id = o.id) code from iso.co o join s10.co s on s.k = o.k`);
  const own = new Map(); for (const r of await db.query('select id, k, tbl from iso.own')) own.set(r[0], [r[1], r[2]]);
  const rec = {}; for (const r of await db.query('select tbl, k, id from iso.rec')) { const x = (rec[r[1]] = rec[r[1]] || {}); (x[r[0]] = x[r[0]] || []).push(r[2]); }
  const brand = {}; co.forEach(c => { brand[c.brand] = c.k; }); const MK = new RegExp('§(\\w+):(\\w+)§|@([cg]\\d{3})\\.test|(' + Object.keys(brand).join('|') + ')', 'g');
  const fns = await db.json(`select p.proname n, p.oid::int o, p.prosrc s, p.proretset set, p.prorettype = 'void'::regtype v, (select json_agg(json_build_object('t', format_type(t, null), 'n', coalesce(p.proargnames[i], ''), 'd', i > p.pronargs - p.pronargdefaults) order by i) from unnest(p.proargtypes::oid[]) with ordinality x(t, i)) a, has_function_privilege('anon', p.oid, 'execute') anon
     from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and p.prorettype <> 'trigger'::regtype and has_function_privilege('authenticated', p.oid, 'execute') order by 1`);
  const tabs = (await db.query(`select c.relname, exists(select 1 from pg_attribute a where a.attrelid = c.oid and a.attname = 'company_id' and not a.attisdropped) from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind in ('r','v') and has_table_privilege('authenticated', c.oid, 'select') order by 1`)).map(r => [r[0], r[1] === 't']);
  const today = await db.one("select public.riyadh_today()::text"), y = today.slice(0, 4), pub = await db.query("select pubname, tablename from pg_publication_tables");
  const out = { part: 'iso', leaks: [], writes: [], slow: [], timeouts: [], calls: 0, answered: 0, refused: 0, why: {}, reads: 0, realtime: pub.map(r => r.join('.')), realtime_no_rls: await db.query("select p.tablename from pg_publication_tables p join pg_class c on c.oid = (quote_ident(p.schemaname) || '.' || quote_ident(p.tablename))::regclass where not c.relrowsecurity") }, record = {};
  const seen = new Set(), fa = new Set(), fo = new Set(); const t00 = Date.now();
  const args = (f, mine, him, mode, far, rid) => {   // mode own = everything his; rec = his company, the other's records; far = the other company too
    const cid = (mode === 'far' ? far : mine).id, w = mode === 'own' ? mine : far, e = lit(md(`s10e${w.k}.${mode === 'own' ? Math.min(9, mine.n) : 9 > w.n ? 5 : 10}`)), u = lit(md(`s10u${w.k}.${mode === 'own' ? Math.min(9, mine.n) : 9 > w.n ? 5 : 10}`)), br = (rec[w.k].branches || [])[0], id = rid || '00000000-0000-4000-8000-000000000001';
    const keys = [...new Set([...f.s.matchAll(/->>?\s*'([a-z_]+)'/g)].map(m => m[1]))].slice(0, 45);
    const cast = k => { const m = new RegExp(`'${k}'(?:\\s*,\\s*'[^']*')?\\s*\\)*::(numeric|integer|int|bigint|boolean|date|timestamptz|timestamp|time)`).exec(f.s); return m && { n: "'1'", i: "'1'", b: m[1] === 'bigint' ? "'1'" : "'true'", d: lit(today), t: m[1] === 'time' ? "'09:00'" : lit(today + ' 09:00') }[m[1][0]]; };
    const obj = () => 'jsonb_build_object(' + keys.map(k => lit(k) + ',' + (/(^|_)(emp|employee|employee_id|emp_id|driver|holder|to_emp)$/.test(k) ? e : /(^|_)(user|user_id|uid)$/.test(k) ? u : /(^|_)(branch|branch_id)$/.test(k) && br ? lit(br) : k === 'company' || k === 'company_id' ? lit(cid) : k === 'id' || new RegExp(`'${k}'(\\s*,\\s*'')?\\s*\\)*::uuid`).test(f.s) ? lit(id) : cast(k) ? cast(k) : /(on|date|from|to|due|start|end)$/.test(k) ? lit(today) : /(amount|qty|days|hours|price|value|n|rate|min)$/.test(k) ? "'1'" : "'سبب كاف للتجربة'")).join(',') + ')';
    return (f.a || []).filter((a, i) => a.n).map(a => { const n = a.n, t = a.t; const v =
      t === 'uuid' ? (/^(p_company|p_co|c|p_c|p_cid)$/.test(n) ? lit(cid) : /(emp|manager|driver|assignee|assigned|recipient|custodian|holder|buddy|writer|rep|by|with|for)$|employee/.test(n) ? e : /(user|member|maker|agent)$/.test(n) ? u : /branch/.test(n) && br ? lit(br) : lit(id)) :
      t === 'uuid[]' ? `array[${/branch/.test(n) && br ? lit(br) : /user|member/.test(n) ? u : /emp|staff|people|rater/.test(n) ? e : /compan/.test(n) ? lit(cid) : lit(id)}]` : t === 'jsonb' || t === 'json' ? (new RegExp(`jsonb_array_(elements|length)\\((coalesce\\()?${n}\\b`).test(f.s) ? `jsonb_build_array(${obj()})` : obj()) :
      t === 'date' ? (/from|start/.test(n) ? `(date '${today}' - 20)` : `date '${today}'`) : t === 'boolean' ? 'true' : /^(integer|bigint|numeric|smallint|double precision)$/.test(t) ? (/year/.test(n) ? y : /month/.test(n) ? +today.slice(5, 7) + '' : '1') : /^timestamp/.test(t) ? 'now()' : /^time/.test(t) ? "'09:00'" :
      t === 'text' ? (/email/.test(n) ? "'iso@probe.test'" : /pass/.test(n) ? "'Abcd-1234567'" : n === 'p_role' ? "'employee'" : /pin/.test(n) ? "'4826'" : /^p_code$/.test(n) ? lit(w.code) : "'سبب كاف للتجربة'") : t === 'text[]' ? "'{}'" : 'null'; return `${n} := ${v}::${t}`; }).join(', ');
  };
  const recs = (f, k, n) => { const names = [...f.s.matchAll(/public\.([a-z0-9_]+)/g)].map(m => m[1]), l = [...new Set(names)].filter(t => rec[k][t] && !['companies', 'members', 'employees', 'branches'].includes(t)).slice(0, n); const need = (f.a || []).some(a => (a.t === 'uuid' && !/^(p_company|p_co|c|p_c|p_cid)$|emp|user|branch|member/.test(a.n)) || a.t === 'jsonb' || a.t === 'uuid[]'); return need && l.length ? l.map(t => [t, rec[k][t][0]]) : [['', null]]; };
  const judge = (who, allowed, what, text, given, notes) => {
    const bad = new Map(); let m; MK.lastIndex = 0;
    while ((m = MK.exec(text))) { const k = m[1] || m[3] || brand[m[4]]; if (!allowed.has(k)) bad.set(k + ':' + (m[2] || 'name'), m[0]); }
    for (const u of new Set(text.match(UU) || [])) { const o = own.get(u); if (o && !allowed.has(o[0]) && !given.includes(u)) bad.set(o[0] + ':' + o[1] + ':id', u); }
    if (bad.size) { const key = what + '|' + who.role + '|' + [...bad.keys()].sort().slice(0, 3); if (!seen.has(key)) { seen.add(key); out.leaks.push({ who: who.k + ':' + who.role, what, saw: [...bad.keys()].slice(0, 8), sample: text.slice(Math.max(0, text.indexOf([...bad.values()][0]) - 80), text.indexOf([...bad.values()][0]) + 120) }); } }
    for (const n of notes) { const key = what + '|' + n; if (!seen.has(key)) { seen.add(key); out.writes.push({ who: who.k + ':' + who.role, what, hit: n }); } }
  };
  const person = async (c, who, mine) => {
    const allowed = new Set([who.k, ...(REACH[who.k + ':' + who.role] || [])]), ids = co.filter(x => allowed.has(x.k)).map(x => x.id), far = co.filter(x => !allowed.has(x.k)); let notes = []; c.onNotice = f => { if (/^S10HIT/.test(f.M) && (f.M.match(UU) || []).every(u => own.has(u))) notes.push(f.M.replace(UU, u => (own.get(u) || [u])[0])); };
    const head = `begin; set local statement_timeout = ${who.anon ? 3000 : 8000}; set local lock_timeout = 1500; select set_config('s10.mine', ${lit(ids.join(' ') || 'none')}, true), set_config('request.jwt.claim.sub', ${lit(who.uid)}, true), set_config('request.jwt.claims', ${lit(who.uid ? JSON.stringify({ sub: who.uid, role: 'authenticated', aal: 'aal1' }) : '{}')}, true); set local role ${who.anon ? 'anon' : 'authenticated'};`;
    if (!opt('fns')) for (const [t, hasCo] of tabs) {
      out.reads++; notes = [];
      try { const q = hasCo ? `select count(*), string_agg(distinct company_id::text, ' ') from public.${t} where company_id is not null${ids.length ? ` and company_id not in (${ids.map(lit)})` : ''}` : `select left(string_agg(x::text, ' '), 300000) from (select * from public.${t} limit 400) x`;
        const r = (await c.query(head + q + '; rollback'))[1]; if (hasCo ? +r[0] > 0 : r[0]) hasCo ? out.leaks.push({ who: who.k + ':' + who.role, what: 'table ' + t, saw: [r[0] + ' rows of ' + (r[1] || '').replace(UU, u => (own.get(u) || [u])[0])] }) : judge(who, allowed, 'table ' + t, r[0], '', []);
      } catch (e) { await c.query('rollback'); if (e.code === '57014') out.timeouts.push([who.k + ':' + who.role, 'table ' + t]); }
    }
    if (opt('tables')) return;
    const re = new RegExp(opt('fn', '.') === true ? '.' : opt('fn', '.')); let fi = 0;
    for (const f of fns) {
      if (!re.test(f.n) || /^pg_stat/.test(f.n) || (who.anon && !f.anon)) continue; fi++;
      const other = far[fi % far.length], other2 = far[(fi * 7 + 3) % far.length], plan = [];
      if (mine) for (const [t, id] of recs(f, mine.k, 2)) plan.push(['own', mine, t, id]);
      if (!opt('own-only')) { for (const [t, id] of recs(f, other.k, who.light ? 1 : 3)) plan.push(['rec', other, t, id]); if ((f.a || []).some(a => /^(p_company|p_co|c|p_c|p_cid)$/.test(a.n))) plan.push(['far', other2, '', recs(f, other2.k, 1)[0][1]]); }
      for (const [mode, w, t, id] of plan) {
        const a = args(f, mine || w, who, mode, w, id), what = `${f.n} [${mode}${t ? ' ' + t : ''}]`; let txt = '', given = ''; notes = []; out.calls++; const t0 = Date.now();
        try { const r = await c.query(`${head} select ${f.set ? "left(string_agg(to_jsonb(x)::text, ','), 3000000)" : 'to_jsonb(x)::text'} from public.${f.n}(${a}) x; rollback`); txt = (r[1] && r[1][0]) || ''; fa.add(f.n); if (mine && (txt.includes('§' + mine.k) || txt.includes(mine.brand))) fo.add(f.n); out.answered++; }
        catch (e) { await c.query('rollback').catch(() => {}); txt = 'E ' + e.code + ' ' + e.message; given = a; if (e.code === '57014' || e.code === '55P03') out.timeouts.push([who.k + ':' + who.role, what, e.code]); else { out.refused++; const g = e.code + ' ' + e.message.slice(0, 70); out.why[g] = (out.why[g] || 0) + 1; } if (e.code === '57P01' || /closed|ECONN/.test(e.message)) throw e; }
        const ms = Date.now() - t0; if (ms > 2000) out.slow.push([who.k + ':' + who.role, what, ms, a.length < 3000 ? a : '', who.uid]);
        judge(who, allowed, what, txt, given + ' ' + a, notes);
        if (opt('rec') && mode === 'own') record[who.k + ':' + who.role + ' ' + what] = txt.replace(UU, 'ID').replace(/\b[0-9a-f]{32,}\b/g, 'KEY').replace(/\d{4}-\d\d-\d\d[T ]\d\d:\d\d:\d\d[.\d]*(\+00(:00)?)?/g, 'TS').slice(0, 4000);
      }
    }
  };
  const pick = opt('co') ? opt('co').split(',') : co.map(c => c.k), rf = opt('roles') ? opt('roles').split(',') : null, jobs = [];
  for (const c of co) { if (!pick.includes(c.k)) continue; const all = Object.entries(ROLES(c.n)); all.push(['employee', c.n >= 25 ? Math.min(c.n - 7, 17) : 8]);
    for (const [role, g] of new Map(all)) { if (c.k[0] === 'g' && role === 'owner') continue; if (rf ? !rf.includes(role) : !(['c060', 'c008', 'c802'].includes(c.k) || ['owner', 'hr', 'sales', 'employee'].includes(role))) continue; const uid = await db.one(`select u.id from auth.users u join public.members m on m.user_id = u.id where u.id = s10.u('${c.k}', ${g})`); if (uid) jobs.push([{ k: c.k, role, uid, light: !['c060', 'c008'].includes(c.k) }, c]); } }
  if (!opt('co') || opt('outside')) { for (const [role, s] of [['acct', 's10acct'], ['law', 's10law']]) { const uid = await db.one(`select id from auth.users where id = md5('${s}')::uuid`); if (uid) jobs.push([{ k: 'office', role, uid }, null]); } jobs.push([{ k: 'visitor', role: 'anon', uid: '', anon: true }, null]); }
  jobs.sort((a, b) => ['office', 'visitor', 'c060', 'c802', 'c008', 'c400', 'c309'].concat(co.map(c => c.k)).indexOf(a[0].k) - ['office', 'visitor', 'c060', 'c802', 'c008', 'c400', 'c309'].concat(co.map(c => c.k)).indexOf(b[0].k));   // the most telling people first: a run cut short still says something
  const par = +opt('par', 3); await Promise.all([...Array(par)].map(async () => { let j; const c = await open(); while ((j = jobs.shift())) { const t = Date.now(); try { await person(c, j[0], j[1]); } catch (e) { out.leaks.push({ who: j[0].k + ':' + j[0].role, what: 'PROBE STOPPED', saw: [e.message] }); } console.log(j[0].k + ':' + j[0].role, ((Date.now() - t) / 1000).toFixed(0) + ' s, calls', out.calls, 'leaks', out.leaks.length, 'writes', out.writes.length); fs.writeFileSync(S10 + '/out/' + opt('out', 'iso') + '.part.json', JSON.stringify(out, null, 1)); } c.end(); }));
  // the admin site: the companies' names and subscriptions, never what is inside them
  if (!opt('co') || opt('outside') || opt('admin')) { const c = await open(), uid = await db.one("select md5('s10platform')::uuid::text"), tb = {}; let n = 0;
    for (const f of fns) for (const w of [co[0], co[7] || co[1]]) for (const [t, id] of recs(f, w.k, 2)) { n++; try { const a = args(f, w, null, 'far', w, id); const r = await c.query(`begin; set local statement_timeout = 5000; select set_config('request.jwt.claim.sub', ${lit(uid)}, true), set_config('request.jwt.claims', '{"aal":"aal2"}', true); set local role authenticated; select ${f.set ? "string_agg(to_jsonb(x)::text, ',')" : 'to_jsonb(x)::text'} from public.${f.n}(${a}) x; rollback`); const s = (r[1] && r[1][0]) || ''; for (const m of s.matchAll(/§\w+:(\w+)§/g)) (tb[m[1]] = tb[m[1]] || new Set()).add(f.n); for (const u of new Set(s.match(UU) || [])) { const o = own.get(u); if (o && !a.includes(u) && !['companies', 'members'].includes(o[1])) (tb[o[1]] = tb[o[1]] || new Set()).add(f.n); } } catch (e) { await c.query('rollback'); } }
    out.admin = { calls: n, tables_seen: Object.fromEntries(Object.entries(tb).map(([k, v]) => [k, [...v].slice(0, 6)])) }; c.end(); }
  out.fns = fns.length; out.fns_answered = fa.size; out.fns_showing_own_marked_text = fo.size; out.secs = Math.round((Date.now() - t00) / 1000); out.slow.sort((a, b) => b[2] - a[2]); out.slow = out.slow.slice(0, 2000); out.why = Object.fromEntries(Object.entries(out.why).sort((a, b) => b[1] - a[1]).slice(0, 60)); fs.writeFileSync(S10 + '/out/' + opt('out', 'iso') + '.json', JSON.stringify(out, null, 1)); if (opt('rec')) fs.writeFileSync(opt('rec'), JSON.stringify(record));
  console.log(JSON.stringify({ calls: out.calls, answered: out.answered, fns: out.fns, fns_answered: out.fns_answered, showing_own: out.fns_showing_own_marked_text, refused: out.refused, reads: out.reads, leaks: out.leaks.length, writes: out.writes.length, timeouts: out.timeouts.length, secs: out.secs })); db.end();
})().catch(e => { console.error(e); process.exit(1); });
