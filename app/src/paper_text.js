'use strict';
/* 0420: the words that go with each of Waad's papers, by e-mail and by WhatsApp, in Arabic and in English. {who} the customer, {no} the number,
   {until} the last day of a quotation. The sender edits them before they leave; the owner may keep his own wording for a kind. */
const PAPER_T = {
  quote: { n: ['عرض سعر وعد', 'Waad quotation'], ar: ['عرض سعر من وعد رقم {no}', 'شكرا لاهتمامكم بنظام وعد.\nنرفق لكم عرض السعر رقم {no} الخاص بـ{who}، وهو ساري حتى {until}. يوضح العرض ما يشمله الاشتراك والسعر وطريقة الدفع.\nللموافقة، وقعوا على العرض وأعيدوه إلينا، ونكمل معكم خطوات التعاقد. ويسعدنا الرد على أي سؤال.'],
    en: ['Quotation {no} from Waad', 'Thank you for your interest in Waad.\nPlease find attached quotation {no} for {who}, valid until {until}. It sets out what the subscription includes, the price and how it is paid.\nTo go ahead, please sign it and send it back to us, and we will take you through the contract. We are glad to answer any question.'] },
  invoice: { n: ['فاتورة وعد', 'Waad invoice'], ar: ['فاتورة اشتراككم في وعد رقم {no}', 'شكرا لكم، وصلتنا دفعتكم.\nنرفق لكم الفاتورة رقم {no} الخاصة باشتراك {who} في نظام وعد.\nإذا احتجتم إلى تعديل في بيانات الفاتورة، ردوا على هذه الرسالة.'],
    en: ['Your Waad invoice {no}', 'Thank you, we have received your payment.\nPlease find attached invoice {no} for the Waad subscription of {who}.\nIf any detail on the invoice needs correcting, just reply to this message.'] },
  credit: { n: ['إشعار دائن وعد', 'Waad credit note'], ar: ['إشعار دائن من وعد رقم {no}', 'نرفق لكم الإشعار الدائن رقم {no} الخاص بـ{who}، عن المبلغ الذي رُدّ لكم من اشتراك وعد.\nيسعدنا الرد على أي استفسار.'],
    en: ['Credit note {no} from Waad', 'Please find attached credit note {no} for {who}, for the amount refunded from your Waad subscription.\nWe are glad to answer any question.'] },
  receipt: { n: ['سند قبض وعد', 'Waad receipt voucher'], ar: ['سند قبض من وعد رقم {no}', 'نشكركم على السداد.\nنرفق لكم سند القبض رقم {no} إثباتا لاستلام المبلغ من {who}. نأمل الاحتفاظ به في سجلاتكم.'],
    en: ['Receipt voucher {no} from Waad', 'Thank you for your payment.\nPlease find attached receipt voucher {no}, confirming the amount received from {who}. Please keep it for your records.'] },
  payment: { n: ['سند صرف وعد', 'Waad payment voucher'], ar: ['سند صرف من وعد رقم {no}', 'نرفق لكم سند الصرف رقم {no} عن المبلغ المدفوع إلى {who}.\nنأمل توقيع خانة المستلم وإعادة نسخة إلينا.'],
    en: ['Payment voucher {no} from Waad', 'Please find attached payment voucher {no} for the amount paid to {who}.\nPlease sign as the receiver and send a copy back to us.'] },
  thanks: { n: ['شهادة شكر وتقدير', 'Certificate of appreciation'], ar: ['شهادة شكر وتقدير من وعد', 'يسعدنا أن نرفق لكم شهادة شكر وتقدير باسم {who}.\nنقدر ما قدمتموه، ونتمنى لكم دوام التوفيق.'],
    en: ['A certificate of appreciation from Waad', 'We are pleased to attach a certificate of appreciation in the name of {who}.\nWe value what you have done, and wish you continued success.'] },
  agreement: { n: ['غلاف اتفاقية وعد', 'Waad agreement cover'], ar: ['اتفاقية وعد رقم {no}', 'نرفق لكم غلاف الاتفاقية رقم {no} بين وعد و{who}.\nنأمل مراجعة البيانات والتأكد من اسم المخول بالتوقيع وصفته، ثم التوقيع والختم وإعادة نسخة إلينا.'],
    en: ['Waad agreement {no}', 'Please find attached the cover of agreement {no} between Waad and {who}.\nPlease check the details and the name and title of the authorised signatory, then sign, stamp and send a copy back to us.'] } };
// the e-mail (subject, text) and the WhatsApp message of a paper; own = the owner's kept wording for this kind and language
function paperText(kind, lang, c, own) {
  const en = lang === 'en', t = PAPER_T[kind], o = own || {}, hi = c.to ? (en ? 'Dear ' + c.to + ',' : 'الأستاذ/ة ' + c.to + ' المحترم/ة،') : '', fill = s => String(s || '').replace(/\{who\}/g, c.who || '').replace(/\{no\}/g, c.no || '').replace(/\{until\}/g, c.until || '');
  const [s, b] = t[en ? 'en' : 'ar'], head = [hi, en ? 'Greetings,' : 'السلام عليكم ورحمة الله وبركاته،'].filter((x, i) => x && !(en && hi && i)).join('\n'), foot = en ? 'Kind regards,\nThe Waad team' : 'مع خالص التحية،\nفريق وعد';
  return { subject: fill(o.subject || s), mail: [head, fill(o.mail || b), foot].join('\n\n'), wa: [head, fill(o.wa || b), foot].join('\n\n') };
}
// what the owner typed, back to a wording for the next customer: his greeting and ending stay the system's
function paperKeep(text, lang, c) {
  let s = String(text || '').split(/\n\s*\n/); if (s.length > 2) s = s.slice(1, -1); s = s.join('\n\n'); [['who', c.who], ['no', c.no], ['until', c.until]].forEach(([k, v]) => { if (v && String(v).length > 2) s = s.split(v).join('{' + k + '}'); }); return s;
}
const paperName = (kind, lang, who, no) => [PAPER_T[kind].n[lang === 'en' ? 1 : 0], who, no].filter(Boolean).join(' - ').replace(/[\\/:*?"<>|\u2066-\u2069\u2060]+/g, ' ').replace(/\s+/g, ' ').trim().slice(0, 160);
