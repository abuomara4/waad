-- 0371 — what the trial company of 500 people found in marketing, service, IT, legal, projects and the public pages (findings C)
--   names only: IT, legal, the board, risk, projects, sales and service choose a colleague by name without reading his file (staff_names, cs_pick)
--   marketing reads its own summaries; a campaign shows what was really invoiced and collected beside what was expected
--   a repair is never billed above the estimate the customer approved, whoever he is; an IT ticket wakes when its requester answers
--   the public shop, forms and booking take Arabic digits and answer in words; the training copy takes a flexible shift as it is

create or replace function public.c71_patch(p_fn text, p_from text, p_to text, p_n int default 1) returns void language plpgsql set search_path = public as $$
declare d text; o oid; n int;
begin
  select p.oid into strict o from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = p_fn;
  d := pg_get_functiondef(o);
  if position(p_to in d) > 0 then return; end if;   -- already patched
  n := (length(d) - length(replace(d, p_from, ''))) / length(p_from);
  if n <> p_n then raise exception 'c71_patch: % has the text % times (expected %)', p_fn, n, p_n; end if;
  execute replace(d, p_from, p_to);
end $$;
revoke all on function public.c71_patch(text, text, text, int) from public, anon, authenticated;

-- ---------- C1: marketing reads the summaries of its own screens (they asked for «sales» only) ----------
create or replace function public.require_fin_any(p_company uuid, p_perms text[]) returns void
language plpgsql stable security definer set search_path = public as $$
declare p text;
begin
  if not coalesce(public.module_on(p_company, public.perm_module(p_perms[1])), false) then raise exception 'هذا القسم غير مشمول في باقة منشأتك' using errcode = '42501'; end if;
  foreach p in array p_perms loop if coalesce(public.fin_can(p_company, p), false) then return; end if; end loop;
  raise exception 'غير مصرح: تحتاج صلاحية «%» في المالية', p_perms[1] using errcode = '42501';
end $$;
revoke all on function public.require_fin_any(uuid, text[]) from public, anon, authenticated;
select public.c71_patch('crm_summary', 'perform public.require_fin(p_company, ''sales'');', 'perform public.require_fin_any(p_company, array[''sales'',''mkt'']);');

-- C9: the value written on a lead is a guess. Beside it: what was really invoiced and collected. A customer counts for ONE campaign, the one of his
-- first lead, so the rows add up to the total. Only sales invoices made after that lead count (without VAT); a return is taken off, and a receipt
-- counted, only when it belongs to one of them.
drop function if exists public.marketing_summary(uuid);
create function public.marketing_summary(p_company uuid)
returns table(campaign_id uuid, no text, name text, channel text, status text, budget numeric, spent numeric, leads int, won int, revenue numeric, cost_per_lead numeric, roi numeric,
              invoiced numeric, collected numeric, roi_real numeric)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_fin_any(p_company, array['sales','mkt']);
  return query
  with cu as (select distinct on (l.party_id) l.party_id p, l.campaign_id c, l.created_at ts, (l.created_at at time zone 'Asia/Riyadh')::date d from public.crm_leads l
               where l.company_id = p_company and l.campaign_id is not null and l.party_id is not null order by l.party_id, l.created_at, l.id),
  iv as (select cu.c, i.id, i.subtotal from cu join public.sales_invoices i on i.company_id = p_company and i.party_id = cu.p and i.status = 'posted' and not i.is_opening and i.date >= cu.d and i.created_at >= cu.ts),
  inv as (select x.c, sum(x.a) s from (select iv.c, iv.subtotal a from iv
            union all select iv.c, -n.subtotal from iv join public.credit_notes n on n.company_id = p_company and n.kind = 'sales' and n.doc_id = iv.id) x group by x.c),
  pay as (select iv.c, sum(case when y.direction = 'in' then y.amount else -y.amount end) s from iv join public.payments y on y.company_id = p_company and y.invoice_id = iv.id group by iv.c)
  select c.id, c.no, c.name, c.channel, c.status, c.budget, c.spent,
         count(l.id)::int, count(l.id) filter (where l.stage = 'won')::int, coalesce(sum(l.value) filter (where l.stage = 'won'), 0),
         case when count(l.id) > 0 and c.spent > 0 then round(c.spent / count(l.id), 2) end,
         case when c.spent > 0 then round((coalesce(sum(l.value) filter (where l.stage = 'won'), 0) - c.spent) / c.spent * 100, 1) end,
         round(coalesce(max(inv.s), 0), 2), round(coalesce(max(pay.s), 0), 2),
         case when c.spent > 0 then round((coalesce(max(inv.s), 0) - c.spent) / c.spent * 100, 1) end
    from public.marketing_campaigns c
    left join public.crm_leads l on l.campaign_id = c.id and l.company_id = c.company_id
    left join inv on inv.c = c.id left join pay on pay.c = c.id
   where c.company_id = p_company group by c.id order by c.created_at desc;
