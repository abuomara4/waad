// node site/duty_topics.js — what Rasheed says about each duty of #/duties, taken from app/src/duties_lib.js (one text, never written twice).
// Writes site/kb/rasheed_duties.json; app/tests/duties_test.js refuses a file older than the rules.
const D = require('../app/src/duties_lib.js'), fs = require('fs'), path = require('path');
const end = s => /[.!؟?]$/.test(s) ? s : s + '.', rows = D.R.map(r => ({ k: r.k, t: r.t, u: r.u[0][2], src: r.u.map(u => u.slice(0, 2)), b: !!r.b, x: [0, 1].map(i => [end(r.n[i]), r.p ? end(r.p[i]) : ''].filter(Boolean).join(' ')) }));
if (require.main === module) { fs.writeFileSync(path.join(__dirname, 'kb/rasheed_duties.json'), JSON.stringify(rows, null, 1) + '\n'); console.log('rasheed_duties.json:', rows.length); }
module.exports = rows;
