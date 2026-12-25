/* 0359: «I am not a robot» (Cloudflare Turnstile) for the sign-in service: sign-in, sign-up, password recovery and the accounts HR makes.
   READY BUT OFF: with no site key (config/site.json login_captcha_key, public) nothing here runs, nothing is loaded from outside and the
   page's CSP does not even name Cloudflare. The secret never comes here: it is typed in Supabase only (docs/ops/login-protection.md).
   A token is good for one request and five minutes, so each request gets its own; the person sees the box only when Cloudflare asks. */
const CAP_MSG = { load: 'تعذّر تحميل خدمة التحقق من أنك لست روبوتا، وقد تكون شبكتك تمنعها. جرّب شبكة أخرى أو بيانات الجوال، أو اطلب من مسؤول الشبكة السماح بخدمة التحقق من كلاودفلير، ثم أعد المحاولة',
  run: 'لم يكتمل التحقق من أنك لست روبوتا. أعد المحاولة، وإن تكرر ذلك فجرّب متصفحا أو شبكة أخرى', slow: 'انتهى وقت التحقق من أنك لست روبوتا. أعد المحاولة' };
const capOn = () => !!CFG.captcha && !DEMO;
let capLib = null;   // one load per page; a failed one may be tried again
function capLoad() {
  if (window.turnstile) return Promise.resolve(window.turnstile);
  return capLib || (capLib = new Promise((ok, no) => {
    const s = document.createElement('script'), bad = () => { clearTimeout(t); capLib = null; s.remove(); no(new ApiError(tr(CAP_MSG.load), 0)); }, t = setTimeout(bad, 15000);
    window.waadCaptcha = () => { clearTimeout(t); ok(window.turnstile); };
    s.src = 'https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit&onload=waadCaptcha'; s.async = true; s.onerror = bad; document.head.appendChild(s);
  }));
}
// the sign-in screens fetch the library while the person types; a failure is told when he presses the button
const capWarm = () => { if (capOn()) capLoad().catch(() => {}); };
async function capToken() {
  if (!capOn()) return null;
  const ts = await capLoad(), dl = $('dialog[open]'), at = dl ? $('form', dl) || dl : $('.auth form') || $('.auth .card') || document.body;
  const box = document.createElement('div'); box.className = 'capbox'; box.setAttribute('role', 'group'); box.setAttribute('aria-label', tr('التحقق من أنك لست روبوتا'));
  box.innerHTML = `<p class="small" role="status" hidden style="margin:10px 0 6px">${esc(tr('أكمل هذا التحقق، ثم نتابع وحدنا.'))}</p><div data-nt></div>`; at.appendChild(box);
  return new Promise((ok, no) => {
    let id = null, done = false, t = null;
    const end = (f, v) => { if (done) return; done = true; clearTimeout(t); setTimeout(() => { try { ts.remove(id); } catch (e) { /* already gone */ } box.remove(); }, 0); f(v); };
    const fail = k => end(no, new ApiError(tr(CAP_MSG[k]), 0)), limit = ms => { clearTimeout(t); t = setTimeout(() => fail('slow'), ms); };
    limit(30000);
    try {
      id = ts.render(box.lastChild, { sitekey: CFG.captcha, action: 'login', appearance: 'interaction-only', retry: 'never', theme: document.documentElement.dataset.theme === 'light' ? 'light' : 'dark',
        size: at.clientWidth && at.clientWidth < 320 ? 'compact' : 'flexible', language: XL ? 'auto' : LANG === 'en' ? 'en' : 'ar',
        callback: v => end(ok, v), 'error-callback': () => { fail('run'); return true; }, 'timeout-callback': () => fail('slow'), 'expired-callback': () => fail('slow'), 'unsupported-callback': () => fail('run'),
        'before-interactive-callback': () => { limit(180000); box.firstChild.hidden = false; box.scrollIntoView({ block: 'nearest' }); } });
    } catch (e) { fail('run'); }
  });
}
