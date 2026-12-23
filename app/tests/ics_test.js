// node app/tests/ics_test.js — calendar files (.ics) for Outlook / Google / Apple (0338)
const ICS = require('../src/ics.js'); let ok = 0, bad = 0;
const t = (got, want, name) => { if (got === want) ok++; else { bad++; console.log('FAIL', name, '\n  got :', got, '\n  want:', want); } };
const now = '2026-12-23T09:00:00Z';
// Riyadh time is written as UTC (UTC+3, no daylight saving)
t(ICS.utc('2026-12-24T10:00'), '20261224T070000Z', 'Riyadh 10:00 is 07:00 UTC');
t(ICS.utc('2026-12-24T01:30:00'), '20261223T223000Z', 'past midnight goes to the day before in UTC');
t(ICS.utc('2026-12-24T10:00:00+03:00'), '20261224T070000Z', 'an ISO time with its offset');
t(ICS.utc('2026-12-24T07:00:00Z'), '20261224T070000Z', 'a UTC time stays');
// the same record keeps the same UID: a newer file updates the meeting
t(ICS.uid('room', 'a1b2-c3'), 'room-a1b2-c3@waad', 'stable uid from kind and id');
t(ICS.uid('room', 'x<y>;z'), 'room-xyz@waad', 'uid keeps safe characters only');
const d = ICS.doc([{ uid: ICS.uid('room', '1'), title: 'اجتماع الميزانية; الربع الأول, 2027', start: '2026-12-24T10:00', end: '2026-12-24T11:30', place: 'قاعة 1', note: 'سطر\nثان' },
  { uid: ICS.uid('hol', '2'), title: 'إجازة', start: '2026-12-25', allDay: true },
  { uid: ICS.uid('room', '3'), title: 'ملغى', start: '2026-12-26T09:00', end: '2026-12-26T10:00', cancelled: true, seq: 2 }], { now, title: 'حجوزاتي' });
const lines = d.split('\r\n');
t(lines[0], 'BEGIN:VCALENDAR', 'starts the calendar');
t(d.endsWith('END:VCALENDAR\r\n'), true, 'ends with CRLF');
t(lines.includes('DTSTART:20261224T070000Z') && lines.includes('DTEND:20261224T083000Z'), true, 'a timed meeting in UTC');
t(lines.includes('DTSTART;VALUE=DATE:20261225') && lines.includes('DTEND;VALUE=DATE:20261226'), true, 'an all-day event ends the next day (exclusive)');
t(lines.some(l => l === 'SUMMARY:اجتماع الميزانية\\; الربع الأول\\, 2027'), true, 'semicolons and commas escaped');
t(lines.includes('DESCRIPTION:سطر\\nثان'), true, 'a new line is \\n');
t(lines.includes('STATUS:CANCELLED') && lines.includes('SEQUENCE:2'), true, 'a cancelled booking updates the calendar');
t(lines.includes('DTSTAMP:20261223T090000Z'), true, 'stamp');
t(lines.filter(l => l === 'BEGIN:VEVENT').length, 3, 'three events');
// long lines are folded at 75 octets without breaking an Arabic letter
const long = ICS.fold('SUMMARY:' + 'ميزانية '.repeat(20));
t(long.split('\r\n').every(l => Buffer.byteLength(l, 'utf8') <= 75), true, 'folded lines ≤ 75 octets');
t(long.split('\r\n').slice(1).every(l => l.startsWith(' ')), true, 'continuation lines start with a space');
t(long.split('\r\n').map((l, i) => i ? l.slice(1) : l).join(''), 'SUMMARY:' + 'ميزانية '.repeat(20), 'unfolding gives the line back');
console.log(`ics: ${ok} passed, ${bad} failed`); if (bad) process.exit(1);