end $$;
revoke all on function public.marketing_summary(uuid) from public, anon;
grant execute on function public.marketing_summary(uuid) to authenticated;

-- ---------- C5, C7, C12, C22: names only ----------
-- Who is who, for a team that works with every colleague without reading his file: number, name, whether he works now, and the user behind him.
-- No last day (a departure to come is not announced here), no pay, no identity, no phone. Without p_ids: who works now, as in the staff directory;
-- a person limited to branches sees his branches. With p_ids (employees or users written on a saved record): those only, also who has left.
create or replace function public.names_ok(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.is_member(p_company) and public.aal_ok_in(p_company) and (
       public.has_role(p_company, array['owner','admin','hr','finance','itadmin'])
    or p_company in (select public.it_cos()) or p_company in (select public.legal_cos()) or p_company in (select public.gov_cos())
    or exists(select 1 from public.grc_team g where g.company_id = p_company and g.user_id = (select auth.uid()))
    or public.fin_can(p_company, 'sales') or public.fin_can(p_company, 'mkt') or public.fin_can(p_company, 'purch') or public.fin_can(p_company, 'stock')
    or public.cs_agent(p_company) or public.proj_can(p_company) or exists(select 1 from public.projects p where p.company_id = p_company and p.manager_id = public.my_employee(p_company))), false)
