/* ===== 0338: calendar files (.ics) for Outlook, Google and Apple calendars — pure, no screen code (tests: node app/tests/ics_test.js) =====
   Waad syncs nothing with outside calendars (a live link needs an app registered with Microsoft / Google after the own domain: the
   owner's decision); the person downloads a file and opens it. Each event keeps the same UID every time it is exported, so opening a
   newer file updates the meeting in the calendar instead of adding it twice; a cancelled booking goes out as STATUS:CANCELLED.
   ev: { uid, title, start, end, allDay, place, note, cancelled, seq }   start/end: 'YYYY-MM-DD' (all day) or a Riyadh time
   'YYYY-MM-DDTHH:MM[:SS]' / an ISO time with its offset, written as UTC. */
const ICS = (() => {
  const esc = s => String(s == null ? '' : s).replace(/[\\;,]/g, x => '\\' + x).replace(/\r?\n/g, '\\n');
  const pad = n => String(n).padStart(2, '0');
  // a time without an offset is Riyadh time (UTC+3, no daylight saving)
  const utc = t => { const s = String(t); const d = /[zZ]|[+-]\d\d:?\d\d$/.test(s) ? new Date(s) : new Date(s.length === 16 ? s + ':00+03:00' : s + '+03:00');
    return d.getUTCFullYear() + pad(d.getUTCMonth() + 1) + pad(d.getUTCDate()) + 'T' + pad(d.getUTCHours()) + pad(d.getUTCMinutes()) + pad(d.getUTCSeconds()) + 'Z'; };
  const day = d => String(d).slice(0, 10).replace(/-/g, '');
  const nextDay = d => { const x = new Date(String(d).slice(0, 10) + 'T12:00:00Z'); x.setUTCDate(x.getUTCDate() + 1); return x.toISOString().slice(0, 10); };
  // lines longer than 75 octets are folded (RFC 5545 3.1); a fold never splits a UTF-8 character
  const fold = line => { const enc = typeof TextEncoder !== 'undefined' ? new TextEncoder() : null; if (!enc || enc.encode(line).length <= 75) return line;
    const out = []; let cur = '', n = 0;
    for (const ch of line) { const b = enc.encode(ch).length; if (n + b > (out.length ? 74 : 75)) { out.push(cur); cur = ''; n = 0; } cur += ch; n += b; }
    out.push(cur); return out.join('\r\n '); };
  // a stable id from the record (kind + id): the same meeting keeps its UID across exports
  const uid = (kind, id) => String(kind || 'ev').replace(/[^a-z0-9-]/gi, '') + '-' + String(id || '').replace(/[^a-z0-9-]/gi, '') + '@waad';
  function event(e, stamp) {
    const L = ['BEGIN:VEVENT', 'UID:' + (e.uid || uid('ev', e.title + e.start)), 'DTSTAMP:' + stamp, 'SEQUENCE:' + (+e.seq || 0)];
    if (e.allDay || String(e.start).length === 10) L.push('DTSTART;VALUE=DATE:' + day(e.start), 'DTEND;VALUE=DATE:' + day(nextDay(e.end || e.start)));
    else L.push('DTSTART:' + utc(e.start), 'DTEND:' + utc(e.end || e.start));
    L.push('SUMMARY:' + esc(e.title));
    if (e.place) L.push('LOCATION:' + esc(e.place));
    if (e.note) L.push('DESCRIPTION:' + esc(e.note));
    if (e.cancelled) L.push('STATUS:CANCELLED');
    L.push('END:VEVENT');
    return L;
  }
  function doc(events, o) {
    o = o || {}; const stamp = o.now ? utc(o.now) : utc(new Date().toISOString());
    const L = ['BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//Waad//' + (o.name || 'Calendar') + '//AR', 'CALSCALE:GREGORIAN', 'METHOD:PUBLISH'];
    if (o.title) L.push('X-WR-CALNAME:' + esc(o.title));
    (events || []).forEach(e => L.push(...event(e, stamp)));
    L.push('END:VCALENDAR');
    return L.map(fold).join('\r\n') + '\r\n';
  }
  return { doc, uid, utc, esc, fold };
})();
if (typeof module !== 'undefined') module.exports = ICS;
// the browser: save the file (Outlook, Google Calendar and Apple Calendar open it)
function icsSave(name, events, o) {
  const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([ICS.doc(events, o)], { type: 'text/calendar;charset=utf-8' }));
  a.download = name.endsWith('.ics') ? name : name + '.ics'; document.body.append(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(a.href), 4000);
}
