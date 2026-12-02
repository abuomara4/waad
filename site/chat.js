/* Waad website chat (0188): put on a company's own site as
   <script src="https://…/site/chat.js" data-key="<32-hex>" data-lang="ar" async></script>
   It adds one round button; pressing it opens site/chat.html in a small frame. No cookies, no tracking. */
(function () {
  var s = document.currentScript; if (!s) return;
  var k = (s.getAttribute('data-key') || '').toLowerCase(); if (!/^[0-9a-f]{32}$/.test(k)) return;
  var lang = s.getAttribute('data-lang') === 'en' ? 'en' : 'ar', src = new URL('chat.html', s.src).href + '?k=' + k + '&lang=' + lang;
  var side = lang === 'en' ? 'right' : 'left', open = false, fr = null;
  var b = document.createElement('button'); b.type = 'button'; b.setAttribute('aria-label', lang === 'en' ? 'Chat with us' : 'تحدث معنا'); b.textContent = '💬';
  b.style.cssText = 'position:fixed;bottom:18px;' + side + ':18px;z-index:2147483000;width:56px;height:56px;border-radius:50%;border:0;background:#1B6CC9;color:#fff;font-size:24px;cursor:pointer;box-shadow:0 4px 14px rgba(0,0,0,.25)';
  b.onclick = function () {
    open = !open;
    if (!fr) { fr = document.createElement('iframe'); fr.src = src; fr.title = b.getAttribute('aria-label');
      fr.style.cssText = 'position:fixed;bottom:84px;' + side + ':18px;z-index:2147483000;width:min(360px,calc(100vw - 36px));height:min(540px,calc(100vh - 110px));border:1px solid #e3e6ec;border-radius:12px;background:#fff;box-shadow:0 8px 30px rgba(0,0,0,.25)';
      document.body.appendChild(fr); }
    fr.style.display = open ? 'block' : 'none'; b.textContent = open ? '×' : '💬';
  };
  (document.body ? Promise.resolve() : new Promise(function (r) { document.addEventListener('DOMContentLoaded', r); })).then(function () { document.body.appendChild(b); });
})();
