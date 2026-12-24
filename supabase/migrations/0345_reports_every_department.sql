-- 0345: the reports cover every department and reach its manager (owner, 2026-12-24: «باقي الأقسام الثانية ما ذكرتها … تقرير المالية
-- يصل إلى المدير المالي والموارد لمدير الموارد وهكذا»).
-- 1. dept_figs: each department's figures of any period beside a comparison period, and what waits in it now (level 2 urgent, 1 follow up).
--    The labels and the screens come with the figures, so the e-mail, the PDF and the interactive report say the same thing. Counts and
--    amounts only: no names, no whistleblowing, no confidential case.
-- 2. six more report sections: customer service, manufacturing and quality, IT, legal, governance, administrative services.
-- 3. the owner or an admin assigns each department's report to its manager from one screen, with a suggestion for every department.
create or replace function public.rpt_k(p_ar text, p_en text, p_url text, p_v numeric, p_p numeric default null, p_m boolean default false, p_good boolean default true) returns jsonb
language sql immutable set search_path = public as $$ select jsonb_build_object('ar', p_ar, 'en', p_en, 'url', p_url, 'v', coalesce(p_v, 0), 'p', p_p, 'm', p_m, 'g', p_good) $$;
create or replace function public.rpt_t(p_lv int, p_ar text, p_en text, p_url text, p_n bigint, p_old int default null, p_m numeric default null) returns jsonb
language sql immutable set search_path = public as $$ select case when coalesce(p_n, 0) > 0 then jsonb_strip_nulls(jsonb_build_object('lv', p_lv, 'ar', p_ar, 'en', p_en, 'url', p_url, 'n', p_n, 'old', case when p_old > 0 then p_old end, 'm', nullif(p_m, 0))) end $$;
create or replace function public.rpt_sec(p_k jsonb[], p_t jsonb[]) returns jsonb
language sql immutable set search_path = public as $$
  select jsonb_build_object('k', to_jsonb(p_k), 't', (select coalesce(jsonb_agg(x order by (x->>'lv')::int desc, i), '[]') from unnest(p_t) with ordinality u(x, i) where x is not null)) $$;
revoke all on function public.rpt_k(text, text, text, numeric, numeric, boolean, boolean), public.rpt_t(int, text, text, text, bigint, int, numeric), public.rpt_sec(jsonb[], jsonb[]) from public, anon, authenticated;

