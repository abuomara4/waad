'use strict';
/* ===== 0326: project plans to and from MS Project (MSPDI XML) and Primavera P6 (XER) — pure text work, read and written in the
   browser, nothing leaves Waad (tests: node app/tests/schedx_test.js).
   Read: tasks with start, finish, duration (8-hour days), the top-level summary tasks / WBS elements as Waad milestones, and the links
   (FS/SS/FF/SF with the lag in days). Written: the same, so the file opens in MS Project or is imported into P6.
   MSPDI: PredecessorLink Type 0 = FF, 1 = FS, 2 = SF, 3 = SS; LinkLag in tenths of a minute (one 8-hour day = 4800).
   XER: tab-separated tables (%T name, %F fields, %R rows); TASKPRED pred_type PR_FS/PR_SS/PR_FF/PR_SF, lag_hr_cnt in hours. ===== */
const SCH = (() => {
  const DAY_MIN = 480;
  const unx = s => String(s == null ? '' : s).replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&apos;/g, "'")
    .replace(/&#x([0-9a-f]+);/gi, (m, h) => String.fromCodePoint(parseInt(h, 16))).replace(/&#(\d+);/g, (m, d) => String.fromCodePoint(+d)).replace(/&amp;/g, '&');
  const x = s => String(s == null ? '' : s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
  const day = s => { const m = /^(\d{4}-\d{2}-\d{2})/.exec(String(s || '').trim()); return m ? m[1] : null; };
  const addDays = (iso, n) => { const d = new Date(iso + 'T00:00:00Z'); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10); };
  const spanDays = (a, b) => a && b ? Math.round((Date.parse(b + 'T00:00:00Z') - Date.parse(a + 'T00:00:00Z')) / 864e5) + 1 : null;
  const MSP_T = { 0: 'FF', 1: 'FS', 2: 'SF', 3: 'SS' }, MSP_N = { FF: 0, FS: 1, SF: 2, SS: 3 };
  const tag = (blk, t) => { const m = new RegExp('<' + t + '>([\\s\\S]*?)</' + t + '>').exec(blk); return m ? unx(m[1].trim()) : null; };
  // PT64H0M0S → hours
  const isoHours = s => { const m = /^P(?:(\d+(?:\.\d+)?)D)?(?:T(?:(\d+(?:\.\d+)?)H)?(?:(\d+(?:\.\d+)?)M)?(?:(\d+(?:\.\d+)?)S)?)?$/.exec(String(s || '').trim()); if (!m) return null; return (+m[1] || 0) * 24 + (+m[2] || 0) + (+m[3] || 0) / 60 + (+m[4] || 0) / 3600; };

  // ---- reading: both give {name, milestones: [{key, name, start, end}], tasks: [{key, title, start, finish, days, ms, deps: [{key, t, lag}]}]}
  function parseMsp(text) {
    const s = String(text || '');
    if (!/<Project[\s>]/.test(s) || !/<Tasks>/.test(s)) throw new Error('not-mspdi');
    const name = (/<Project[^>]*>[\s\S]*?<Name>([\s\S]*?)<\/Name>/.exec(s.split('<Tasks>')[0]) || [])[1];
    const blocks = s.split('<Tasks>')[1].split('</Tasks>')[0].match(/<Task>[\s\S]*?<\/Task>/g) || [];
    const milestones = [], tasks = []; let cur = null;
    blocks.forEach(b => {
      const links = (b.match(/<PredecessorLink>[\s\S]*?<\/PredecessorLink>/g) || []).map(l => ({ key: tag(l, 'PredecessorUID'), t: MSP_T[+tag(l, 'Type')] || 'FS', lag: Math.round((+tag(l, 'LinkLag') || 0) / (DAY_MIN * 10)) }));
      const top = b.replace(/<(PredecessorLink|Baseline|ExtendedAttribute|TimephasedData|OutlineCode)>[\s\S]*?<\/\1>/g, '');
      const uid = tag(top, 'UID'), lvl = +tag(top, 'OutlineLevel') || 0, summ = tag(top, 'Summary') === '1', nm = tag(top, 'Name') || '';
      if (uid == null || uid === '0' || lvl === 0 || tag(top, 'IsNull') === '1') return;
      const st = day(tag(top, 'Start')), fi = day(tag(top, 'Finish'));
      if (summ) { if (lvl === 1) { cur = { key: 'S' + uid, name: nm, start: st, end: fi }; milestones.push(cur); } return; }
      if (lvl === 1) cur = null;
      const h = isoHours(tag(top, 'Duration')), ms = tag(top, 'Milestone') === '1';
      tasks.push({ key: uid, title: nm, start: st, finish: fi, days: ms ? 0 : h != null ? Math.round(h / 8) : spanDays(st, fi), ms: cur ? cur.key : null, deps: links.filter(l => l.key && l.key !== '0') });
    });
    const keys = new Set(tasks.map(t => t.key));
    tasks.forEach(t => t.deps = t.deps.filter(d => keys.has(d.key)));
    return { name: name ? unx(name.trim()) : '', milestones: milestones.filter(m => tasks.some(t => t.ms === m.key)), tasks };
  }
  function xerTables(text) {
    const T = {}; let cur = null, f = null;
    String(text || '').split(/\r?\n/).forEach(line => {
      const c = line.split('\t');
      if (c[0] === '%T') { cur = c[1]; T[cur] = T[cur] || []; f = null; }
      else if (c[0] === '%F') f = c.slice(1);
      else if (c[0] === '%R' && cur && f) { const o = {}; f.forEach((k, i) => o[k] = c[i + 1] == null ? '' : c[i + 1]); T[cur].push(o); }
    });
    return T;
  }
  const P6_T = { PR_FS: 'FS', PR_SS: 'SS', PR_FF: 'FF', PR_SF: 'SF' };
  function parseXer(text) {
    if (!/^ERMHDR/.test(String(text || '').replace(/^\uFEFF/, ''))) throw new Error('not-xer');
    const T = xerTables(text), projs = T.PROJECT || [], all = T.TASK || [];
    if (!all.length) return { name: '', milestones: [], tasks: [] };
    // the project with the most activities
    const cnt = {}; all.forEach(t => cnt[t.proj_id] = (cnt[t.proj_id] || 0) + 1);
    const pid = Object.keys(cnt).sort((a, b) => cnt[b] - cnt[a])[0], pr = projs.find(p => p.proj_id === pid) || {};
    const wbs = (T.PROJWBS || []).filter(w => w.proj_id === pid), byId = {}; wbs.forEach(w => byId[w.wbs_id] = w);
    const root = wbs.find(w => w.proj_node_flag === 'Y');
    const topOf = id => { let w = byId[id], g = 0; while (w && g++ < 100) { if (root ? w.parent_wbs_id === root.wbs_id : !byId[w.parent_wbs_id]) return w; w = byId[w.parent_wbs_id]; } return null; };
    const acts = all.filter(t => t.proj_id === pid && t.task_type !== 'TT_WBS');
    const ms = {}, tasks = acts.map(t => {
      const st = day(t.target_start_date || t.early_start_date || t.act_start_date || t.restart_date), fi = day(t.target_end_date || t.early_end_date || t.act_end_date || t.reend_date);
      const tw = root && t.wbs_id === root.wbs_id ? null : topOf(t.wbs_id);
      if (tw && !ms[tw.wbs_id]) ms[tw.wbs_id] = { key: 'W' + tw.wbs_id, name: tw.wbs_name || tw.wbs_short_name || '', start: null, end: null, seq: +tw.seq_num || 0 };
      const h = t.target_drtn_hr_cnt === '' || t.target_drtn_hr_cnt == null ? null : +t.target_drtn_hr_cnt, mile = /^TT_(Mile|FinMile)$/.test(t.task_type);
      return { key: t.task_id, title: t.task_name || t.task_code || '', start: st, finish: fi, days: mile ? 0 : h != null && !isNaN(h) ? Math.round(h / 8) : spanDays(st, fi), ms: tw ? 'W' + tw.wbs_id : null, deps: [] };
    });
    const bk = {}; tasks.forEach(t => bk[t.key] = t);
    (T.TASKPRED || []).forEach(p => { const t = bk[p.task_id]; if (t && bk[p.pred_task_id] && p.pred_task_id !== p.task_id) t.deps.push({ key: p.pred_task_id, t: P6_T[p.pred_type] || 'FS', lag: Math.round((+p.lag_hr_cnt || 0) / 8) }); });
    const mlist = Object.values(ms).sort((a, b) => a.seq - b.seq);
    mlist.forEach(m => { const ts = tasks.filter(t => t.ms === m.key); m.start = ts.map(t => t.start).filter(Boolean).sort()[0] || null; m.end = ts.map(t => t.finish).filter(Boolean).sort().pop() || null; delete m.seq; });
    return { name: pr.proj_short_name || '', milestones: mlist, tasks };
  }

  // ---- writing. p = {no, name, start}; ms = [{id, name, start_date, end_date}]; tasks = [{id, title, start_date, due_date, duration_days, milestone_id, depends_on, dep_links}]
  const tStart = t => t.start_date || t.due_date || null, tEnd = t => t.due_date || t.start_date || null;
  const tDays = t => t.duration_days != null ? +t.duration_days : (spanDays(tStart(t), tEnd(t)) || 1);
  const linksOf = t => (t.depends_on || []).map(id => { const l = (t.dep_links || {})[id] || {}; return { id, t: l.t || 'FS', lag: +l.lag || 0 }; });
  function writeMsp(p, ms, tasks) {
    const uid = {}; let n = 0; const out = [];
    const span = list => { const s = list.map(tStart).filter(Boolean).sort(), e = list.map(tEnd).filter(Boolean).sort(); return [s[0] || null, e[e.length - 1] || null]; };
    const start0 = p.start || span(tasks)[0] || new Date().toISOString().slice(0, 10);
    const dt = (d, end) => (d || start0) + (end ? 'T17:00:00' : 'T08:00:00');
    const row = (o) => `<Task><UID>${o.uid}</UID><ID>${o.uid}</ID><Name>${x(o.name)}</Name><OutlineLevel>${o.lvl}</OutlineLevel><Start>${dt(o.start)}</Start><Finish>${dt(o.end || o.start, true)}</Finish>`
      + `<Duration>PT${Math.max(0, o.days) * 8}H0M0S</Duration><DurationFormat>7</DurationFormat><Milestone>${o.days === 0 && !o.summ ? 1 : 0}</Milestone><Summary>${o.summ ? 1 : 0}</Summary>`
      + (o.links || []).filter(l => uid[l.id] != null).map(l => `<PredecessorLink><PredecessorUID>${uid[l.id]}</PredecessorUID><Type>${MSP_N[l.t] ?? 1}</Type><CrossProject>0</CrossProject><LinkLag>${l.lag * DAY_MIN * 10}</LinkLag><LagFormat>7</LagFormat></PredecessorLink>`).join('')
      + `</Task>`;
    const groups = ms.map(m => ({ m, list: tasks.filter(t => t.milestone_id === m.id) }));
    const loose = tasks.filter(t => !t.milestone_id || !ms.some(m => m.id === t.milestone_id));
    groups.forEach(g => { uid['m' + g.m.id] = ++n; g.list.forEach(t => uid[t.id] = ++n); }); loose.forEach(t => uid[t.id] = ++n);
    const all = span(tasks);
    out.push(row({ uid: 0, name: p.name || '', lvl: 0, start: all[0], end: all[1], days: spanDays(all[0], all[1]) || 0, summ: true }));
    groups.forEach(g => { const sp = span(g.list), s = g.m.start_date || sp[0], e = g.m.end_date || sp[1];
      out.push(row({ uid: uid['m' + g.m.id], name: g.m.name, lvl: 1, start: s, end: e, days: spanDays(s, e) || 0, summ: true }));
      g.list.forEach(t => out.push(row({ uid: uid[t.id], name: t.title, lvl: 2, start: tStart(t), end: tEnd(t), days: tDays(t), links: linksOf(t) }))); });
    loose.forEach(t => out.push(row({ uid: uid[t.id], name: t.title, lvl: 1, start: tStart(t), end: tEnd(t), days: tDays(t), links: linksOf(t) })));
    return `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<Project xmlns="http://schemas.microsoft.com/project"><SaveVersion>14</SaveVersion><Name>${x((p.no ? p.no + ' ' : '') + (p.name || ''))}</Name><Title>${x(p.name || '')}</Title>`
      + `<ScheduleFromStart>1</ScheduleFromStart><StartDate>${dt(start0)}</StartDate><MinutesPerDay>${DAY_MIN}</MinutesPerDay><MinutesPerWeek>${DAY_MIN * 5}</MinutesPerWeek><DaysPerMonth>20</DaysPerMonth>\n<Tasks>\n${out.join('\n')}\n</Tasks></Project>\n`;
  }
  function writeXer(p, ms, tasks, stamp) {
    const today = stamp || new Date().toISOString().slice(0, 10), t8 = (d, end) => d ? d + (end ? ' 17:00' : ' 08:00') : '';
    const L = [], tbl = (name, fields, rows) => { L.push('%T\t' + name, '%F\t' + fields.join('\t')); rows.forEach(r => L.push('%R\t' + fields.map(f => String(r[f] == null ? '' : r[f]).replace(/[\t\r\n]+/g, ' ')).join('\t'))); };
    const clean = s => String(s || '').replace(/[\t\r\n]+/g, ' ');
    L.push(['ERMHDR', '19.12', today, 'Project', 'waad', 'waad', 'dbxDatabaseNoName', 'Project Management', 'SAR'].join('\t'));
    const PID = 1, ROOT = 1, code = clean(p.no || 'WAAD').slice(0, 20);
    tbl('CALENDAR', ['clndr_id', 'default_flag', 'clndr_name', 'proj_id', 'base_clndr_id', 'last_chng_date', 'clndr_type', 'day_hr_cnt', 'week_hr_cnt', 'month_hr_cnt', 'year_hr_cnt'],
      [{ clndr_id: 1, default_flag: 'Y', clndr_name: 'Waad 8h', clndr_type: 'CA_Base', day_hr_cnt: 8, week_hr_cnt: 40, month_hr_cnt: 172, year_hr_cnt: 2000, last_chng_date: t8(today) }]);
    const s0 = p.start || tasks.map(tStart).filter(Boolean).sort()[0] || today;
    tbl('PROJECT', ['proj_id', 'proj_short_name', 'clndr_id', 'plan_start_date', 'last_recalc_date', 'def_duration_type', 'def_task_type', 'task_code_base', 'task_code_step', 'task_code_prefix'],
      [{ proj_id: PID, proj_short_name: code, clndr_id: 1, plan_start_date: t8(s0), last_recalc_date: t8(today), def_duration_type: 'DT_FixedDUR2', def_task_type: 'TT_Task', task_code_base: 1000, task_code_step: 10, task_code_prefix: 'A' }]);
    const wid = {}; let w = ROOT;
    const wrows = [{ wbs_id: ROOT, proj_id: PID, obs_id: '', seq_num: 0, proj_node_flag: 'Y', wbs_short_name: code, wbs_name: clean(p.name || code), parent_wbs_id: '' }];
    ms.forEach((m, i) => { wid[m.id] = ++w; wrows.push({ wbs_id: w, proj_id: PID, obs_id: '', seq_num: i + 1, proj_node_flag: 'N', wbs_short_name: 'M' + (i + 1), wbs_name: clean(m.name), parent_wbs_id: ROOT }); });
    tbl('PROJWBS', ['wbs_id', 'proj_id', 'obs_id', 'seq_num', 'proj_node_flag', 'wbs_short_name', 'wbs_name', 'parent_wbs_id'], wrows);
    const tid = {}; tasks.forEach((t, i) => tid[t.id] = 1000 + i);
    tbl('TASK', ['task_id', 'proj_id', 'wbs_id', 'clndr_id', 'task_code', 'task_name', 'task_type', 'duration_type', 'status_code', 'target_start_date', 'target_end_date', 'target_drtn_hr_cnt', 'remain_drtn_hr_cnt'],
      tasks.map((t, i) => { const d = tDays(t); return { task_id: tid[t.id], proj_id: PID, wbs_id: wid[t.milestone_id] || ROOT, clndr_id: 1, task_code: 'A' + (1000 + i * 10), task_name: clean(t.title),
        task_type: d === 0 ? 'TT_FinMile' : 'TT_Task', duration_type: 'DT_FixedDUR2', status_code: t.status === 'done' ? 'TK_Complete' : t.status === 'doing' ? 'TK_Active' : 'TK_NotStart',
        target_start_date: t8(tStart(t)), target_end_date: t8(tEnd(t), true), target_drtn_hr_cnt: d * 8, remain_drtn_hr_cnt: t.status === 'done' ? 0 : d * 8 }; }));
    let k = 0; const preds = [];
    tasks.forEach(t => linksOf(t).forEach(l => { if (tid[l.id] != null) preds.push({ task_pred_id: ++k, task_id: tid[t.id], pred_task_id: tid[l.id], proj_id: PID, pred_proj_id: PID, pred_type: 'PR_' + (l.t || 'FS'), lag_hr_cnt: l.lag * 8 }); }));
    tbl('TASKPRED', ['task_pred_id', 'task_id', 'pred_task_id', 'proj_id', 'pred_proj_id', 'pred_type', 'lag_hr_cnt'], preds);
    L.push('%E');
    return L.join('\r\n') + '\r\n';
  }
  // which kind of file: by its first characters
  const kind = text => { const s = String(text || '').replace(/^\uFEFF/, '').trimStart(); return /^ERMHDR/.test(s) ? 'xer' : /^<\?xml|^<Project/.test(s) ? 'msp' : null; };
  const parse = text => kind(text) === 'xer' ? parseXer(text) : kind(text) === 'msp' ? parseMsp(text) : (() => { throw new Error('unknown-format'); })();
  return { parseMsp, parseXer, writeMsp, writeXer, parse, kind, addDays };
})();
if (typeof module !== 'undefined') module.exports = SCH;
