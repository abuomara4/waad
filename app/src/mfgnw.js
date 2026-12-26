'use strict';
/* ===== 0325: manufacturing inside other pages — the bell and the menu (shop-floor workers, engineering changes waiting for the
   caller) and the production box of a sales order. The screens themselves are in mfgnv.js (loaded on their first visit). ===== */
async function mfgNotifs(add, safe) {
  if (!S.cid || !S.session || !modOn('stock')) return;
  const r = await safe(db.rpc('mfg_alerts', { p_company: S.cid })); if (!r) return;
  const fl = !!r.floor; if (fl !== !!S.floor8) { S.floor8 = fl; NAVC.redraw = 1; }
  if (r.running) add(r.running + ' ' + tr('عمل جارٍ في أرضية المصنع'), '#/myfloor');
  if (r.eco) add(r.eco + ' ' + tr('أوامر تغيير هندسي بانتظار اعتمادك'), '#/bomver?t=eco', { hot: 1 });
}
// an order finished in one step as before 0325; any other goes through «تنفيذ الإنتاج»
const mfgPlain = o => !(o.wip || n0(o.qty_done) || n0(o.scrap_done) || o.bom_alt || (o.outputs || []).length || (o.src_wh_id && o.src_wh_id !== o.warehouse_id));
async function soMfgBox(page, doc, lines, open) {
  if (!(can('stock') || can('sales')) || (typeof usesOn === 'function' && !usesOn('mfg'))) return;
  const r = await db.rpc('so_mfg_list', { p_order: doc.id }).catch(() => null); if (!r || (!r.lines.length && !r.orders.length)) return;
  const need = l => Math.max(0, r2(n0(l.open) - n0(l.covered)));
  const card = document.createElement('div'); card.className = 'card';
  card.innerHTML = `<h2>${esc(tr('التصنيع لهذا الأمر'))}</h2>${tbl([{ t: 'الصنف', h: l => `<span data-nt>${esc(l.name)}</span>` }, { t: 'غير مسلّم', r: 1, h: l => `<span class="num">${qtyTxt(l.open)}</span>` },
      { t: 'في أوامر إنتاج', r: 1, h: l => `<span class="num">${qtyTxt(l.covered)}</span>` }, { t: 'المتوفر', r: 1, h: l => `<span class="num">${qtyTxt(l.free)}</span>` }], r.lines, { search: false, page: false })}
    ${r.orders.length ? `<p class="small">${r.orders.map(o => `<a class="num" href="#/mfgexec/${o.id}">${esc(o.no)}</a> <span data-nt>${esc(o.item)}</span> × <span class="num">${qtyTxt(o.qty)}</span>`).join(' · ')}</p>` : ''}
    ${open && can('stock') && r.lines.some(l => need(l) > 0) ? `<button type="button" class="btn" id="mfgsm">${esc(tr('أمر إنتاج لهذا الأمر'))}</button>` : ''}`;
  page.appendChild(card);
  const b = $('#mfgsm', card); if (!b) return;
  b.onclick = () => { const d = modal(tr('أمر إنتاج لهذا الأمر'), r.lines.filter(l => need(l) > 0).map(l => `<label class="row small" style="gap:8px;margin:4px 0" data-mfgl="${l.line}"><span style="flex:2" data-nt>${esc(l.name)}</span><input type="number" min="0" step="0.001" value="${need(l)}" style="width:110px"> <span class="muted">${esc(uN(l.unit) || '')}</span></label>`).join('')
      + field('تاريخ الإنتاج المخطط', `<input type="date" name="d" value="${today()}">`), { ok: 'إنشاء', onOk: async f => {
      const n = await db.rpc('so_make', { p_order: doc.id, p_lines: $$('[data-mfgl]', d).map(x => ({ line: +x.dataset.mfgl, qty: +$('input', x).value || 0, date: f.d })) }); toast(tr('أُنشئت أوامر الإنتاج') + ': ' + n); route(); } }); };
}