create or replace function public.dept_figs(p_company uuid, p_a date, p_b date, p_pa date, p_pb date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
-- [p_a, p_b) the period, [p_pa, p_pb) what it is compared with; «now» figures are of the moment it runs
declare t date := public.riyadh_today(); r jsonb := '{}'; n_ timestamptz := now();
  a timestamptz := p_a::timestamp at time zone 'Asia/Riyadh'; b timestamptz := p_b::timestamp at time zone 'Asia/Riyadh';
  pa timestamptz := p_pa::timestamp at time zone 'Asia/Riyadh'; pb timestamptz := p_pb::timestamp at time zone 'Asia/Riyadh';
  whole boolean := coalesce(nullif(current_setting('waad.rb', true), ''), '') = '';   -- a report of one branch has no company-wide department
  whs uuid[]; x record; y record; z record; w record;
begin
  whs := array(select id from public.warehouses where company_id = p_company and public.rb_ok(branch_id));
  if public.module_on(p_company, 'sales') then
    select count(*) filter (where kind = 'quote' and date >= p_a and date < p_b) q, count(*) filter (where kind = 'quote' and date >= p_pa and date < p_pb) qp,
           coalesce(sum(total) filter (where kind = 'order' and status <> 'cancelled' and date >= p_a and date < p_b), 0) o, coalesce(sum(total) filter (where kind = 'order' and status <> 'cancelled' and date >= p_pa and date < p_pb), 0) op,
           count(*) filter (where kind = 'quote' and status = 'open' and valid_until between t and t + 6) qe,
           count(*) filter (where kind = 'order' and status = 'open' and promised_on < t) ol, max(t - promised_on) filter (where kind = 'order' and status = 'open' and promised_on < t) old_
      into x from public.sales_orders where company_id = p_company and public.rb_ok(branch_id);
    select count(*) filter (where dstatus = 'delivered' and date >= p_a and date < p_b) d, count(*) filter (where dstatus = 'delivered' and date >= p_pa and date < p_pb) dp, count(*) filter (where dstatus = 'failed' and date >= t - 7) f
      into y from public.delivery_notes where company_id = p_company and status <> 'void' and (whole or warehouse_id = any(whs));
    r := r || jsonb_build_object('sales', public.rpt_sec(array[
      public.rpt_k('عروض الأسعار', 'Quotes', '#/quotes', x.q, x.qp), public.rpt_k('أوامر البيع', 'Sales orders', '#/orders', x.o, x.op, true), public.rpt_k('تسليمات اكتملت', 'Deliveries completed', '#/deliveries', y.d, y.dp)], array[
      public.rpt_t(2, 'أوامر بيع تجاوزت موعد التسليم', 'Sales orders past their promised date', '#/orders', x.ol, x.old_), public.rpt_t(1, 'عروض أسعار تنتهي خلال 7 أيام', 'Quotes expiring within 7 days', '#/quotes', x.qe),
      public.rpt_t(1, 'تسليمات لم تكتمل', 'Failed deliveries', '#/deliveries', y.f)]));
    select count(*) filter (where created_at >= a and created_at < b) c, count(*) filter (where created_at >= pa and created_at < pb) cp, count(*) filter (where resolved_at >= a and resolved_at < b) rs, count(*) filter (where resolved_at >= pa and resolved_at < pb) rp,
           count(*) filter (where live) o, count(*) filter (where live and ((first_reply_at is null and response_due < n_) or (paused_at is null and resolve_due < n_))) br,
           count(*) filter (where live and assigned_to is null) un, count(*) filter (where live and kind = 'complaint') cm, max(t - created_at::date) filter (where live and kind = 'complaint') cmo
      into x from (select *, status in ('new','open','waiting') live from public.service_tickets where company_id = p_company and merged_into is null and (whole or public.rb_ok(branch_id))) s;
    select count(*) filter (where status in ('scheduled','on_way') and scheduled_at < n_ - interval '2 hours') l into y from public.field_jobs where company_id = p_company and whole;
    r := r || jsonb_build_object('cs', public.rpt_sec(array[
      public.rpt_k('تذاكر جديدة', 'New tickets', '#/tickets', x.c, x.cp, false, false), public.rpt_k('تذاكر حُلّت', 'Tickets resolved', '#/tickets', x.rs, x.rp), public.rpt_k('تذاكر مفتوحة', 'Open tickets', '#/tickets', x.o)], array[
      public.rpt_t(2, 'تذاكر تجاوزت مهلة الخدمة', 'Tickets past their service time', '#/tickets', x.br), public.rpt_t(1, 'تذاكر بلا مسؤول', 'Unassigned tickets', '#/tickets', x.un),
      public.rpt_t(1, 'شكاوى مفتوحة', 'Open complaints', '#/complaints', x.cm, x.cmo), public.rpt_t(1, 'زيارات ميدانية فات موعدها', 'Field visits past their time', '#/fieldjobs', y.l)]));
  end if;
  if public.module_on(p_company, 'purch') then
    select count(*) filter (where status <> 'cancelled' and date >= p_a and date < p_b) c, count(*) filter (where status <> 'cancelled' and date >= p_pa and date < p_pb) cp,
           coalesce(sum(total) filter (where status <> 'cancelled' and date >= p_a and date < p_b), 0) v, coalesce(sum(total) filter (where status <> 'cancelled' and date >= p_pa and date < p_pb), 0) vp,
           count(*) filter (where status = 'open' and expected_date < t) l, max(t - expected_date) filter (where status = 'open' and expected_date < t) lo, count(*) filter (where status = 'open' and appr = 'pending') ap
      into x from public.purchase_orders where company_id = p_company and public.rb_ok(branch_id);
    select count(*) filter (where date >= p_a and date < p_b) c, count(*) filter (where date >= p_pa and date < p_pb) cp into y from public.goods_receipts where company_id = p_company and status = 'posted' and (whole or warehouse_id = any(whs));
    select count(*) filter (where status = 'open' and reply_by < t) l into z from public.rfqs where company_id = p_company and whole;
    select count(*) n, max(t - q.created_at::date) o into w from public.requests q join public.employees e on e.id = q.employee_id where q.company_id = p_company and q.kind = 'purchase' and q.status = 'pending' and public.rb_ok(e.branch_id);
    r := r || jsonb_build_object('purch', public.rpt_sec(array[
      public.rpt_k('قيمة أوامر الشراء', 'Purchase orders', '#/porders', x.v, x.vp, true, null), public.rpt_k('عدد أوامر الشراء', 'Number of orders', '#/porders', x.c, x.cp, false, null), public.rpt_k('استلام بضاعة', 'Goods receipts', '#/receipts', y.c, y.cp)], array[
      public.rpt_t(2, 'أوامر شراء تأخر وصولها', 'Purchase orders overdue', '#/porders', x.l, x.lo), public.rpt_t(1, 'أوامر شراء تنتظر الاعتماد', 'Purchase orders awaiting approval', '#/porders', x.ap),
      public.rpt_t(1, 'طلبات شراء داخلية معلقة', 'Internal purchase requests pending', '#/purchreq', w.n, w.o), public.rpt_t(1, 'طلبات عروض انتهت مهلة ردها', 'Requests for quotation past their reply date', '#/rfq', z.l)]));
  end if;
  if public.module_on(p_company, 'stock') then
    select coalesce(sum(value) filter (where date < p_b), 0) v, coalesce(sum(value) filter (where date < p_pb), 0) vp, coalesce(sum(value) filter (where date >= p_a and date < p_b and value > 0), 0) i, coalesce(sum(value) filter (where date >= p_pa and date < p_pb and value > 0), 0) ip
      into x from public.stock_moves where company_id = p_company and (whole or warehouse_id = any(whs));
    select count(*) filter (where coalesce(m.q, 0) <= 0) z, count(*) filter (where coalesce(m.q, 0) > 0) l into y from public.items i left join (select item_id, sum(qty) q from public.stock_moves where company_id = p_company and (whole or warehouse_id = any(whs)) group by 1) m on m.item_id = i.id
      where i.company_id = p_company and i.type = 'stock' and i.active and i.reorder_level > 0 and coalesce(m.q, 0) <= i.reorder_level;
    select (select count(*) from public.stock_counts where company_id = p_company and status in ('draft','counted') and (whole or warehouse_id = any(whs))) c,
           (select count(*) from public.stock_transfers where company_id = p_company and status = 'transit' and expected_on < t and whole) l into z;
    r := r || jsonb_build_object('stock', public.rpt_sec(array[
      public.rpt_k('قيمة المخزون', 'Stock value', '#/items', x.v, x.vp, true, null), public.rpt_k('وارد للمخزون', 'Stock received', '#/items', x.i, x.ip, true, null), public.rpt_k('أصناف عند حد الطلب', 'Items at reorder level', '#/reorder', y.z + y.l)], array[
      public.rpt_t(2, 'أصناف نفدت', 'Items out of stock', '#/reorder', y.z), public.rpt_t(1, 'أصناف وصلت حد إعادة الطلب', 'Items at their reorder level', '#/reorder', y.l),
      public.rpt_t(1, 'تحويلات تأخر وصولها', 'Transfers overdue', '#/transfers', z.l), public.rpt_t(1, 'جرد مفتوح لم يُرحّل', 'Counts not posted', '#/counts', z.c)]));
    select count(*) filter (where status in ('done','closed') and done_on >= p_a and done_on < p_b) d, count(*) filter (where status in ('done','closed') and done_on >= p_pa and done_on < p_pb) dp, count(*) filter (where live) o,
           count(*) filter (where live and coalesce(due_on, planned_date) < t) l, max(t - coalesce(due_on, planned_date)) filter (where live and coalesce(due_on, planned_date) < t) lo, count(*) n
      into x from (select *, status in ('planned','open','in_progress') live from public.production_orders where company_id = p_company and (whole or warehouse_id = any(whs))) s;
    select count(*) filter (where created_at >= a and created_at < b) q, count(*) filter (where created_at >= pa and created_at < pb) qp, count(*) filter (where status = 'fail' and created_at >= a and created_at < b) f, count(*) n into y from public.qc_inspections where company_id = p_company and whole;
    select (select count(*) from public.capa where company_id = p_company and status <> 'closed' and due < t and whole) c, (select count(*) from public.calib_devices where company_id = p_company and status = 'active' and next_due < t and whole) d,
           (select count(*) from public.subcon_orders where company_id = p_company and status in ('sent','partial') and due_on < t and public.rb_ok(branch_id)) s into z;
    if x.n + y.n + z.c + z.d + z.s > 0 then
      r := r || jsonb_build_object('mfg', public.rpt_sec(array[
        public.rpt_k('أوامر إنتاج اكتملت', 'Production orders completed', '#/mfg', x.d, x.dp), public.rpt_k('أوامر جارية', 'Orders in progress', '#/mfg', x.o), public.rpt_k('فحوص الجودة', 'Quality inspections', '#/quality', y.q, y.qp)], array[
        public.rpt_t(2, 'أوامر إنتاج متأخرة', 'Production orders late', '#/mfg', x.l, x.lo), public.rpt_t(2, 'فحوص جودة لم تنجح', 'Failed quality inspections', '#/quality', y.f), public.rpt_t(1, 'إجراءات تصحيحية متأخرة', 'Corrective actions overdue', '#/quality', z.c),
        public.rpt_t(1, 'أجهزة فات موعد معايرتها', 'Devices past calibration', '#/quality', z.d), public.rpt_t(1, 'تشغيل خارجي متأخر', 'Subcontracting overdue', '#/subcon', z.s)]));
    end if;
  end if;
  if public.module_on(p_company, 'proj') and whole then
    select count(*) filter (where status = 'active') c, count(*) filter (where status = 'active' and due_date < t) l, max(t - due_date) filter (where status = 'active' and due_date < t) lo into x from public.projects where company_id = p_company;
    select count(*) filter (where k.status <> 'done' and k.due_date < t) l, max(t - k.due_date) filter (where k.status <> 'done' and k.due_date < t) lo into y from public.project_tasks k join public.projects p on p.id = k.project_id where k.company_id = p_company and p.status = 'active';
    select coalesce(sum(hours) filter (where work_date >= p_a and work_date < p_b), 0) h, coalesce(sum(hours) filter (where work_date >= p_pa and work_date < p_pb), 0) hp, count(*) filter (where status = 'submitted') s into z from public.timesheets where company_id = p_company and status <> 'rejected';
    select count(*) filter (where m.gate_status = 'pending') g, count(*) filter (where m.end_date between t and t + 6 and coalesce(m.progress, 0) < 100) e into w from public.project_milestones m join public.projects p on p.id = m.project_id where m.company_id = p_company and p.status = 'active';
    r := r || jsonb_build_object('proj', public.rpt_sec(array[
      public.rpt_k('مشاريع نشطة', 'Active projects', '#/projects', x.c), public.rpt_k('ساعات العمل المسجلة', 'Hours logged', '#/projects', z.h, z.hp), public.rpt_k('مراحل تنتهي خلال 7 أيام', 'Milestones due within 7 days', '#/projects', w.e)], array[
      public.rpt_t(2, 'مشاريع تجاوزت موعدها', 'Projects past their due date', '#/projects', x.l, x.lo), public.rpt_t(1, 'مهام متأخرة', 'Tasks overdue', '#/projects', y.l, y.lo),
      public.rpt_t(1, 'مراحل تنتظر الاعتماد', 'Stage gates awaiting approval', '#/projects', w.g), public.rpt_t(1, 'ساعات عمل تنتظر الاعتماد', 'Timesheets awaiting approval', '#/projects', z.s)]));
  end if;
  if whole and public.tier_ok(p_company, 'numow') then
    select count(*) filter (where created_at >= a and created_at < b) c, count(*) filter (where created_at >= pa and created_at < pb) cp, count(*) filter (where resolved_at >= a and resolved_at < b) rs, count(*) filter (where resolved_at >= pa and resolved_at < pb) rp,
           count(*) filter (where status in ('open','in_progress','waiting')) o, count(*) filter (where status in ('open','in_progress') and paused_at is null and due_at < n_) l, count(*) filter (where status = 'pending_approval') pa_, count(*) n
      into x from public.it_tickets where company_id = p_company;
    select (select count(*) from public.it_majors where company_id = p_company and status in ('investigating','identified','monitoring')) m,
           (select count(*) from public.it_sec_incidents where company_id = p_company and status not in ('closed','false_positive','recovered')) s,
           (select count(*) from public.it_certs where company_id = p_company and active and expires_on <= t + 30) c, (select count(*) from public.it_software where company_id = p_company and active and renews_on between t and t + 30) l,
           (select count(*) from public.it_vulns where company_id = p_company and status in ('open','in_progress') and due_on < t) v into y;
    if x.n + y.m + y.s + y.c + y.l + y.v > 0 then
      r := r || jsonb_build_object('it', public.rpt_sec(array[
        public.rpt_k('طلبات دعم جديدة', 'New support requests', '#/it', x.c, x.cp, false, false), public.rpt_k('طلبات حُلّت', 'Requests resolved', '#/it', x.rs, x.rp), public.rpt_k('طلبات دعم مفتوحة', 'Open support requests', '#/it', x.o)], array[
        public.rpt_t(2, 'أعطال كبرى مفتوحة', 'Major incidents open', '#/it', y.m), public.rpt_t(2, 'حوادث أمنية مفتوحة', 'Security incidents open', '#/it', y.s), public.rpt_t(2, 'طلبات دعم تجاوزت مهلتها', 'Support requests past their time', '#/it', x.l),
        public.rpt_t(1, 'طلبات تقنية تنتظر الاعتماد', 'IT requests awaiting approval', '#/it', x.pa_), public.rpt_t(1, 'ثغرات تجاوزت مهلة المعالجة', 'Vulnerabilities past their fix date', '#/it', y.v),
        public.rpt_t(1, 'شهادات رقمية تنتهي خلال 30 يوما', 'Digital certificates expiring within 30 days', '#/it', y.c), public.rpt_t(1, 'برامج تتجدد خلال 30 يوما', 'Software renewing within 30 days', '#/it', y.l)]));
    end if;
  end if;
  if whole and public.tier_ok(p_company, 'riyada') then
    -- a confidential case is left out: even its existence is for those who may open it
    select count(*) filter (where status not in ('settled','closed')) o, coalesce(sum(claim_amount) filter (where status not in ('settled','closed') and our_role = 'defendant'), 0) c, count(*) n into x from public.legal_cases where company_id = p_company and not coalesce(confidential, false);
    select (select count(*) from public.legal_hearings h join public.legal_cases c on c.id = h.case_id where h.company_id = p_company and not coalesce(c.confidential, false) and h.at >= n_ and h.at < n_ + interval '7 days') h,
           (select count(*) from public.legal_notices where company_id = p_company and status = 'open' and response_due <= t + 3) nt, (select count(*) from public.legal_requests where company_id = p_company and status in ('open','in_progress') and needed_by < t) rq,
           (select count(*) from public.legal_requests where company_id = p_company and status in ('open','in_progress')) ro,
           (select count(*) from public.legal_poas where company_id = p_company and status = 'active' and expires_on <= t + 30) p, (select count(*) from public.legal_obligations where company_id = p_company and status = 'open' and due_on < t) ob,
           (select count(*) from public.agreements where company_id = p_company and status = 'active' and end_date between t and t + 30) ag, (select count(*) from public.agreements where company_id = p_company and status = 'active') aa into y;
    if x.n + y.h + y.nt + y.ro + y.p + y.ob + y.aa > 0 then
      r := r || jsonb_build_object('legal', public.rpt_sec(array[
        public.rpt_k('قضايا مفتوحة', 'Open cases', '#/legal', x.o), public.rpt_k('مطالبات ضد المنشأة', 'Claims against the company', '#/legal', x.c, null, true), public.rpt_k('عقود سارية', 'Active agreements', '#/agreements', y.aa)], array[
        public.rpt_t(2, 'جلسات خلال 7 أيام', 'Hearings within 7 days', '#/legal', y.h), public.rpt_t(2, 'إنذارات يحين موعد الرد عليها', 'Legal notices due for a reply', '#/legal', y.nt), public.rpt_t(1, 'طلبات قانونية متأخرة', 'Legal requests overdue', '#/legal', y.rq),
        public.rpt_t(1, 'التزامات تعاقدية متأخرة', 'Contract obligations overdue', '#/legal', y.ob), public.rpt_t(1, 'وكالات تنتهي خلال 30 يوما', 'Powers of attorney expiring within 30 days', '#/legal', y.p), public.rpt_t(1, 'عقود تنتهي خلال 30 يوما', 'Agreements ending within 30 days', '#/agreements', y.ag)]));
    end if;
    select (select count(*) from public.risks where company_id = p_company and status = 'open') rk, (select count(*) from public.grc_kris where company_id = p_company and active and last_level = 'breach') k,
           (select count(*) from public.audit_findings where company_id = p_company and status <> 'closed') f, (select count(*) from public.audit_findings where company_id = p_company and status <> 'closed' and due < t) fl,
           (select max(t - due) from public.audit_findings where company_id = p_company and status <> 'closed' and due < t) flo,
           (select count(*) from public.grc_obligations where company_id = p_company and active and next_due <= t + 14) o, (select count(*) from public.grc_obligations where company_id = p_company and active) oa,
           (select count(*) from public.pdpl_requests where company_id = p_company and status in ('open','in_progress','extended') and due_on < t) d, (select count(*) from public.pdpl_breaches where company_id = p_company and authority_notified_at is null and status <> 'closed' and notify_by < n_) b_,
           (select count(*) from public.gov_resolutions where company_id = p_company and status in ('open','in_progress') and due < t) g, (select count(*) from public.policies where company_id = p_company and active and review_due < t) po into x;
    if x.rk + x.f + x.oa + x.d + x.b_ + x.g + x.po + x.k > 0 then
      r := r || jsonb_build_object('grc', public.rpt_sec(array[
        public.rpt_k('مخاطر مفتوحة', 'Open risks', '#/grc', x.rk), public.rpt_k('ملاحظات تدقيق مفتوحة', 'Open audit findings', '#/audit', x.f), public.rpt_k('التزامات نظامية متابَعة', 'Obligations tracked', '#/compliance', x.oa)], array[
        public.rpt_t(2, 'تسرب بيانات تجاوز مهلة الإشعار', 'Data breaches past the notification time', '#/privacy', x.b_), public.rpt_t(2, 'مؤشرات خطر تجاوزت الحد', 'Risk indicators over their limit', '#/grc', x.k), public.rpt_t(2, 'ملاحظات تدقيق متأخرة', 'Audit findings overdue', '#/audit', x.fl, x.flo),
        public.rpt_t(2, 'طلبات خصوصية متأخرة', 'Privacy requests overdue', '#/privacy', x.d), public.rpt_t(1, 'التزامات نظامية تستحق خلال 14 يوما', 'Obligations due within 14 days', '#/compliance', x.o),
        public.rpt_t(1, 'قرارات مجلس متأخرة التنفيذ', 'Board resolutions overdue', '#/gov', x.g), public.rpt_t(1, 'سياسات فات موعد مراجعتها', 'Policies past their review', '#/grc', x.po)]));
    end if;
  end if;
  select (select count(*) from public.corr_items where company_id = p_company and direction = 'in' and status <> 'void' and date >= p_a and date < p_b and public.rb_ok(branch_id)) c, (select count(*) from public.corr_items where company_id = p_company and direction = 'in' and status <> 'void' and date >= p_pa and date < p_pb and public.rb_ok(branch_id)) cp,
         (select count(*) from public.corr_items where company_id = p_company and direction = 'in' and status = 'open' and reply_due < t and public.rb_ok(branch_id)) l, (select max(t - reply_due) from public.corr_items where company_id = p_company and direction = 'in' and status = 'open' and reply_due < t and public.rb_ok(branch_id)) lo,
         (select count(*) from public.visitors where company_id = p_company and checked_in_at >= a and checked_in_at < b and public.rb_ok(branch_id)) v, (select count(*) from public.visitors where company_id = p_company and checked_in_at >= pa and checked_in_at < pb and public.rb_ok(branch_id)) vp,
         (select count(*) from public.maint_orders where company_id = p_company and status in ('open','progress') and public.rb_ok(branch_id)) m, (select max(t - reported_at::date) from public.maint_orders where company_id = p_company and status in ('open','progress') and public.rb_ok(branch_id)) mo,
         (select count(*) from public.company_documents where company_id = p_company and expiry_date < t and (whole or public.rb_ok(branch_id))) dx, (select count(*) from public.company_documents where company_id = p_company and expiry_date between t and t + 30 and (whole or public.rb_ok(branch_id))) d3,
         (select count(*) from public.vehicles where company_id = p_company and active and least(istimara_expiry, insurance_expiry, inspection_expiry) <= t + 30 and whole) vh, (select count(*) from public.fleet_trips where company_id = p_company and status = 'requested' and public.rb_ok(branch_id)) tr into x;
  if x.c + x.cp + x.v + x.vp + x.l + x.m + x.dx + x.d3 + x.vh + x.tr > 0 then
    r := r || jsonb_build_object('adm', public.rpt_sec(array[
      public.rpt_k('معاملات واردة', 'Incoming correspondence', '#/corr', x.c, x.cp, false, null), public.rpt_k('زوار', 'Visitors', '#/visitors', x.v, x.vp, false, null), public.rpt_k('أوامر صيانة مفتوحة', 'Open maintenance orders', '#/maintenance', x.m)], array[
      public.rpt_t(2, 'مستندات المنشأة منتهية', 'Company documents expired', '#/companydocs', x.dx), public.rpt_t(2, 'معاملات تأخر الرد عليها', 'Correspondence overdue for a reply', '#/corr', x.l, x.lo), public.rpt_t(1, 'مستندات المنشأة تنتهي خلال 30 يوما', 'Company documents expiring within 30 days', '#/companydocs', x.d3),
      public.rpt_t(1, 'مركبات تنتهي استمارتها أو تأمينها أو فحصها', 'Vehicles with a registration, insurance or inspection ending', '#/vehicles', x.vh), public.rpt_t(1, 'طلبات نقل تنتظر الاعتماد', 'Trip requests awaiting approval', '#/fleet', x.tr), public.rpt_t(1, 'أوامر صيانة لم تُغلق', 'Maintenance orders not closed', '#/maintenance', x.m, x.mo)]));
  end if;
  return r;
end $$;
revoke all on function public.dept_figs(uuid, date, date, date, date) from public, anon, authenticated;

-- the last 14 days of each department, for the charts of the daily report's file: {days: [...], section: [{ar, en, m, v: [14 values]}]}
create or replace function public.rpt_s(p_ar text, p_en text, p_m boolean, p_v jsonb) returns jsonb
language sql immutable set search_path = public as $$ select jsonb_build_object('ar', p_ar, 'en', p_en, 'm', p_m, 'v', p_v) $$;
create or replace function public.rpt_fill(p_from date, p_rows jsonb) returns jsonb
language sql immutable set search_path = public as $$ select jsonb_agg(coalesce((p_rows->>((p_from + g)::text))::numeric, 0) order by g) from generate_series(0, 13) g $$;
revoke all on function public.rpt_s(text, text, boolean, jsonb), public.rpt_fill(date, jsonb) from public, anon, authenticated;
create or replace function public.day_trend(p_company uuid, p_day date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare f date := p_day - 13; r jsonb; a jsonb; b jsonb; whs uuid[]; whole boolean := coalesce(nullif(current_setting('waad.rb', true), ''), '') = '';
  ta timestamptz := (p_day - 13)::timestamp at time zone 'Asia/Riyadh'; tb timestamptz := (p_day + 1)::timestamp at time zone 'Asia/Riyadh';
begin
  r := jsonb_build_object('days', (select jsonb_agg(f + g order by g) from generate_series(0, 13) g));
  whs := array(select id from public.warehouses where company_id = p_company and public.rb_ok(branch_id));
  if public.module_on(p_company, 'sales') then
    select jsonb_object_agg(d, v) into a from (select date d, sum(total) v from public.sales_invoices where company_id = p_company and public.rb_ok(branch_id) and status = 'posted' and not is_opening and date between f and p_day group by 1) x;
    r := r || jsonb_build_object('sales', jsonb_build_array(public.rpt_s('المبيعات', 'Sales', true, public.rpt_fill(f, a))));
    select jsonb_object_agg(d, v) into a from (select (created_at at time zone 'Asia/Riyadh')::date d, count(*) v from public.service_tickets where company_id = p_company and merged_into is null and (whole or public.rb_ok(branch_id)) and created_at >= ta and created_at < tb group by 1) x;
    select jsonb_object_agg(d, v) into b from (select (resolved_at at time zone 'Asia/Riyadh')::date d, count(*) v from public.service_tickets where company_id = p_company and merged_into is null and (whole or public.rb_ok(branch_id)) and resolved_at >= ta and resolved_at < tb group by 1) x;
    r := r || jsonb_build_object('cs', jsonb_build_array(public.rpt_s('تذاكر جديدة', 'New tickets', false, public.rpt_fill(f, a)), public.rpt_s('تذاكر حُلّت', 'Tickets resolved', false, public.rpt_fill(f, b))));
  end if;
  select jsonb_object_agg(d, v) into a from (select date d, sum(amount) v from public.payments where company_id = p_company and public.rb_ok(branch_id) and direction = 'in' and date between f and p_day group by 1) x;
  select jsonb_object_agg(d, v) into b from (select date d, sum(amount) v from public.payments where company_id = p_company and public.rb_ok(branch_id) and direction = 'out' and date between f and p_day group by 1) x;
  r := r || jsonb_build_object('fin', jsonb_build_array(public.rpt_s('المحصّل', 'Collected', true, public.rpt_fill(f, a)), public.rpt_s('المدفوع', 'Paid out', true, public.rpt_fill(f, b))));
  if public.module_on(p_company, 'hr') then
    select jsonb_object_agg(d, v), jsonb_object_agg(d, l) into a, b from (select t.day d, count(*) v, count(*) filter (where t.late_min > 0) l from public.attendance t join public.employees e on e.id = t.employee_id where t.company_id = p_company and t.day between f and p_day and public.rb_ok(e.branch_id) and public.rd_ok(e.id) group by 1) x;
    r := r || jsonb_build_object('hr', jsonb_build_array(public.rpt_s('الحاضرون', 'Present', false, public.rpt_fill(f, a)), public.rpt_s('المتأخرون', 'Late', false, public.rpt_fill(f, b))));
  end if;
  if public.module_on(p_company, 'purch') then
    select jsonb_object_agg(d, v) into a from (select date d, sum(total) v from public.purchase_orders where company_id = p_company and public.rb_ok(branch_id) and status <> 'cancelled' and date between f and p_day group by 1) x;
    r := r || jsonb_build_object('purch', jsonb_build_array(public.rpt_s('أوامر الشراء', 'Purchase orders', true, public.rpt_fill(f, a))));
  end if;
  if public.module_on(p_company, 'stock') then
    select jsonb_object_agg(d, i), jsonb_object_agg(d, o) into a, b from (select date d, coalesce(sum(value) filter (where value > 0), 0) i, coalesce(-sum(value) filter (where value < 0), 0) o from public.stock_moves where company_id = p_company and (whole or warehouse_id = any(whs)) and date between f and p_day group by 1) x;
    r := r || jsonb_build_object('stock', jsonb_build_array(public.rpt_s('وارد', 'In', true, public.rpt_fill(f, a)), public.rpt_s('منصرف', 'Out', true, public.rpt_fill(f, b))));
    select jsonb_object_agg(d, v) into a from (select done_on d, count(*) v from public.production_orders where company_id = p_company and (whole or warehouse_id = any(whs)) and status in ('done','closed') and done_on between f and p_day group by 1) x;
    r := r || jsonb_build_object('mfg', jsonb_build_array(public.rpt_s('أوامر إنتاج اكتملت', 'Production orders completed', false, public.rpt_fill(f, a))));
  end if;
  if public.module_on(p_company, 'proj') and whole then
    select jsonb_object_agg(d, v) into a from (select work_date d, sum(hours) v from public.timesheets where company_id = p_company and status <> 'rejected' and work_date between f and p_day group by 1) x;
    r := r || jsonb_build_object('proj', jsonb_build_array(public.rpt_s('ساعات العمل', 'Hours logged', false, public.rpt_fill(f, a))));
  end if;
  if whole and public.tier_ok(p_company, 'numow') then
    select jsonb_object_agg(d, v) into a from (select (created_at at time zone 'Asia/Riyadh')::date d, count(*) v from public.it_tickets where company_id = p_company and created_at >= ta and created_at < tb group by 1) x;
    select jsonb_object_agg(d, v) into b from (select (resolved_at at time zone 'Asia/Riyadh')::date d, count(*) v from public.it_tickets where company_id = p_company and resolved_at >= ta and resolved_at < tb group by 1) x;
    r := r || jsonb_build_object('it', jsonb_build_array(public.rpt_s('طلبات دعم جديدة', 'New support requests', false, public.rpt_fill(f, a)), public.rpt_s('طلبات حُلّت', 'Requests resolved', false, public.rpt_fill(f, b))));
  end if;
  select jsonb_object_agg(d, v) into a from (select date d, count(*) v from public.corr_items where company_id = p_company and direction = 'in' and status <> 'void' and public.rb_ok(branch_id) and date between f and p_day group by 1) x;
  select jsonb_object_agg(d, v) into b from (select (checked_in_at at time zone 'Asia/Riyadh')::date d, count(*) v from public.visitors where company_id = p_company and public.rb_ok(branch_id) and checked_in_at >= ta and checked_in_at < tb group by 1) x;
  return r || jsonb_build_object('adm', jsonb_build_array(public.rpt_s('معاملات واردة', 'Incoming correspondence', false, public.rpt_fill(f, a)), public.rpt_s('زوار', 'Visitors', false, public.rpt_fill(f, b))));
end $$;
revoke all on function public.day_trend(uuid, date) from public, anon, authenticated;

-- ================= the sections and where they are checked =================
create or replace function public.report_section_keys() returns text[] language sql immutable set search_path = public as
$$ select array['exec','hr','fin','sales','cs','purch','stock','mfg','proj','it','legal','grc','adm','forecast'] $$;
revoke all on function public.report_section_keys() from public, anon; grant execute on function public.report_section_keys() to authenticated;
do $p$
declare s text; k text; old_ text := 'array[''exec'',''hr'',''fin'',''sales'',''purch'',''stock'',''proj'',''forecast'']'; c record;
begin
  for c in select conname from pg_constraint where conrelid = 'public.report_recipients'::regclass and contype = 'c' and pg_get_constraintdef(oid) ~ 'sections' loop
    execute format('alter table public.report_recipients drop constraint %I', c.conname); end loop;
  alter table public.report_recipients add constraint report_recipients_sections_check check (sections <@ array['exec','hr','fin','sales','cs','purch','stock','mfg','proj','it','legal','grc','adm','forecast']);
  s := pg_get_functiondef('public.report_recipient_save(uuid, uuid, text[], text[], boolean, uuid, uuid)'::regprocedure);
  if position(old_ in s) = 0 then raise exception '0345: sections not found in report_recipient_save'; end if;
  execute replace(s, old_, 'public.report_section_keys()');
  -- who opens which section of the interactive report: the teams of the new departments beside the owner's choice
  s := pg_get_functiondef('public.report_sections(uuid)'::regprocedure);
  k := '  select r.sections into extra from public.report_recipients r';
  if position(old_ in s) = 0 or position(k in s) = 0 then raise exception '0345: report_sections changed'; end if;
  s := replace(s, old_, 'public.report_section_keys()');
  execute replace(s, k, '  if ''sales'' = any(s) then s := s || array[''cs'']; end if;' || chr(10) || '  if ''stock'' = any(s) then s := s || array[''mfg'']; end if;' || chr(10)
    || '  if coalesce(public.has_role(p_company, array[''itadmin'']), false) or exists(select 1 from public.it_team where company_id = p_company and user_id = (select auth.uid())) then s := s || array[''it'']; end if;' || chr(10)
    || '  if exists(select 1 from public.legal_team where company_id = p_company and user_id = (select auth.uid())) then s := s || array[''legal'']; end if;' || chr(10)
    || '  if exists(select 1 from public.adm_team where company_id = p_company and user_id = (select auth.uid()) and active and ended_at is null) then s := s || array[''adm'']; end if;' || chr(10) || k);
  s := pg_get_functiondef('public.report_pick(jsonb, text[])'::regprocedure); k := '  return o || jsonb_build_object(''sections'', to_jsonb(secs));';
  if position(k in s) = 0 then raise exception '0345: report_pick changed'; end if;
  execute replace(s, k, '  if r ? ''df'' then o := o || jsonb_build_object(''df'', (select coalesce(jsonb_object_agg(key, value), ''{}'') from jsonb_each(r->''df'') where key = any(secs))); end if;' || chr(10) || k);
  s := pg_get_functiondef('public.day_report(uuid, date)'::regprocedure); k := '  r := r || public.day_brief(p_company, p_day);';
  if position(k in s) = 0 then raise exception '0345: day_report changed'; end if;
  execute replace(s, k, k || chr(10) || '  r := r || jsonb_build_object(''df'', public.dept_figs(p_company, p_day, p_day + 1, p_day - 7, p_day - 6), ''trend'', public.day_trend(p_company, p_day));');
  s := pg_get_functiondef('public.owner_report(uuid, text, date, date)'::regprocedure); k := '  r := r || jsonb_build_object(''x'', public.owner_report_x(p_company, a, b)';
  if position(k in s) = 0 then raise exception '0345: owner_report changed'; end if;
  -- one day opened in the interactive report shows the fourteen days up to it, day by day
  if position('when b - a > 62 then ''month'' else ''week'' end;' in s) = 0 or position('nn := case sk when ''week'' then 8' in s) = 0 or position('st := case sk when ''week'' then' in s) = 0 or position('s0 := case when p_kind = ''custom'' then' in s) = 0 then raise exception '0345: the trend of owner_report changed'; end if;
  s := replace(s, 'when b - a > 62 then ''month'' else ''week'' end;', 'when b - a > 62 then ''month'' when b - a = 1 then ''day'' else ''week'' end;');
  s := replace(s, 'nn := case sk when ''week'' then 8', 'nn := case sk when ''day'' then 14 when ''week'' then 8'); s := replace(s, 'st := case sk when ''week'' then', 'st := case sk when ''day'' then interval ''1 day'' when ''week'' then');
  s := replace(s, 's0 := case when p_kind = ''custom'' then', 's0 := case when sk = ''day'' then p_to - 13 when p_kind = ''custom'' then');
  execute replace(s, k, '  r := r || jsonb_build_object(''df'', public.dept_figs(p_company, a, b, pa, a));' || chr(10) || k);
  -- someone outside the company never gets the internal departments (IT, legal, governance …), whatever his sections
  select pg_get_functiondef(oid) into s from pg_proc where proname = 'report_copy_make' and pronamespace = 'public'::regnamespace; k := '  d := public.report_for(p_company, p_kind, p_from, p_to, p_sections, p_branch, p_dept);';
  if position(k in s) = 0 then raise exception '0345: report_copy_make changed'; end if;
  execute replace(s, k, k || chr(10) || '  if p_to_kind = ''outsider'' then d := d - ''df''; end if;');
end $p$;

-- ================= each department's report to its manager =================
-- the people of one department's report in one step: those named get it (beside what they already get), the others lose this section only
create or replace function public.report_section_assign(p_company uuid, p_section text, p_users uuid[], p_kinds text[]) returns void
language plpgsql security definer set search_path = public as $$
declare u uuid; us uuid[] := coalesce(p_users, '{}');
begin
  perform public.require_role(p_company, array['owner','admin']);
  if p_section is null or not p_section = any(public.report_section_keys()) then raise exception 'اختيار غير صحيح' using errcode = '22023'; end if;
  if cardinality(us) > 30 then raise exception 'حتى 30 مستلما للقسم' using errcode = '22023'; end if;
  if cardinality(us) > 0 and (cardinality(coalesce(p_kinds, '{}')) = 0 or not p_kinds <@ array['day','week','month','quarter','half','year']) then raise exception 'اختر تقريرا واحدا على الأقل' using errcode = '22023'; end if;
  foreach u in array us loop
    if not exists(select 1 from public.members m where m.company_id = p_company and m.user_id = u and m.role <> 'owner' and public.member_live(m.employee_id, m.role)) then raise exception 'المستخدم ليس من المنشأة' using errcode = '22023'; end if;
  end loop;
  update public.report_recipients r set sections = array_remove(r.sections, p_section), active = r.active and cardinality(array_remove(r.sections, p_section)) > 0
   where r.company_id = p_company and p_section = any(r.sections) and not r.user_id = any(us);
  insert into public.report_recipients(company_id, user_id, sections, kinds, active) select p_company, x, array[p_section], p_kinds, true from (select distinct unnest(us) x) z
  on conflict (company_id, user_id) do update set
    sections = case when report_recipients.active then (select array_agg(distinct v) from unnest(report_recipients.sections || p_section) v) else array[p_section] end,
    kinds = case when report_recipients.active and cardinality(report_recipients.kinds) > 0 then report_recipients.kinds else excluded.kinds end, active = true;
end $$;
revoke all on function public.report_section_assign(uuid, text, uuid[], text[]) from public, anon;
grant execute on function public.report_section_assign(uuid, text, uuid[], text[]) to authenticated;

-- a suggestion for each department: the head of the department with that name, else whoever holds its role or leads its team
create or replace function public.report_managers_suggest(p_company uuid) returns table(section text, user_id uuid, how text)
language sql stable security definer set search_path = public as $$
  with ok as (select 1 where coalesce(public.has_role(p_company, array['owner','admin']), false)),
  m as (select mm.user_id, mm.employee_id, mm.role, coalesce(mm.extra_roles, '{}') xr, mm.created_at from public.members mm, ok where mm.company_id = p_company and mm.role <> 'owner' and public.member_live(mm.employee_id, mm.role)),
  pt(section, re, i) as (values ('hr', '(موارد بشرية|الموارد|شؤون الموظفين|human|^hr$)', 1), ('fin', '(مالي|محاسب|financ|account)', 2), ('sales', '(مبيعات|sales)', 3), ('cs', '(خدمة العملاء|العناية بالعملاء|customer|support)', 4),
    ('purch', '(مشتريات|purchas|procure)', 5), ('stock', '(مخزون|مستودع|مخازن|stock|inventor|warehouse)', 6), ('mfg', '(إنتاج|انتاج|تصنيع|جودة|production|manufact|quality)', 7), ('proj', '(مشاريع|مشروعات|project)', 8),
    ('it', '(تقنية|نظم المعلومات|information tech|^it$)', 9), ('legal', '(قانون|legal)', 10), ('grc', '(حوكمة|مخاطر|التزام|مراجعة داخلية|تدقيق|governance|risk|compliance|audit)', 11), ('adm', '(إداري|اداري|خدمات مساندة|admin)', 12)),
  c as (
    select pt.section, m.user_id, 'head' how, 1 pr, m.created_at from pt join public.departments d on d.company_id = p_company and (d.name ~* pt.re or coalesce(d.name_en, '') ~* pt.re) join m on m.employee_id = d.head_id
    union all select v.s, m.user_id, 'role', 2, m.created_at from m join (values ('hr','hr'),('fin','finance'),('it','itadmin'),('stock','storekeeper')) v(s, r) on m.role = v.r or v.r = any(m.xr)
    union all select 'it', m.user_id, 'team', 3, m.created_at from m join public.it_team x on x.company_id = p_company and x.user_id = m.user_id
    union all select 'legal', m.user_id, 'team', 3, m.created_at from m join public.legal_team x on x.company_id = p_company and x.user_id = m.user_id
    union all select 'grc', m.user_id, 'team', 3, m.created_at from m join public.grc_team x on x.company_id = p_company and x.user_id = m.user_id
    union all select 'adm', m.user_id, 'team', 3, m.created_at from m join public.adm_team x on x.company_id = p_company and x.user_id = m.user_id and x.active and x.ended_at is null)
  select distinct on (c.section) c.section, c.user_id, c.how from c order by c.section, c.pr, c.created_at, c.user_id $$;
revoke all on function public.report_managers_suggest(uuid) from public, anon;
grant execute on function public.report_managers_suggest(uuid) to authenticated;

notify pgrst, 'reload schema';
