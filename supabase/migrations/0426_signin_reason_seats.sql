-- 0426 (the owner, 2 January 2027: items 1, 4 and 31 of the 45-item review).
-- 1. Sign-in. The account lock of 0359 covered managers only: now every account, the owner's included (the link sent to the person's own
--    e-mail and two-step verification still open it at once, so nobody is kept out of his company by a colleague's wrong passwords).
--    The idle sign-out (0210) was off unless the owner switched it on: now a device left for 30 minutes signs out the management accounts;
--    a company may widen it to every user, change the time or switch it off.
-- 4. The reason of an edit, kept in the change log. The app sends it beside the edit; a company may require it for the important records
--    or for every edit made in a record's own form. Off by default.
-- 31. More employees than the subscription was priced for: the claim is prepared by itself, and reaches the customer only after Waad approves it.

/* ================= 1. sign-in ================= */
-- once: running this file again never switches it back on for a company that switched it off
do $$ begin
  if not exists(select 1 from information_schema.columns where table_schema = 'public' and table_name = 'companies' and column_name = 'idle_scope') then
    alter table public.companies add column idle_scope text not null default 'all' check (idle_scope in ('all', 'mgmt'));
    update public.companies set idle_minutes = 30, idle_scope = 'mgmt' where idle_minutes is null;
    alter table public.companies alter column idle_minutes set default 30;
    alter table public.companies alter column idle_scope set default 'mgmt';
  end if;
end $$;
drop function if exists public.idle_policy_set(uuid, int);
create or replace function public.idle_policy_set(p_company uuid, p_minutes int, p_scope text default 'all') returns void
language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','itadmin']), false) then raise exception 'للمالك ومدير النظام ومدير التقنية فقط' using errcode = '42501'; end if;
  if p_minutes is not null and (p_minutes < 5 or p_minutes > 480) then raise exception 'اختر مدة بين 5 دقائق و8 ساعات'; end if;
  if coalesce(p_scope, '') not in ('all', 'mgmt') then raise exception 'اختر من يشمله الخروج التلقائي'; end if;
  update public.companies set idle_minutes = p_minutes, idle_scope = p_scope where id = p_company;
end $$;
revoke all on function public.idle_policy_set(uuid, int, text) from public, anon;
grant execute on function public.idle_policy_set(uuid, int, text) to authenticated;

do $$
declare x text[]; d text;
begin
  foreach x slice 1 in array array[
    ['public.lock_mine()', ' and m.role <> ''owner'' and (m.role <> ''employee'' or cardinality(coalesce(m.extra_roles, ''{}'')) > 0)) x', ') x'],
    ['public.company_locks(uuid)', ' and m.role <> ''owner'' and (m.role <> ''employee'' or cardinality(coalesce(m.extra_roles, ''{}'')) > 0)) x', ') x']] loop
    d := pg_get_functiondef(x[1]::regprocedure);
    if position(x[2] in d) > 0 then execute replace(d, x[2], x[3]);
    elsif position('<> ''owner''' in d) > 0 then raise exception '0426: %', x[1]; end if;
  end loop;
end $$;

/* ================= 4. the reason of an edit ================= */
alter table public.audit_log add column if not exists reason text check (length(reason) <= 300);
alter table public.companies add column if not exists edit_reason text not null default 'off' check (edit_reason in ('off', 'key', 'all'));
-- the records whose change moves money, rights or prices
create or replace function public.reason_key(p_entity text) returns boolean language sql immutable set search_path = public as $$
  select p_entity = any(array['employees','employee_allowances','contracts','items','parties','accounts','branches','members','member_perms','companies','agreements','fixed_assets','warehouses'])
$$;
revoke all on function public.reason_key(text) from public, anon, authenticated;
-- the reason comes in a header (base64 of UTF-8: a header carries Latin letters only); anything unreadable is no reason
create or replace function public.reason_read(p_raw text) returns text language plpgsql immutable set search_path = public as $$
begin
  return left(nullif(btrim(regexp_replace(convert_from(decode(p_raw, 'base64'), 'UTF8'), '[[:cntrl:]]+', ' ', 'g')), ''), 300);
