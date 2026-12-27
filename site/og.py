"""Renders site/og.png (1200x630), the preview image shown when the landing page link is shared (WhatsApp, X, LinkedIn).
Run: python3 site/og.py  (needs playwright + chromium). Uses the official logo from app/src/core.js."""
import base64, os, re
from playwright.sync_api import sync_playwright
D = os.path.dirname(os.path.abspath(__file__))
logo = re.search(r"LOGO_D = '(data:image/webp;base64,[^']+)'", open(os.path.join(D, '..', 'app', 'src', 'core.js'), encoding='utf-8').read()).group(1)
html = '''<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8">
<link href="https://fonts.googleapis.com/css2?family=IBM+Plex+Sans+Arabic:wght@400;600;700&display=swap" rel="stylesheet">
<style>*{box-sizing:border-box;margin:0}body{width:1200px;height:630px;font-family:"IBM Plex Sans Arabic",sans-serif;color:#fff;
background:radial-gradient(900px 420px at 88% -10%,rgba(184,137,58,.30),transparent 60%),radial-gradient(700px 420px at 0% 110%,rgba(37,99,235,.30),transparent 60%),#142039;
padding:70px 80px;display:flex;flex-direction:column;justify-content:space-between}
.top{display:flex;flex-direction:column;align-items:flex-start;gap:26px}img{height:84px}.ph{position:absolute;left:0;top:0;width:620px;height:630px;object-fit:cover;object-position:left top}.fd{position:absolute;left:0;top:0;width:620px;height:630px;background:linear-gradient(to left,#142039 0%,rgba(20,32,57,.75) 12%,rgba(20,32,57,0) 34%)}body>div{position:relative}.tag{font-size:30px;font-weight:600;color:#C9B27B}h1{font-size:50px;line-height:1.25;font-weight:700}h1 b{color:#C9B27B}
p{font-size:27px;color:#cbd5e1;margin-top:18px;line-height:1.6}.tags{display:flex;gap:14px;flex-wrap:wrap}
.tags span{border:1px solid rgba(255,255,255,.22);border-radius:999px;padding:8px 22px;font-size:24px;color:#e2e8f0}</style></head><body>
<img class="ph" src="HERO"><div class="fd" style="position:absolute"></div>
<div class="top"><img src="LOGO"><div class="tag">حلول دقيقة .. لوعد موثوق</div></div>
<div><h1>إدارة المنشأة كاملة<br>في <b>نظام واحد</b></h1><p>للشركات والمجموعات متعددة الفروع.</p></div>
<div></div></body></html>'''.replace('LOGO', logo).replace('HERO', 'data:image/webp;base64,' + base64.b64encode(open(os.path.join(D, 'img', 'hero-ar-2800.webp'), 'rb').read()).decode())
with sync_playwright() as p:
    b = p.chromium.launch(); pg = b.new_page(viewport={'width': 1200, 'height': 630})
    pg.set_content(html, wait_until='networkidle'); pg.wait_for_timeout(500)
    pg.screenshot(path=os.path.join(D, 'og.png')); b.close()
print('wrote site/og.png', os.path.getsize(os.path.join(D, 'og.png')), 'bytes')
