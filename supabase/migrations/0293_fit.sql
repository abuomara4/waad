-- 0293: fit of what exists (renewal-and-fit review 2026-12-19, items F3, F4, F12, Z3; Z1 tours are app-only, app/src/fit.js).
--  F3  the menu: each person's «show every page» choice is kept in the account (not the device), the owner/admin pins or hides
--      pages in the focused menu for the whole company. Nothing is removed or locked: «show all» is one tap away, and the plan,
--      the departments and the permissions still decide what can be shown (the app filters before these preferences apply).
--  F4  the business activity chosen at sign-up shapes the focused menu, the home shortcuts and the «ابدأ هنا» steps (app), and
--      here sets sample defaults once (a restaurant starts with the restaurant point of sale). Four activities added.
--  F12 a company run by its owner alone: a payroll or a document approval that would pass through absent roles (HR, finance,
--      several approvers) is approved in one step by the owner, every skipped step written with an audit note. Company setting
--      `solo_approval` = 'one' (default) or 'each' (the owner signs every step, as before). HR requests already approve once
--      when the same person holds the next steps (0037) and fall to the owner when nobody else holds the step (0085).
--  Z3  a training copy («نسخة تدريبية») of a company: settings, chart of accounts, items, policies, shifts, holidays, workflows…
--      never employees, payroll, customers, suppliers or any personal data. Owner only (nobody else can be added), counted in the
--      10 companies of the account (0244), follows the source company's plan and dates (never billed on its own), marked in its name.

/* ---------- F4: more activities ---------- */
alter table public.companies drop constraint if exists companies_industry_check;
alter table public.companies add constraint companies_industry_check check (industry is null or industry in
  ('trade','contracting','services','food','industry','health','education','tech','realestate','transport','hospitality','nonprofit','other'));
alter table public.companies add column if not exists fit_applied_at timestamptz;
alter table public.companies add column if not exists solo_approval text not null default 'one';
alter table public.companies drop constraint if exists companies_solo_approval_check;
alter table public.companies add constraint companies_solo_approval_check check (solo_approval in ('one','each'));
alter table public.companies add column if not exists sandbox_of uuid references public.companies(id) on delete set null;
create index if not exists companies_sandbox_of on public.companies(sandbox_of) where sandbox_of is not null;

-- the sample defaults of an activity, applied once (when the activity is first chosen); the owner can change any of them later
create or replace function public.companies_fit_defaults() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.fit_applied_at is null and new.industry is not null and (tg_op = 'INSERT' or old.industry is null) then
    if new.industry in ('food','hospitality') and new.pos_mode = 'retail' then new.pos_mode := 'restaurant'; end if;
    new.fit_applied_at := now();
  end if;
  -- a training copy stays one (and a real company never becomes one) except through sandbox_create
  if tg_op = 'UPDATE' and new.sandbox_of is distinct from old.sandbox_of and coalesce(current_setting('waad.sandbox', true), '') <> 'on' then
    raise exception 'لا يتغير نوع المنشأة (نسخة تدريبية)' using errcode = '42501'; end if;
  if tg_op = 'INSERT' and new.sandbox_of is not null and coalesce(current_setting('waad.sandbox', true), '') <> 'on' then
    raise exception 'النسخة التدريبية من «إعدادات المنشأة» فقط' using errcode = '42501'; end if;
  return new;
end $$;
drop trigger if exists companies_fit_defaults on public.companies;
create trigger companies_fit_defaults before insert or update on public.companies for each row execute function public.companies_fit_defaults();
revoke all on function public.companies_fit_defaults() from public, anon, authenticated;

