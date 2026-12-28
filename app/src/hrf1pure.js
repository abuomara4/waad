/* ===== 0337 HR free fixes (f1) — pure logic, no screen code (tests: node app/tests/hrf1_test.js) =====
   subOf:     the HR menu's sub-section of a screen (the headings of the HR capability list): dashboard and compliance, people and
              structure, attendance / shifts / leave, payroll and insurance, end of service, recruiting and onboarding, performance /
              training / talent, Saudi compliance and expatriates, safety and employee relations; anything else falls under «أخرى».
   split:     a long menu group's links in those sub-sections, in this order, each link once (a merged entry goes by its first screen);
              a group of `min` links or fewer stays flat (null).
   absentNow: the team members not punched in although their shift began more than `grace` minutes ago (Riyadh clock «HH:MM»).
   pkce:      the PKCE pair for Microsoft sign-in: a verifier of 64 URL-safe characters from the random bytes given. */
const HF1 = (() => {
  const SUBS = [
    ['اللوحة والامتثال', ['hrdash', 'compliance', 'hrstart', 'grouphr', 'wpsindex', 'hrreports', 'hranalytics']],
    ['الموظفون والهيكل', ['employees', 'docs', 'org', 'orgplan', 'positions', 'grades', 'jobdesc', 'jobhistory', 'workforce', 'paybudget', 'permissions', 'roles', 'delegate', 'reqforms', 'workflows', 'policies', 'forms']],
    ['الحضور والورديات والإجازات', ['att', 'kiosks', 'attreport', 'attreview', 'attfaces', 'facecfg', 'attdevices', 'roster', 'autoroster', 'flexshifts', 'leavecal', 'leavebal', 'leavepol', 'leaveplan', 'absence', 'otbudget']],
    ['الرواتب والتأمينات', ['payroll', 'paygroups', 'offcycle', 'retro', 'payhelp', 'payvar', 'gosirecon', 'housingadv', 'costsplit', 'leaveadv', 'dailypay', 'abroad', 'loans', 'estabs', 'inkind', 'commissions', 'payslipmail', 'insurance', 'insfile', 'empcost']],
    ['نهاية الخدمة', ['eos', 'dues', 'clearance', 'eosliab', 'exitresults']],
    ['التوظيف والتهيئة', ['recruit', 'candhub', 'offers', 'interviews', 'talentpool', 'referrals', 'recruitabroad', 'formeremps', 'onboarding', 'onboardplus', 'onbprogress', 'probation']],
    ['الأداء والتدريب والمواهب', ['perfcycle', 'reviews', 'myperf', 'perfsetup', 'pip', 'okrs', 'deptwork', 'salaryreview', 'merit', 'lti', 'competencies', 'succession', 'ninebox', 'careerpaths', 'payequity', 'training', 'traincal', 'trainplan', 'traindisc', 'idp', 'courses', 'hadaf']],
    ['الامتثال السعودي والوافدون', ['nitaqat', 'profwage', 'expats', 'govfees', 'housing', 'travel', 'govaffairs', 'govviol', 'housingtix', 'housinginsp', 'camptrans']],
    ['السلامة والعلاقات العمالية', ['safety', 'safetykpi', 'hse', 'safetyinsp', 'penalties', 'workreg', 'grievances', 'announcements', 'surveys', 'pulse']]];
  const OTHER = 'أخرى';
  const key = h => String(h || '').split('?')[0].split('/')[1] || '';
  const subOf = h => { const k = key(h); const s = SUBS.find(x => x[1].includes(k)); return s ? s[0] : OTHER; };
  const split = (items, min = 14) => {
    const links = (items || []).filter(i => i && i.h);
    if (links.length <= min) return null;
    const by = new Map(SUBS.map(s => [s[0], []]).concat([[OTHER, []]]));
    const seen = new Set();
    links.forEach(i => { if (seen.has(i.h)) return; seen.add(i.h); by.get(subOf(i.h)).push(i); });
    return [...by.entries()].filter(([, l]) => l.length).map(([sub, l]) => ({ sub, items: l }));
  };
  const mins = t => { const m = /^(\d{1,2}):(\d{2})/.exec(String(t || '')); return m ? +m[1] * 60 + +m[2] : null; };
  const absentNow = (rows, now, grace = 30) => {
    const n = mins(now); if (n == null) return [];
    return (rows || []).filter(r => r && r.st === 'none' && mins(r.shift_start) != null && n - mins(r.shift_start) > grace);
  };
  const pkce = bytes => { const A = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    return Array.from(bytes || []).slice(0, 64).map(b => A[b % A.length]).join(''); };
  const b64url = bytes => { let s = ''; Array.from(bytes || []).forEach(b => s += String.fromCharCode(b));
    return (typeof btoa === 'function' ? btoa(s) : Buffer.from(s, 'binary').toString('base64')).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, ''); };
  return { SUBS, OTHER, subOf, split, absentNow, pkce, b64url, mins };
})();
if (typeof module !== 'undefined') module.exports = HF1;