$$;
revoke all on function public.names_ok(uuid) from public, anon, authenticated;
drop function if exists public.staff_names(uuid);
drop function if exists public.staff_names(uuid, uuid[]);
create function public.staff_names(p_company uuid, p_ids uuid[] default null) returns table(id uuid, emp_no text, full_name text, full_name_en text, working boolean, user_id uuid, it boolean)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare td date := public.riyadh_today(); ids uuid[] := p_ids[1:500];
begin
  if not public.names_ok(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query
  select e.id, e.emp_no::text, e.full_name, e.full_name_en, e.end_date is null or e.end_date >= td, m.user_id, coalesce(t.user_id is not null or m.role in ('owner','admin','itadmin') or coalesce(m.extra_roles, '{}') && array['owner','admin','itadmin'], false)
    from public.employees e left join public.members m on m.company_id = e.company_id and m.employee_id = e.id left join public.it_team t on t.company_id = m.company_id and t.user_id = m.user_id
   where e.company_id = p_company and case when p_ids is null then e.end_date is null or e.end_date >= td else e.id = any(ids) or m.user_id = any(ids) end
     and (p_company in (select public.unscoped_cos()) or (p_company, e.id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_))
  union all   -- a user with no employee file: an outside board member by his name there, anybody else by his job, never by his e-mail
  select null::uuid, null::text, coalesce((select g.name from public.gov_members g where g.company_id = p_company and g.user_id = m.user_id order by g.until nulls first limit 1),
           case m.role when 'owner' then 'المالك' when 'admin' then 'مدير النظام' when 'hr' then 'الموارد البشرية' when 'finance' then 'المدير المالي' when 'accountant' then 'محاسب' when 'storekeeper' then 'أمين مستودع'
             when 'manager' then 'مدير قسم' when 'itadmin' then 'مدير التقنية' else 'مستخدم' end), null::text, true, m.user_id,
         coalesce(t.user_id is not null or m.role in ('owner','admin','itadmin') or coalesce(m.extra_roles, '{}') && array['owner','admin','itadmin'], false)
    from public.members m left join public.it_team t on t.company_id = m.company_id and t.user_id = m.user_id
   where m.company_id = p_company and m.employee_id is null and (p_ids is null or m.user_id = any(ids));
end $$;
revoke all on function public.staff_names(uuid, uuid[]) from public, anon;
grant execute on function public.staff_names(uuid, uuid[]) to authenticated;
-- the same for the older list of the projects (0125): a departure still to come is not told
select public.c71_patch('project_people', 'e.full_name_en, e.end_date from', 'e.full_name_en, case when e.end_date < public.riyadh_today() then e.end_date end from');

-- a customer service agent picks the caller, the item and the supplier by name; the last four digits of the phone tell two of one name apart.
-- A sales representative who sees his own customers only (sales settings) finds those only; the setting says nothing of a service agent.
create or replace function public.cs_pick(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.cs_agent(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object(
    'customers', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'tail', right(regexp_replace(coalesce(p.phone, ''), '\D', '', 'g'), 4)) order by p.name) from public.parties p
       where p.company_id = p_company and p.kind = 'customer' and p.active is not false
         and (not coalesce(public.fin_can(p_company, 'sales'), false) or p_company not in (select public.rep_own_cos()) or p.sales_rep_id in (select public.my_emp_ids()))), '[]'),
    'suppliers', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name) order by p.name) from public.parties p where p.company_id = p_company and p.kind = 'supplier' and p.active is not false), '[]'),
    'items', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'code', i.code, 'name', i.name, 'type', i.type, 'warranty_months', i.warranty_months) order by i.code) from public.items i where i.company_id = p_company and coalesce(i.active, true)), '[]'));
end $$;
revoke all on function public.cs_pick(uuid) from public, anon;
grant execute on function public.cs_pick(uuid) to authenticated;
-- the assignee list puts the service team first
select public.c71_patch('cs_people', '''branch'', e.branch_id)', '''branch'', e.branch_id, ''cs'', exists(select 1 from public.cs_team_members t where t.company_id = e.company_id and t.employee_id = e.id and t.active))');