/* ---------- F3: menu preferences ---------- */
-- user_id null = the company's own pins / hides (owner or admin); a user's row = his «show every page» choice and his own pins
create table if not exists public.nav_prefs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid references auth.users(id) on delete cascade,
  full_menu boolean,
  pins text[] not null default '{}' check (cardinality(pins) <= 60),
  hides text[] not null default '{}' check (cardinality(hides) <= 120),
  updated_at timestamptz not null default now()
);
create unique index if not exists nav_prefs_one on public.nav_prefs(company_id, coalesce(user_id, '00000000-0000-0000-0000-000000000000'::uuid));
create index if not exists nav_prefs_user on public.nav_prefs(user_id) where user_id is not null;
alter table public.nav_prefs enable row level security;
drop policy if exists nav_prefs_read on public.nav_prefs;
create policy nav_prefs_read on public.nav_prefs for select
  using (user_id = (select auth.uid()) or (user_id is null and company_id in (select public.my_cos())));
revoke all on public.nav_prefs from anon, authenticated;
grant select on public.nav_prefs to authenticated;

-- a menu address: «#/word», «#/word/word» or «#/forms?d=x» (nothing else is stored)
create or replace function public.nav_routes_ok(p text[]) returns text[]
language sql immutable set search_path = public as $$
  select coalesce(array_agg(distinct r order by r), '{}') from unnest(coalesce(p, '{}')) r where r ~ '^#/[a-z0-9_]{1,30}(/[a-z0-9_]{1,30})?(\?d=[a-z]{1,12})?$'
$$;
revoke all on function public.nav_routes_ok(text[]) from public, anon, authenticated;

create or replace function public.nav_pref_set(p_company uuid, p_full boolean default null, p_pins text[] default null) returns void
language plpgsql security definer set search_path = public as $$
declare me uuid := (select auth.uid()); v_pins text[] := public.nav_routes_ok(p_pins);
begin
  if me is null or not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if cardinality(v_pins) > 60 then raise exception 'الحد 60 صفحة مثبتة'; end if;
  update public.nav_prefs n set full_menu = p_full, pins = case when p_pins is null then n.pins else v_pins end, updated_at = now()
   where n.company_id = p_company and n.user_id = me;
  if not found then insert into public.nav_prefs(company_id, user_id, full_menu, pins) values (p_company, me, p_full, v_pins); end if;
end $$;
revoke all on function public.nav_pref_set(uuid, boolean, text[]) from public, anon;
grant execute on function public.nav_pref_set(uuid, boolean, text[]) to authenticated;

create or replace function public.nav_company_set(p_company uuid, p_pins text[], p_hides text[]) returns void
language plpgsql security definer set search_path = public as $$
declare v_pins text[] := public.nav_routes_ok(p_pins); v_hides text[] := public.nav_routes_ok(p_hides);
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'للمالك أو مدير النظام' using errcode = '42501'; end if;
  if cardinality(v_pins) > 60 or cardinality(v_hides) > 120 then raise exception 'عدد الصفحات أكبر من المسموح'; end if;
  v_hides := array(select x from unnest(v_hides) x where x <> '#/home' and not x = any(v_pins));   -- the home page is never hidden
  update public.nav_prefs n set pins = v_pins, hides = v_hides, updated_at = now() where n.company_id = p_company and n.user_id is null;
  if not found then insert into public.nav_prefs(company_id, user_id, pins, hides) values (p_company, null, v_pins, v_hides); end if;
end $$;
revoke all on function public.nav_company_set(uuid, text[], text[]) from public, anon;
grant execute on function public.nav_company_set(uuid, text[], text[]) to authenticated;

