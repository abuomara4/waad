// every word of the tour, in Arabic and English (claims only what Waad does; numbers from the system)
export type Lang = 'ar' | 'en' | 'ur' | 'hi' | 'tl' | 'bn' | 'zh';
import XL from './copy-xl.json';   // the workers' languages (2026-12-13): translated, then reviewed
export type Feature = {shot: string; kicker: string; title: string; gold: string[]; points: string[]};

export const COPY: Record<Lang, {
  hook1: string; hook2: string; hookGold: string[]; hookSub: string;
  features: Feature[];
  numbers: {to: number; label: string}[];
  cta: string; ctaGold: string[]; ctaSub: string; start: string;
}> = {
  ar: {
    hook1: 'منشأتك كاملة،', hook2: 'في نظام واحد', hookGold: ['نظام', 'واحد'],
    hookSub: 'الموارد البشرية · المالية · المبيعات · المخزون · المشاريع · القانونية · الحوكمة',
    features: [
      {shot: 'dash', kicker: 'الموارد البشرية', title: 'كل موظفيك في لوحة واحدة', gold: ['لوحة', 'واحدة'], points: ['الحضور والإجازات لحظة بلحظة', 'تنبيهات العقود والوثائق', 'التوطين والدوران بنظرة']},
      {shot: 'payroll', kicker: 'الرواتب', title: 'مسير رواتب حسب نظام العمل', gold: ['نظام', 'العمل'], points: ['الإضافي والغياب والتأمينات تلقائيا', 'اعتماد على ثلاث مراحل', 'ملف حماية الأجور وملف البنك']},
      {shot: 'compliance', kicker: 'الامتثال', title: 'امتثالك كاملا في صفحة واحدة', gold: ['صفحة', 'واحدة'], points: ['حماية الأجور والتأمينات', 'انتهاء الوثائق والعقود', 'متابعة نطاقات']},
      {shot: 'invoice', kicker: 'المبيعات', title: 'فواتير إلكترونية متوافقة مع زاتكا', gold: ['زاتكا'], points: ['فاتورة ضريبية برمز QR', 'عروض أسعار وأوامر بيع', 'تذكير العملاء بالمتأخرات']},
      {shot: 'reports', kicker: 'المالية', title: 'قوائم مالية تُحدَّث مع كل عملية', gold: ['كل', 'عملية'], points: ['قيود تلقائية من كل مستند', 'ميزان المراجعة والقوائم المالية', 'ضريبة القيمة المضافة والزكاة']},
      {shot: 'items', kicker: 'العمليات', title: 'المخزون والمشتريات والمشاريع', gold: ['والمشاريع'], points: ['مستودعات وجرد وتصنيع', 'دورة شراء كاملة', 'مشاريع ومستخلصات']},
      {shot: 'legal', kicker: 'الشؤون القانونية', title: 'قضاياك وعقودك ومحاميك في مكان واحد', gold: ['مكان', 'واحد'], points: ['القضايا والجلسات والوكالات', 'عقود بتوقيع إلكتروني', 'مكاتب محاماة شريكة بالمحادثة والمكالمة']},
      {shot: 'gov', kicker: 'للشركات الكبرى', title: 'حوكمة ومجلس إدارة وتقنية معلومات', gold: ['حوكمة'], points: ['اجتماعات وقرارات وتصويت إلكتروني', 'جدول الصلاحيات ومسارات الاعتماد', 'طلبات الدعم الفني ومستوى الخدمة']},
      {shot: 'service', kicker: 'خدمة العملاء', title: 'عملاؤك وفريقك على تواصل دائم', gold: ['تواصل', 'دائم'], points: ['البريد ومحادثة موقعك تصبح تذاكر', 'زيارات الفنيين بتوقيع العميل', 'محادثة داخلية ومتجر إلكتروني']},
      {shot: 'offices', kicker: 'المكاتب المهنية', title: 'مكاتب المحاماة والمحاسبة داخل وعد', gold: ['داخل', 'وعد'], points: ['أنت توافق على ما يراه المكتب', 'مستندات وقيود مقترحة ورسائل', 'سجل بكل ما فتحه المكتب']},
    ],
    numbers: [{to: 370, label: 'نموذجا جاهزا بالعربي والإنجليزي'}, {to: 9, label: 'إدارات في نظام واحد'}, {to: 7, label: 'لغات يقرأ بها كل موظف'}, {to: 14, label: 'يوما تجربة مجانية'}],
    start: 'ابدأ تجربتك الآن',
    cta: 'جرّب وعد مجانًا', ctaGold: ['مجانًا'], ctaSub: 'وادفع بعد اعتماد أول مسير رواتب صحيح · حلول دقيقة.. لوعد موثوق',
  },
  en: {
    hook1: 'Your whole company,', hook2: 'in one system', hookGold: ['one', 'system'],
    hookSub: 'HR · Finance · Sales · Inventory · Projects · Legal · Governance',
    features: [
      {shot: 'dash', kicker: 'Human resources', title: 'Your whole team on one dashboard', gold: ['one', 'dashboard'], points: ['Attendance and leave in real time', 'Contract and document alerts', 'Saudization and turnover at a glance']},
      {shot: 'payroll', kicker: 'Payroll', title: 'Payroll by the Saudi Labor Law', gold: ['Labor', 'Law'], points: ['Overtime, absence and GOSI calculated', 'Three-step approval', 'Wage protection and bank files']},
      {shot: 'compliance', kicker: 'Compliance', title: 'All your compliance on one page', gold: ['one', 'page'], points: ['Wage protection and GOSI', 'Expiring documents and contracts', 'Nitaqat follow-up']},
      {shot: 'invoice', kicker: 'Sales', title: 'ZATCA-compatible e-invoices', gold: ['ZATCA-compatible'], points: ['Tax invoices with a QR code', 'Quotations and sales orders', 'Overdue reminders to customers']},
      {shot: 'reports', kicker: 'Finance', title: 'Statements updated with every transaction', gold: ['every', 'transaction'], points: ['Automatic entries from every document', 'Trial balance and financial statements', 'VAT and zakat']},
      {shot: 'items', kicker: 'Operations', title: 'Inventory, purchasing and projects', gold: ['projects'], points: ['Warehouses, counts and manufacturing', 'A complete purchasing cycle', 'Projects and progress claims']},
      {shot: 'legal', kicker: 'Legal affairs', title: 'Cases, contracts and lawyers in one place', gold: ['one', 'place'], points: ['Cases, hearings and powers of attorney', 'Contracts with e-signature', 'Partner law firms with chat and calls']},
      {shot: 'gov', kicker: 'For large companies', title: 'Governance, the board and IT', gold: ['Governance'], points: ['Meetings, resolutions and e-voting', 'Delegation of authority and approval routes', 'IT tickets and service levels']},
      {shot: 'service', kicker: 'Customer service', title: 'Customers and team always in touch', gold: ['always', 'in', 'touch'], points: ['E-mail and website chat become tickets', 'Field visits signed by the customer', 'Team chat and an online store']},
      {shot: 'offices', kicker: 'Professional offices', title: 'Law and accounting offices, inside Waad', gold: ['inside', 'Waad'], points: ['You approve what the office sees', 'Documents, proposed entries and messages', 'A record of everything it opened']},
    ],
    numbers: [{to: 370, label: 'ready forms in Arabic and English'}, {to: 9, label: 'departments in one system'}, {to: 7, label: 'languages for every employee'}, {to: 14, label: 'days free trial'}],
    start: 'Start your free trial',
    cta: 'Try Waad free', ctaGold: ['free'], ctaSub: 'and pay after your first correct payroll is approved · Precise solutions, a promise you can trust',
  },
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  ...(XL as any),
};