-- ---------- C3, C6: the IT desk ----------
-- the role «مدير التقنية» is IT's own (it_cos, 0340): his first answer stops the response clock like the team's
select public.c71_patch('it_is_team', 'array[''owner'',''admin'']', 'array[''owner'',''admin'',''itadmin'']');
select public.c71_patch('it_is_team', 'm.role in (''owner'',''admin'')', 'm.role in (''owner'',''admin'',''itadmin'')');
-- the requester answers a ticket that waits for him: it goes back to work and its clock runs again (it_sla_trg)
select public.c71_patch('it_ticket_note', 'values (p_id, t.company_id, public.signer_name(t.company_id), btrim(p_body));',
'values (p_id, t.company_id, public.signer_name(t.company_id), btrim(p_body));
  if t.status = ''waiting'' and t.requester = (select auth.uid()) and t.assignee is distinct from t.requester then
    update public.it_tickets set status = case when assignee is null then ''open'' else ''in_progress'' end where id = p_id; end if;');
-- the open tickets whose last word is the requester's: the bell of IT
create or replace function public.it_replies(p_company uuid) returns int language plpgsql stable security definer set search_path = public as $$
begin
  if p_company not in (select public.it_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return (select count(*)::int from public.it_tickets t join lateral (select n.by_user from public.it_ticket_notes n where n.ticket_id = t.id order by n.at desc limit 1) x on true
           where t.company_id = p_company and t.status in ('open','in_progress','waiting') and x.by_user = t.requester
             and (t.assignee is null or t.assignee = (select auth.uid()) or public.has_role(p_company, array['owner','admin','itadmin'])));
end $$;
revoke all on function public.it_replies(uuid) from public, anon;
grant execute on function public.it_replies(uuid) to authenticated;

-- ---------- C24: a ticket given to an agent is told to him ----------
select public.c71_patch('cs_alerts', '''mine_due'',', '''mine_new'', (select count(*) from public.service_tickets t where t.company_id = p_company and me is not null and t.assigned_to = me and t.status in (''new'',''open'') and t.first_reply_at is null and t.merged_into is null),
    ''mine_due'',');

-- ---------- C8: the estimate promises «the invoice does not go above the amount approved», to a company as to a consumer ----------
-- A business: the cap is the last estimate it approved, also while a newer one waits or was declined; estimates sent and none approved = no invoice;
-- no estimate at all = billed as before. A consumer keeps the stricter rule of 0360: the present estimate must be approved (CPL art. 10).
select public.c71_patch('cs_rma_bill_check', 'if not public.cs_rma_needs_ok(r) then return; end if;
  select amount into a from public.cs_rma_quotes where rma_id = p_rma and status = ''approved'';', 'if public.cs_rma_needs_ok(r) then
    select amount into a from public.cs_rma_quotes where rma_id = p_rma and status = ''approved'';
  else
    if not exists(select 1 from public.cs_rma_quotes where rma_id = p_rma) then return; end if;
    select amount into a from public.cs_rma_quotes where rma_id = p_rma and (status = ''approved'' or (status = ''replaced'' and decided_at is not null)) order by decided_at desc, sent_at desc limit 1;
    if a is null then raise exception ''أُرسل للعميل تقدير ولم يوافق عليه بعد. لا تصدر فاتورة الإصلاح قبل موافقته''; end if;
  end if;');

-- ---------- C16: the training copy takes a flexible (or a weekly) shift as it is ----------
select public.c71_patch('sandbox_create', 'insert into public.shifts(company_id, name, start_time, end_time, grace_min, work_days, is_default, name_en, break_min, ramadan_start, ramadan_end)
  select cid, name, start_time, end_time, grace_min, work_days, is_default, name_en, break_min, ramadan_start, ramadan_end from public.shifts',
'insert into public.shifts(company_id, name, start_time, end_time, grace_min, work_days, is_default, name_en, break_min, ramadan_start, ramadan_end, flex, core_start, core_end, req_min, std)
  select cid, name, start_time, end_time, grace_min, work_days, is_default, name_en, break_min, ramadan_start, ramadan_end, flex, core_start, core_end, req_min, std from public.shifts');

-- ---------- C25: an outside auditor whose access has ended is told so (he was offered to open a company of his own) ----------
create or replace function public.my_audit_ended() returns text language sql stable security definer set search_path = public as $$
  select c.name from public.audit_access a join public.companies c on c.id = a.company_id
   where lower(a.email) = lower(coalesce((select auth.jwt()->>'email'), '')) and coalesce((select auth.jwt()->>'email'), '') <> '' and (not a.active or a.expires_on < public.riyadh_today())
     and exists(select 1 from auth.users u where u.id = (select auth.uid()) and u.email_confirmed_at is not null and lower(u.email) = lower(a.email))
   order by a.expires_on desc limit 1 $$;
revoke all on function public.my_audit_ended() from public, anon;
grant execute on function public.my_audit_ended() to authenticated;

-- ---------- C36: a legal request is not needed yesterday ----------
select public.c71_patch('legal_request_open', 'insert into public.legal_requests(', 'if p_needed_by < public.riyadh_today() then raise exception ''تاريخ «مطلوب قبل» مضى، اختر اليوم أو ما بعده''; end if;
  insert into public.legal_requests(');

-- ---------- C10: a lead form belongs to a campaign ----------
alter table public.lead_forms add column if not exists campaign_id uuid references public.marketing_campaigns(id) on delete set null;
create index if not exists lead_forms_campaign on public.lead_forms(campaign_id);
select public.c71_patch('lead_form_save', 'if fid is null then', 'if nullif(p->>''campaign'', '''') is not null and not exists(select 1 from public.marketing_campaigns where id = (p->>''campaign'')::uuid and company_id = p_company) then raise exception ''الحملة غير موجودة''; end if;
  if length(btrim(coalesce(p->>''name'', ''''))) < 2 then raise exception ''اكتب اسم النموذج''; end if;
  if fid is null then');
select public.c71_patch('lead_form_save', 'consent_text, pipeline_id, owner_id)', 'consent_text, pipeline_id, owner_id, campaign_id)');
select public.c71_patch('lead_form_save', 'nullif(p->>''pipeline'', '''')::uuid, nullif(p->>''owner'', '''')::uuid) returning id into fid;', 'nullif(p->>''pipeline'', '''')::uuid, nullif(p->>''owner'', '''')::uuid, nullif(p->>''campaign'', '''')::uuid) returning id into fid;');
-- a page of the app still open from before this release sends no «campaign»: the form keeps the one it has
select public.c71_patch('lead_form_save', 'owner_id = nullif(p->>''owner'', '''')::uuid, active', 'owner_id = nullif(p->>''owner'', '''')::uuid, campaign_id = case when p ? ''campaign'' then nullif(p->>''campaign'', '''')::uuid else campaign_id end, active');
select public.c71_patch('lead_form_submit', 'note, owner_id, pipeline_id, form_id,', 'note, owner_id, pipeline_id, campaign_id, form_id,');
select public.c71_patch('lead_form_submit', 'f.owner_id, f.pipeline_id, f.id,', 'f.owner_id, f.pipeline_id, f.campaign_id, f.id,');

-- ---------- C11, C19: a visitor types a number as he writes it, and a refusal is said in words ----------
create or replace function public.lat_digits(p text) returns text language sql immutable set search_path = public as $$
  select translate(p, '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹', '01234567890123456789') $$;
revoke all on function public.lat_digits(text) from public, anon, authenticated;
-- a mobile as people write it: Arabic digits, spaces, dashes, brackets, 00966 or +966 (0). Letters stay, so each form's own check refuses them
create or replace function public.phone_clean(p text) returns text language sql immutable set search_path = public as $$
  select regexp_replace(regexp_replace(regexp_replace(regexp_replace(public.lat_digits(coalesce(p, '')), '^(\s*(?:\+|00)[\s.-]*[0-9]{1,3}[\s.-]*)\(0\)', '\1'), '[\s().\u00a0\u200e\u200f\u2066-\u2069\u2010-\u2015-]', '', 'g'), '^00', '+'), '^(\+?966)0', '\1') $$;
revoke all on function public.phone_clean(text) from public, anon, authenticated;
select public.c71_patch('lead_form_submit', 'left(btrim(coalesce(p->>''phone'', '''')), 30)', 'left(public.phone_clean(p->>''phone''), 30)');
select public.c71_patch('careers_apply', 'regexp_replace(coalesce(p_phone, ''''),', 'regexp_replace(public.phone_clean(p_phone),');
select public.c71_patch('supplier_reg_submit', 'regexp_replace(coalesce(p_doc->>''phone'', ''''),', 'regexp_replace(public.phone_clean(p_doc->>''phone''),');
select public.c71_patch('law_firm_apply_do', 'regexp_replace(coalesce(p->>''phone'', ''''),', 'regexp_replace(public.phone_clean(p->>''phone''),');
select public.c71_patch('booking_make', 'if length(btrim(coalesce(p_name, ''''))) < 3 then', 'p_phone := public.phone_clean(p_phone);
  if length(btrim(coalesce(p_name, ''''))) < 3 then');
select public.c71_patch('event_reg_submit', 'if e.consent_text is not null and', 'p := p || jsonb_strip_nulls(jsonb_build_object(''phone'', nullif(public.phone_clean(p->>''phone''), '''')));
  if e.consent_text is not null and');
select public.c71_patch('shop_order', 'if jsonb_typeof(p_lines) <> ''array''', 'p_phone := public.phone_clean(p_phone);
  if length(btrim(coalesce(p_name, ''''))) < 2 then raise exception ''اكتب اسمك''; end if;
  if p_phone !~ ''^\+?[0-9]{8,15}$'' then raise exception ''رقم الجوال غير صحيح''; end if;
  if nullif(btrim(coalesce(p_email, '''')), '''') is not null and btrim(p_email) !~ ''^[^@\s]+@[^@\s]+\.[^@\s]+$'' then raise exception ''البريد الإلكتروني غير صحيح''; end if;
  if jsonb_typeof(p_lines) <> ''array''');

-- ---------- C20: the search of the whole system also finds what the services keep ----------
-- Runs as the person himself: the rules of each table decide, a confidential case stays hidden from whoever may not read it.
create or replace function public.quick_find_more(p_company uuid, p_q text) returns jsonb language sql stable security invoker set search_path = public as $$
  with q as (select public.cs_norm(btrim(public.lat_digits(p_q))) v)
  select case when length(q.v) < 2 or p_company is null then '{}'::jsonb else jsonb_build_object(
    'ticket', coalesce((select jsonb_agg(to_jsonb(x)) from (select t.id, t.no, t.subject t from public.service_tickets t where t.company_id = p_company and position(q.v in public.cs_norm(t.no || ' ' || t.subject || ' ' || coalesce(t.serial, ''))) > 0 order by t.created_at desc limit 4) x), '[]'),
    'rma', coalesce((select jsonb_agg(to_jsonb(x)) from (select r.id, r.no, coalesce(r.serial, r.fault, '') t from public.cs_rma r where r.company_id = p_company and position(q.v in public.cs_norm(r.no || ' ' || coalesce(r.serial, ''))) > 0 order by r.created_at desc limit 4) x), '[]'),
    'it', coalesce((select jsonb_agg(to_jsonb(x)) from (select t.id, t.no, t.subject t, t.company_id in (select public.it_cos()) desk from public.it_tickets t where t.company_id = p_company and position(q.v in public.cs_norm(t.no || ' ' || t.subject)) > 0 order by t.created_at desc limit 4) x), '[]'),
    'device', coalesce((select jsonb_agg(to_jsonb(x)) from (select a.id, a.tag no, concat_ws(' ', a.brand, a.model, a.serial) t from public.it_assets a where a.company_id = p_company and a.company_id in (select public.it_cos()) and position(q.v in public.cs_norm(concat_ws(' ', a.tag, a.serial, a.brand, a.model, a.hostname))) > 0 order by a.tag limit 4) x), '[]'),
    'case', coalesce((select jsonb_agg(to_jsonb(x)) from (select c.id, c.no, c.title t from public.legal_cases c where c.company_id = p_company and position(q.v in public.cs_norm(concat_ws(' ', c.no, c.title, c.opponent, c.case_no))) > 0 order by c.created_at desc limit 4) x), '[]'),
    'project', coalesce((select jsonb_agg(to_jsonb(x)) from (select p.id, p.no, p.name t from public.projects p where p.company_id = p_company and position(q.v in public.cs_norm(p.no || ' ' || p.name)) > 0 order by p.created_at desc limit 4) x), '[]')) end
  from q $$;
revoke all on function public.quick_find_more(uuid, text) from public, anon;
grant execute on function public.quick_find_more(uuid, text) to authenticated;
grant execute on function public.lat_digits(text), public.cs_norm(text) to authenticated;   -- pure text; quick_find_more runs as its caller
drop function public.c71_patch(text, text, text, int);
notify pgrst, 'reload schema';