exception when others then return null;
end $$;
revoke all on function public.reason_read(text) from public, anon, authenticated;
create or replace function public.edit_reason_set(p_company uuid, p_mode text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  if coalesce(p_mode, '') not in ('off', 'key', 'all') then raise exception 'اختر متى يُطلب سبب التعديل'; end if;
  update public.companies set edit_reason = p_mode where id = p_company;
end $$;
revoke all on function public.edit_reason_set(uuid, text) from public, anon;
grant execute on function public.edit_reason_set(uuid, text) to authenticated;
-- asked only of an edit a person makes in a record's own form (PATCH): a step that runs through a function has its own rules and its own reason
do $$
declare d text := pg_get_functiondef('public.audit_trigger()'::regprocedure); a text; b text; c text;
begin
  if position('v_why' in d) > 0 then return; end if;
  a := 'v_ip text; v_via text;'; b := '  insert into public.audit_log(company_id, actor, action, entity, entity_id, data, ip, via)'; c := ' v_ip, v_via);';
  if position(a in d) = 0 or position(b in d) = 0 or position(c in d) = 0 then raise exception '0426: audit_trigger'; end if;
  d := replace(d, a, a || ' v_why text;');
  d := replace(d, b, $q$  v_why := case when h->>'x-reason' is not null then public.reason_read(h->>'x-reason') end;
  if tg_op = 'UPDATE' and v_why is null and auth.uid() is not null and current_setting('request.method', true) = 'PATCH'
     and exists(select 1 from public.companies co where co.id = cid and (co.edit_reason = 'all' or (co.edit_reason = 'key' and public.reason_key(tg_table_name))))
     and (to_jsonb(new) - 'updated_at') is distinct from (to_jsonb(old) - 'updated_at') then
    raise exception 'اكتب سبب التعديل' using errcode = 'P0001', hint = 'edit_reason'; end if;
  insert into public.audit_log(company_id, actor, action, entity, entity_id, data, ip, via, reason)$q$);
  execute replace(d, c, ' v_ip, v_via, v_why);');
end $$;
-- the reasons of the lines on the screen: whoever reads the change log, and never a line of a closed section (legal, board, confidential mail)
create or replace function public.change_reasons(p_company uuid, p_ids bigint[]) returns table(id bigint, reason text)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare fin boolean;
begin
  perform public.require_role(p_company, array['owner','admin','finance']);
  fin := not public.has_role(p_company, array['owner','admin']);
  return query select a.id, a.reason from public.audit_log a
    where a.id = any(p_ids[1:2000]) and a.company_id = p_company and a.reason is not null and coalesce(public.audit_area(a.entity), '') = '' and (not fin or a.entity = any(public.fin_entities()));
end $$;
revoke all on function public.change_reasons(uuid, bigint[]) from public, anon;
grant execute on function public.change_reasons(uuid, bigint[]) to authenticated;

/* ================= 31. the claim for more employees ================= */
create table if not exists public.platform_seat_bills (
  id uuid primary key default gen_random_uuid(),
  for_company uuid references public.companies(id) on delete set null, company_name text not null,
  no text unique, source text not null check (source in ('auto', 'request')), status text not null default 'draft' check (status in ('draft', 'issued', 'applied', 'paid', 'cancelled')),
  mode text not null check (mode in ('year', 'instalments')),
  billed int not null, employees int not null, more int not null check (more > 0), month numeric(12,2) not null check (month > 0), days_left int not null default 0, amount numeric(12,2) not null default 0 check (amount >= 0),
  sub_ends date, created_at timestamptz not null default now(), told_at timestamptz,
  issued_at timestamptz, issued_by uuid, payment_id uuid references public.platform_payments(id) on delete set null, paid_at timestamptz,
  cancel_reason text check (length(cancel_reason) <= 300), cancelled_at timestamptz, cancelled_by uuid,
  check (status <> 'issued' or no is not null));
alter table public.platform_seat_bills enable row level security;
revoke all on public.platform_seat_bills from anon, authenticated;
create unique index if not exists platform_seat_bills_one on public.platform_seat_bills(for_company) where status = 'draft';
create index if not exists platform_seat_bills_co on public.platform_seat_bills(for_company, created_at desc);
create index if not exists platform_seat_bills_pay on public.platform_seat_bills(payment_id) where payment_id is not null;
drop trigger if exists a0_view_guard on public.platform_seat_bills; create trigger a0_view_guard before insert or update or delete on public.platform_seat_bills for each row execute function public.view_guard();
drop trigger if exists z9_platform_act on public.platform_seat_bills; create trigger z9_platform_act after insert or update or delete on public.platform_seat_bills for each row execute function public.platform_act();

-- pure (tested): the rest of a year paid once, at ten months a year
create or replace function public.seat_amount(p_month numeric, p_days int) returns numeric language sql immutable set search_path = public as $$
  select round(coalesce(p_month, 0) * 10 * least(greatest(coalesce(p_days, 0), 0), 365) / 365, 2) $$;
-- what a company owes for p_target employees now (null = nothing): the same figures as platform_headcount_over()
create or replace function public.seat_calc(p_company uuid, p_target int) returns jsonb language sql stable security definer set search_path = public as $$
  select case when x.more > 0 and x.ex > 0 and (x.inst or x.lft > 0) then jsonb_build_object('billed', x.billed, 'employees', x.n, 'more', x.more, 'month', round(x.more * x.ex, 2), 'mode', case when x.inst then 'instalments' else 'year' end,
      'days_left', x.lft, 'amount', case when x.inst then 0 else public.seat_amount(x.more * x.ex, x.lft) end, 'sub_ends', x.sub_ends, 'name', x.name) end
    from (select c.name, s.billed_employees billed, t.n, s.sub_ends, (public.plan_month(pl)).extra_price ex, s.bill_mode is not distinct from 'instalments' and s.contract_start is not null inst,
                 greatest(0, coalesce(s.sub_ends - public.riyadh_today(), 0)) lft,
                 greatest(0, t.n - pl.included_employees) - greatest(0, s.billed_employees - pl.included_employees) more
            from public.company_subscriptions s join public.companies c on c.id = s.company_id join public.platform_plans pl on pl.id = s.plan_id
            cross join lateral (select greatest(public.sub_employees(c.id), coalesce(p_target, 0)) n) t
           where s.company_id = p_company and s.status = 'active' and s.sub_of is null and c.sandbox_of is null and s.billed_employees is not null and pl.included_employees is not null and pl.extra_price > 0) x
$$;
revoke all on function public.seat_amount(numeric, int), public.seat_calc(uuid, int) from public, anon, authenticated;

-- one draft a company: written, brought up to date, or closed when the reason for it is gone
create or replace function public.seat_bill_put(p_company uuid, p_target int, p_source text) returns uuid language plpgsql security definer set search_path = public as $$
declare d public.platform_seat_bills; q jsonb; v uuid;
begin
  perform pg_advisory_xact_lock(hashtext('waad_seat_' || p_company));
  select * into d from public.platform_seat_bills where for_company = p_company and status = 'draft';
  q := public.seat_calc(p_company, greatest(coalesce(p_target, 0), case when d.source = 'request' then d.employees else 0 end));
  if q is null then
    if d.id is not null then update public.platform_seat_bills set status = 'cancelled', cancelled_at = now(), cancel_reason = 'لم تعد الزيادة قائمة' where id = d.id; end if;
    return null;
  end if;
  if d.id is not null then
    update public.platform_seat_bills set billed = (q->>'billed')::int, employees = (q->>'employees')::int, more = (q->>'more')::int, month = (q->>'month')::numeric, mode = q->>'mode', days_left = (q->>'days_left')::int,
           amount = (q->>'amount')::numeric, sub_ends = (q->>'sub_ends')::date, source = case when p_source = 'request' then 'request' else source end where id = d.id;
    return d.id;
  end if;
  -- what Waad set aside is not prepared again until the company grows further or renews
  if p_source = 'auto' and exists(select 1 from public.platform_seat_bills c where c.for_company = p_company and c.status = 'cancelled' and c.cancelled_by is not null
       and c.employees >= (q->>'employees')::int and c.sub_ends is not distinct from (q->>'sub_ends')::date) then return null; end if;
  insert into public.platform_seat_bills(for_company, company_name, source, mode, billed, employees, more, month, days_left, amount, sub_ends)
  values (p_company, q->>'name', p_source, q->>'mode', (q->>'billed')::int, (q->>'employees')::int, (q->>'more')::int, (q->>'month')::numeric, (q->>'days_left')::int, (q->>'amount')::numeric, (q->>'sub_ends')::date)
  returning id into v;
  return v;
end $$;
create or replace function public.seat_bills_refresh() returns void language plpgsql security definer set search_path = public as $$
declare c uuid;
begin
  for c in select s.company_id from public.company_subscriptions s where s.status = 'active' and s.sub_of is null and s.billed_employees is not null
           union select b.for_company from public.platform_seat_bills b where b.status = 'draft' and b.for_company is not null loop
    perform public.seat_bill_put(c, null, 'auto');
  end loop;
end $$;
-- for the mail job only: prepares them, and says which ones the team has not been told of
create or replace function public.seat_bills_due() returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform public.seat_bills_refresh();
  return coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.company_name, 'more', b.more, 'mode', b.mode, 'month', b.month, 'amount', b.amount) order by b.created_at)
    from public.platform_seat_bills b where b.status = 'draft' and b.told_at is null), '[]'::jsonb);
