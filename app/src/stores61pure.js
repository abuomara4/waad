'use strict';
/* ===== 0361: linked stores (Salla, Zid) — the words and small decisions of the screen, without the page (node test: app/tests/stores61_test.js) ===== */
const STP = (() => {
  const PLAT = { salla: 'سلة', zid: 'زد' };
  const LINK = { on: ['مربوط', 'ok'], paused: ['موقوف مؤقتا', 'wait'], reconnect: ['يحتاج إعادة ربط', 'bad'], off: ['مفصول', ''] };
  const ORD = { held: ['ينتظر المراجعة', 'bad'], unpaid: ['ينتظر الدفع', 'wait'], ready: ['جاهز للقبول', 'info'], accepted: ['قُبل', 'ok'], cancelled: ['أُلغي في المتجر', ''], dismissed: ['أُغلق', ''] };
  const PAY = { paid: 'مدفوع في المتجر', cod: 'الدفع عند الاستلام', unpaid: 'لم يُدفع بعد', check: 'تحقق من وصول الدفعة' };
  const ATT = { cancelled: 'أُلغي في المتجر بعد قبوله: ألغِ أمر البيع، أو أصدر إشعارا دائنا إن صدرت الفاتورة', refund: 'رُدّ مبلغ في المتجر بعد القبول: راجع أمر البيع والفاتورة', changed: 'تغيّر مجموع الطلب في المتجر بعد قبوله: راجع أمر البيع' };
  // why an order waits, and what to do about it
  const WHY = { items: 'صنف في الطلب غير معروف في وعد: اختر صنفه أدناه', phone: 'جوال العميل ناقص: أكمله أدناه', name: 'اسم العميل ناقص: أكمله أدناه', total: 'بنود الطلب لا تعطي مجموع المتجر: راجعه في المتجر، أو أدخله يدويا وأغلقه هنا', lines: 'أسعار البنود لا تعطي مجموعها في المتجر: أدخله يدويا وأغلقه هنا',
    tax: 'ضريبة الطلب لا توافق 15% أو أن المنشأة بلا رقم ضريبي في وعد: راجع إعداد الضريبة', currency: 'الطلب بعملة غير الريال: أدخله يدويا وأغلقه هنا', qty: 'كمية أو مبلغ غير صحيح في أحد البنود', fields: 'مبلغ ناقص في بيانات الطلب من المتجر', refund: 'رُدّ جزء من مبلغه قبل قبوله: أدخل الباقي يدويا وأغلقه هنا' };
  const ERR = { auth: 'لم يعد المتجر يقبل الربط: أعد ربطه من جديد', rate: 'طلبات كثيرة على المتجر، يعيد وعد المحاولة وحده', down: 'المتجر لا يرد الآن، يعيد وعد المحاولة وحده ولا يضيع طلب', scope: 'صلاحية ناقصة: افتح التطبيق في لوحة متجرك ووافق على صلاحياته ثم أعد الربط', hooks: 'التنبيه الفوري غير مفعّل، والطلبات تصل بالمزامنة الدورية', other: 'رد غير متوقع من المتجر، يعيد وعد المحاولة وحده' };
  const PERR = { refused: 'رفضه المتجر: راجع الصنف في لوحة المتجر', variant_price: 'سعر الخيارات لا يُرسل: عدّله في المتجر', location: 'لا يوجد موقع مخزون افتراضي في المتجر' };
  const BACK = { off: 'الربط مع هذه المنصة غير متاح بعد', state: 'انتهت مهلة الربط أو استُخدم الرابط من قبل: ابدأ من جديد', exchange: 'لم يكتمل الربط مع المتجر: ابدأ من جديد', store: 'لم يُعرف المتجر من حسابه: ابدأ من جديد' };
  // the goods of a handed over order, and the total of the orders picked (in halalas, so no float noise)
  const STOCK = { full: ['خرج من المخزون', 'ok'], part: ['خرج بعضه', 'wait'], none: ['لم يخرج', 'wait'], service: ['لا صنف مخزني', ''] };
  const total = rs => { const h = k => (rs || []).reduce((a, r) => a + Math.round((+r[k] || 0) * 100), 0) / 100; return { n: (rs || []).length, net: h('net'), vat: h('vat'), total: h('total') }; };
  // the day an earlier delivery's goods leave the books: its own while that is open (from = the first open day), else today
  const lateDay = (n, t) => n.from && String(n.from).slice(0, 10) > String(n.date).slice(0, 10) ? t : String(n.date).slice(0, 10);
  const why = r => (r || []).map(k => WHY[k] || WHY.fields);
  const canAccept = o => !!o && o.status === 'ready' && !!o.shop_order_id;
  const canFix = o => !!o && ['held', 'unpaid', 'ready'].includes(o.status);
  // the store's figures as the reviewer checks them: goods, delivery, fee, VAT, total; and whether they add up
  function sums(o) {
    const h = v => Math.round((+v || 0) * 100), by = k => (o.lines || []).filter(l => l.kind === k).reduce((a, l) => a + h(l.net), 0), g = by('item'), s = by('ship'), c = by('cod'), v = h(o.vat), t = h(o.total);
    return { goods: g / 100, ship: s / 100, cod: c / 100, vat: v / 100, total: t / 100, diff: (t - g - s - c - v) / 100 };
  }
  // a saved setting that sends something out needs its warehouse, and a person who read the warning
  const setErr = f => f.push_stock && !f.warehouse ? 'اختر المستودع الذي تُرسل كمياته' : !(+f.safety >= 0) ? 'كمية الأمان صفر أو أكثر' : '';
  return { PLAT, LINK, ORD, PAY, ATT, WHY, ERR, PERR, BACK, STOCK, total, lateDay, why, canAccept, canFix, sums, setErr };
})();
if (typeof module !== 'undefined') module.exports = STP;