/* ---------- F12: one-step approval for a company run by its owner alone ---------- */
-- nobody but the owner(s) holds a management role (admin, HR, finance, accountant, storekeeper, line manager)
create or replace function public.solo_company(p_company uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select not exists(select 1 from public.members m where m.company_id = p_company and m.role <> 'owner'
                       and (m.role <> 'employee' or m.extra_roles && array['admin','hr','finance','accountant','storekeeper','manager'])
                       and public.member_live(m.employee_id, m.role))
$$;
revoke all on function public.solo_company(uuid) from public, anon, authenticated;

create table if not exists public.solo_approvals (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null check (kind in ('payroll','document')),
  ref_id uuid not null,
  steps text[] not null default '{}',
  actor uuid,
  actor_name text,
  note text not null,
  at timestamptz not null default now()
);
create index if not exists solo_approvals_co on public.solo_approvals(company_id, at desc);
alter table public.solo_approvals enable row level security;
drop policy if exists solo_approvals_read on public.solo_approvals;
create policy solo_approvals_read on public.solo_approvals for select using (company_id in (select public.role_cos(array['owner','admin'])));
revoke all on public.solo_approvals from anon, authenticated;
grant select on public.solo_approvals to authenticated;

create or replace function public.solo_info(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('solo', public.solo_company(p_company),
    'mode', (select solo_approval from public.companies where id = p_company),
    'owner', coalesce(public.has_role(p_company, array['owner']), false));
end $$;
revoke all on function public.solo_info(uuid) from public, anon;
grant execute on function public.solo_info(uuid) to authenticated;

create or replace function public.solo_mode_set(p_company uuid, p_mode text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner']), false) then raise exception 'لصاحب المنشأة' using errcode = '42501'; end if;
  if p_mode not in ('one','each') then raise exception 'اختيار غير صحيح'; end if;
  update public.companies set solo_approval = p_mode where id = p_company;
end $$;
revoke all on function public.solo_mode_set(uuid, text) from public, anon;
grant execute on function public.solo_mode_set(uuid, text) to authenticated;

-- the owner alone: HR sign-off, finance sign-off and the final approval in one step (the run keeps all three names and times)
create or replace function public.payroll_solo_approve(p_run uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare r public.payroll_runs; st text[] := '{}'; je uuid;
begin
  select * into r from public.payroll_runs where id = p_run;
  if not found then raise exception 'المسير غير موجود'; end if;
  if not coalesce(public.has_role(r.company_id, array['owner']), false) then raise exception 'الاعتماد بخطوة واحدة لصاحب المنشأة' using errcode = '42501'; end if;
  if not public.solo_company(r.company_id) then raise exception 'في المنشأة مسؤولون آخرون: يعتمد كل منهم مرحلته' using errcode = '42501'; end if;
  if (select solo_approval from public.companies where id = r.company_id) <> 'one' then raise exception 'الاعتماد بخطوة واحدة متوقف في إعدادات المنشأة'; end if;
  if r.status <> 'draft' then raise exception 'المسير معتمد مسبقا'; end if;
  if r.hr_ok_at is null then perform public.payroll_sign(p_run); st := st || 'hr'::text; end if;
  if (select fin_ok_at from public.payroll_runs where id = p_run) is null then perform public.payroll_sign(p_run); st := st || 'finance'::text; end if;
  je := public.payroll_approve(p_run); st := st || 'final'::text;
  insert into public.solo_approvals(company_id, kind, ref_id, steps, actor, actor_name, note)
  values (r.company_id, 'payroll', p_run, st, (select auth.uid()), public.signer_name(r.company_id),
          'اعتماد بخطوة واحدة: صاحب المنشأة هو المسؤول الوحيد عن الموارد البشرية والمالية والإدارة');
  return je;
end $$;
revoke all on function public.payroll_solo_approve(uuid) from public, anon;
grant execute on function public.payroll_solo_approve(uuid) to authenticated;

-- a document approval (0228/0231 engine): the owner approves every remaining step at once, each step recorded with the note
create or replace function public.appr_act_solo(p_id uuid, p_note text default null) returns text
language plpgsql security definer set search_path = public as $$
declare p public.appr_requests; res text; n int := 0; st text[] := '{}';
begin
  select * into p from public.appr_requests where id = p_id;
  if not found then raise exception 'غير موجود'; end if;
  if not coalesce(public.has_role(p.company_id, array['owner']), false) then raise exception 'الاعتماد بخطوة واحدة لصاحب المنشأة' using errcode = '42501'; end if;
  if not public.solo_company(p.company_id) then raise exception 'في المنشأة مسؤولون آخرون: يعتمد كل منهم مرحلته' using errcode = '42501'; end if;
  if (select solo_approval from public.companies where id = p.company_id) <> 'one' then raise exception 'الاعتماد بخطوة واحدة متوقف في إعدادات المنشأة'; end if;
  loop
    st := st || (p.step + n)::text;
    res := public.appr_act(p_id, true, case when n = 0 then p_note else 'اعتماد تلقائي: صاحب المنشأة هو المعتمد الوحيد' end);
    n := n + 1;
    exit when res <> 'next' or n >= 10;
  end loop;
  if n > 1 then
    insert into public.solo_approvals(company_id, kind, ref_id, steps, actor, actor_name, note)
    values (p.company_id, 'document', p_id, st, (select auth.uid()), public.signer_name(p.company_id),
            'اعتماد بخطوة واحدة: صاحب المنشأة هو المعتمد الوحيد في كل المراحل');
  end if;
  return res;
end $$;
revoke all on function public.appr_act_solo(uuid, text) from public, anon;
grant execute on function public.appr_act_solo(uuid, text) to authenticated;

/* ---------- Z3: training copy ---------- */
-- only the owner who made it: no member, invitation or staff login can be added to a training copy
create or replace function public.members_sandbox_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if exists(select 1 from public.companies c where c.id = new.company_id and c.sandbox_of is not null)
     and exists(select 1 from public.members m where m.company_id = new.company_id and m.user_id <> new.user_id) then
    raise exception 'النسخة التدريبية لصاحب المنشأة وحده' using errcode = '42501'; end if;
  return new;
end $$;
drop trigger if exists members_sandbox_guard on public.members;
create trigger members_sandbox_guard before insert on public.members for each row execute function public.members_sandbox_guard();
revoke all on function public.members_sandbox_guard() from public, anon, authenticated;

-- the copy follows the source company's subscription (plan, departments, dates): it is never billed or reminded on its own
create or replace function public.sandbox_sub_mirror(p_src uuid, p_box uuid) returns void
language plpgsql security definer set search_path = public as $$
declare s public.company_subscriptions;
begin
  select * into s from public.company_subscriptions where company_id = p_src;
  if not found then return; end if;
  update public.company_subscriptions d set status = s.status, plan = s.plan, plan_id = s.plan_id, modules = s.modules, trial_ends = s.trial_ends,
         sub_ends = s.sub_ends, payroll_proven_on = s.payroll_proven_on, max_employees = s.max_employees, nurture = s.nurture,
         notified_at = coalesce(d.notified_at, now()), welcomed_at = coalesce(d.welcomed_at, now()),
         reminded_end = case when s.status = 'trial' then public.trial_live_until(s.trial_ends, s.payroll_proven_on) else s.sub_ends end,
         note = 'نسخة تدريبية', updated_at = now()
   where d.company_id = p_box;
end $$;
revoke all on function public.sandbox_sub_mirror(uuid, uuid) from public, anon, authenticated;

create or replace function public.sandbox_sub_follow() returns trigger
language plpgsql security definer set search_path = public as $$
declare b uuid;
begin
  if pg_trigger_depth() > 2 then return null; end if;
  for b in select id from public.companies where sandbox_of = new.company_id loop perform public.sandbox_sub_mirror(new.company_id, b); end loop;
  return null;
end $$;
drop trigger if exists sandbox_sub_follow on public.company_subscriptions;
create trigger sandbox_sub_follow after update on public.company_subscriptions for each row execute function public.sandbox_sub_follow();
revoke all on function public.sandbox_sub_follow() from public, anon, authenticated;

create or replace function public.sandbox_create(p_src uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare src public.companies; cid uuid; me uuid := (select auth.uid()); cols text; out jsonb := '{}'; k int;
begin
  select * into src from public.companies where id = p_src;
  if not found or not coalesce(public.has_role(p_src, array['owner']), false) then raise exception 'النسخة التدريبية لصاحب المنشأة' using errcode = '42501'; end if;
  if src.sandbox_of is not null then raise exception 'هذه نسخة تدريبية أصلا'; end if;
  if exists(select 1 from public.companies where sandbox_of = p_src) then raise exception 'لهذه المنشأة نسخة تدريبية: افتحها من قائمة المنشآت'; end if;
  if (select count(*) from public.members where user_id = me and role = 'owner') >= 10 then
    raise exception 'الحد الأعلى 10 منشآت لكل حساب، والنسخة التدريبية تُحسب منها'; end if;
  if not exists(select 1 from public.company_subscriptions where company_id = p_src and status in ('trial','active')) then
    raise exception 'النسخة التدريبية لمنشأة اشتراكها أو تجربتها سارية'; end if;
  perform set_config('waad.sandbox', 'on', true);
  insert into public.companies(name, name_en, xfer_consent_at, sandbox_of)
  values (left(src.name, 150) || ' — نسخة تدريبية', nullif(coalesce(src.name_en, '') || ' (training copy)', ' (training copy)'), now(), p_src) returning id into cid;
  insert into public.members(company_id, user_id, role) values (cid, me, 'owner');
  perform public.seed_company(cid);
  perform public.sandbox_sub_mirror(p_src, cid);
  -- the settings: every column except identity, people, keys, registrations, report recipients and anything unique
  select string_agg(quote_ident(c.column_name), ', ' order by c.ordinal_position) into cols
    from information_schema.columns c
   where c.table_schema = 'public' and c.table_name = 'companies' and c.udt_name <> 'uuid'
     and c.column_name not in ('id','name','name_en','created_at','code','vat_no','cr_no','unified_no','mhrsd_no','gosi_no','iban','email','phone','logo',
       'xfer_consent_at','monthly_report','monthly_report_sent','weekly_report','weekly_report_sent','reports','reports_sent','careers_token','ref_code',
       'ref_rewarded_at','ref_credit_days','ref_call','ref_story','ref_logo','ref_contact','ref_at','chat_key','shop_key','wel_photo','books_closed_through',
       'fit_applied_at','sandbox_of')
     and not exists(select 1 from pg_index i join pg_attribute a on a.attrelid = i.indrelid and a.attnum = any(i.indkey)
                     where i.indrelid = 'public.companies'::regclass and i.indisunique and a.attname = c.column_name);
  execute format('update public.companies d set (%s) = (select %s from public.companies s where s.id = $1) where d.id = $2', cols, cols) using p_src, cid;
  update public.companies set fit_applied_at = now() where id = cid;
  -- chart of accounts as the source has it
  insert into public.accounts(company_id, code, name, type, parent_code, is_header, name_en, inactive, no_manual, control, currency, fs_line)
  select cid, code, name, type, parent_code, is_header, name_en, inactive, no_manual, control, currency, fs_line from public.accounts where company_id = p_src
  on conflict (company_id, code) do update set name = excluded.name, type = excluded.type, parent_code = excluded.parent_code, is_header = excluded.is_header,
    name_en = excluded.name_en, inactive = excluded.inactive, no_manual = excluded.no_manual, control = excluded.control, currency = excluded.currency, fs_line = excluded.fs_line;
  get diagnostics k = row_count; out := out || jsonb_build_object('accounts', k);
  insert into public.cost_centers(company_id, code, name, name_en, active) select cid, code, name, name_en, active from public.cost_centers where company_id = p_src on conflict do nothing;
  get diagnostics k = row_count; out := out || jsonb_build_object('cost_centers', k);
  insert into public.departments(company_id, name, name_en) select cid, name, name_en from public.departments where company_id = p_src on conflict do nothing;
  get diagnostics k = row_count; out := out || jsonb_build_object('departments', k);
  insert into public.items(company_id, code, name, type, unit, sale_price, reorder_level, name_en, track_expiry, reorder_qty, barcode, category, purchase_price,
                           vat_rate, active, track_serial, vat_exempt_code, vat_exempt_reason, custom, warranty_months, attrs, kit_auto)
  select cid, code, name, type, unit, sale_price, reorder_level, name_en, track_expiry, reorder_qty, barcode, category, purchase_price,
         vat_rate, active, track_serial, vat_exempt_code, vat_exempt_reason, custom, warranty_months, attrs, kit_auto from public.items where company_id = p_src on conflict do nothing;
  get diagnostics k = row_count; out := out || jsonb_build_object('items', k);
  insert into public.warehouses(company_id, code, name, name_en, is_default, active) select cid, code, name, name_en, is_default, active from public.warehouses where company_id = p_src on conflict do nothing;
  get diagnostics k = row_count; out := out || jsonb_build_object('warehouses', k);
  insert into public.shifts(company_id, name, start_time, end_time, grace_min, work_days, is_default, name_en, break_min, ramadan_start, ramadan_end)
  select cid, name, start_time, end_time, grace_min, work_days, is_default, name_en, break_min, ramadan_start, ramadan_end from public.shifts where company_id = p_src on conflict do nothing;
  get diagnostics k = row_count; out := out || jsonb_build_object('shifts', k);
  insert into public.holidays(company_id, day, name, name_en) select cid, day, name, name_en from public.holidays where company_id = p_src on conflict do nothing;
  get diagnostics k = row_count; out := out || jsonb_build_object('holidays', k);
  insert into public.workflows(company_id, kind, route, g_above, f_above) select cid, kind, route, g_above, f_above from public.workflows where company_id = p_src
  on conflict (company_id, kind) do update set route = excluded.route, g_above = excluded.g_above, f_above = excluded.f_above;
  get diagnostics k = row_count; out := out || jsonb_build_object('workflows', k);
  insert into public.expense_policies(company_id, category, per_claim, monthly, hard) select cid, category, per_claim, monthly, hard from public.expense_policies where company_id = p_src on conflict do nothing;
  get diagnostics k = row_count; out := out || jsonb_build_object('expense_policies', k);
  insert into public.custom_fields(company_id, entity, label, label_en, kind, options, sort, active) select cid, entity, label, label_en, kind, options, sort, active from public.custom_fields where company_id = p_src on conflict do nothing;
  get diagnostics k = row_count; out := out || jsonb_build_object('custom_fields', k);
  insert into public.price_lists(company_id, name, name_en, discount_pct, is_default, active) select cid, name, name_en, discount_pct, is_default, active from public.price_lists where company_id = p_src on conflict do nothing;
  get diagnostics k = row_count; out := out || jsonb_build_object('price_lists', k);
  -- policies: the current text (no acknowledgements, no quiz answers, no department targeting: departments are new rows here)
  insert into public.policies(company_id, title, title_en, body, body_en, active, created_by, owner_name, ack_yearly)
  select cid, title, title_en, body, body_en, active, me, owner_name, ack_yearly from public.policies where company_id = p_src;
  get diagnostics k = row_count; out := out || jsonb_build_object('policies', k);
  -- document approval rules that name roles only (rules naming people or branches belong to the source company)
  insert into public.appr_rules(company_id, doc_type, min_amount, steps, active, note, escalate_hours)
  select cid, doc_type, min_amount, steps, active, note, escalate_hours from public.appr_rules
   where company_id = p_src and branch_id is null and steps::text !~ '"(user|users|manager)"';
  get diagnostics k = row_count; out := out || jsonb_build_object('appr_rules', k);
  perform set_config('waad.sandbox', '', true);
  return jsonb_build_object('id', cid, 'copied', out);
end $$;
revoke all on function public.sandbox_create(uuid) from public, anon;
grant execute on function public.sandbox_create(uuid) to authenticated;

notify pgrst, 'reload schema';