end $$;
create or replace function public.seat_bill_told(p_id uuid) returns void language sql security definer set search_path = public as $$
  update public.platform_seat_bills set told_at = now() where id = p_id and told_at is null $$;
revoke all on function public.seat_bill_put(uuid, int, text), public.seat_bills_refresh(), public.seat_bills_due(), public.seat_bill_told(uuid) from public, anon, authenticated;

-- the Waad team (billing)
create or replace function public.platform_seat_bills() returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform public.platform_guard(); perform public.platform_need('billing');
  perform public.seat_bills_refresh();
  return coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'company_id', b.for_company, 'name', b.company_name, 'no', b.no, 'status', b.status, 'source', b.source, 'mode', b.mode, 'billed', b.billed, 'employees', b.employees,
      'more', b.more, 'month', b.month, 'days_left', b.days_left, 'amount', b.amount, 'on', (b.issued_at at time zone 'Asia/Riyadh')::date) order by b.status = 'draft' desc, b.created_at)
    from public.platform_seat_bills b where b.status in ('draft', 'issued')), '[]'::jsonb);
end $$;
-- approved: a year paid once gets its claim; a contract paid monthly has its coming instalments raised
create or replace function public.platform_seat_approve(p_id uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare b public.platform_seat_bills; s public.company_subscriptions; yr text := to_char(public.riyadh_today(), 'YYYY'); n int; k int := 0;
begin
  perform public.platform_guard(); perform public.platform_need('billing');
  select * into b from public.platform_seat_bills where id = p_id;
  if b.id is null or b.status <> 'draft' then raise exception 'المطالبة غير موجودة أو اعتُمدت من قبل'; end if;
  select * into s from public.company_subscriptions where company_id = b.for_company for update;
  if public.seat_bill_put(b.for_company, null, 'auto') is null then raise exception 'لم تعد الزيادة قائمة: حدّث الصفحة'; end if;   -- to today's days and headcount
  select * into b from public.platform_seat_bills where id = p_id and status = 'draft' for update;
  if b.id is null then raise exception 'المطالبة غير موجودة أو اعتُمدت من قبل'; end if;
  perform pg_advisory_xact_lock(hashtext('waad_seat_no'));
  select coalesce(max(substr(no, 9)::int), 0) + 1 into n from public.platform_seat_bills where no like 'SB-' || yr || '-%';
  update public.company_subscriptions set billed_employees = b.employees, monthly_amount = case when b.mode = 'instalments' then monthly_amount + b.month else monthly_amount end, updated_at = now() where company_id = b.for_company;
  if b.mode = 'instalments' then
    update public.sub_instalments set amount = amount + b.month where company_id = b.for_company and contract_start = s.contract_start and paid_on is null and due_on > public.riyadh_today();
    get diagnostics k = row_count;
  end if;
  update public.platform_seat_bills set status = case when b.mode = 'instalments' then 'applied' else 'issued' end, no = 'SB-' || yr || '-' || public.pad_no(n, 4), issued_at = now(), issued_by = auth.uid() where id = p_id;
  return jsonb_build_object('no', 'SB-' || yr || '-' || public.pad_no(n, 4), 'mode', b.mode, 'amount', b.amount, 'month', b.month, 'lines', k);
end $$;
-- paid: the payment is recorded as every other one, and the numbered invoice comes from it
create or replace function public.platform_seat_paid(p_id uuid, p_on date, p_method text, p_ref text, p_again boolean default false) returns void language plpgsql security definer set search_path = public as $$
declare b public.platform_seat_bills; pay uuid;
begin
  perform public.platform_guard(); perform public.platform_need('billing');
  select * into b from public.platform_seat_bills where id = p_id for update;
  if b.id is null or b.status <> 'issued' then raise exception 'المطالبة غير موجودة أو سُددت من قبل'; end if;
  perform public.platform_add_payment(b.for_company, b.amount, p_on, p_method, null, 0, 'زيادة الموظفين ' || b.no, null, p_ref, null, p_again);
  select id into pay from public.platform_payments where company_id = b.for_company and note = 'زيادة الموظفين ' || b.no order by created_at desc limit 1;
  update public.platform_seat_bills set status = 'paid', payment_id = pay, paid_at = now() where id = p_id;
end $$;
create or replace function public.platform_seat_cancel(p_id uuid, p_reason text) returns void language plpgsql security definer set search_path = public as $$
declare b public.platform_seat_bills;
begin
  perform public.platform_guard(); perform public.platform_need('billing');
  if nullif(btrim(p_reason), '') is null then raise exception 'اكتب سبب الإلغاء'; end if;
  select * into b from public.platform_seat_bills where id = p_id for update;
  if b.id is null or b.status not in ('draft', 'issued') then raise exception 'المطالبة غير موجودة أو سُددت من قبل'; end if;
  if b.status = 'issued' then update public.company_subscriptions set billed_employees = b.billed where company_id = b.for_company and billed_employees = b.employees; end if;
  update public.platform_seat_bills set status = 'cancelled', cancel_reason = left(btrim(p_reason), 300), cancelled_at = now(), cancelled_by = auth.uid() where id = p_id;
end $$;

-- the company (owner, admin): asks for more employees, and sees the claims Waad approved
create or replace function public.seat_request(p_company uuid, p_add int, p_body text) returns void language plpgsql security definer set search_path = public as $$
declare n int; mx int;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'لمالك المنشأة أو مديرها فقط' using errcode = '42501'; end if;
  if coalesce(p_add, 0) < 1 or p_add > 100000 then raise exception 'اكتب عدد الموظفين'; end if;
  perform public.support_open(p_company, 'sales', 'زيادة عدد الموظفين: ' || p_add, p_body, '#/settings');
  n := public.sub_employees(p_company) + p_add;
  select coalesce(s.max_employees, pl.max_employees) into mx from public.company_subscriptions s left join public.platform_plans pl on pl.id = s.plan_id where s.company_id = p_company;
  if mx is null or n <= mx then perform public.seat_bill_put(p_company, n, 'request'); end if;   -- above the plan's limit it is a bigger plan, not a claim
end $$;
create or replace function public.my_seat_bills(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'لمالك المنشأة أو مديرها فقط' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('no', b.no, 'status', b.status, 'employees', b.employees, 'more', b.more, 'month', b.month, 'days_left', b.days_left, 'amount', b.amount, 'on', (b.issued_at at time zone 'Asia/Riyadh')::date) order by b.issued_at desc)
    from public.platform_seat_bills b where b.for_company = p_company and b.status in ('issued', 'applied', 'paid')), '[]'::jsonb);
end $$;
do $$ declare f regprocedure; begin
  for f in select oid::regprocedure from pg_proc where pronamespace = 'public'::regnamespace and proname in ('platform_seat_bills', 'platform_seat_approve', 'platform_seat_paid', 'platform_seat_cancel', 'seat_request', 'my_seat_bills') loop
    execute format('revoke all on function %s from public, anon', f); execute format('grant execute on function %s to authenticated', f); end loop; end $$;
notify pgrst, 'reload schema';
