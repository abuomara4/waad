-- 0315: «جزئيا» completed (group A)
--   1. the daily HR run (0297 hr4_daily) is called by the 10-minute notify job; one failing scheduled change, survey or offer step
--      no longer stops the others (each in its own block, failures counted); the same per company for the IT run (0289 it_jobs_run)
--   2. the 9-box: a direct manager's placement is a proposal HR approves, adjusts or rejects (like probation and the salary review);
--      HR's own placement stays final
--   3. the chat mention in the bell says who mentioned me and where (0309 chat_mentions + the sender's name and the conversation)

/* ===================== 1. the daily HR run ===================== */
create or replace function public.hr4_daily() returns jsonb language plpgsql security definer set search_path = public as $$
declare r record; n int := 0; bad int := 0; s int := 0; x int := 0;
begin
  -- each step and each scheduled change in its own block: one failure is counted, never rolls back the rest of the run
  for r in select id from public.job_changes where status = 'scheduled' and effective_on <= public.riyadh_today() order by effective_on, created_at loop
    begin
      perform public.hr4_job_apply(r.id); n := n + 1;
    exception when others then bad := bad + 1;   -- e.g. a change whose position was removed: HR applies it by hand («تطبيق المستحق الآن» shows the reason)
    end;
  end loop;
  begin
    s := coalesce(public.hr4_survey_spawn(null), 0);
  exception when others then bad := bad + 1;
  end;
  begin
    update public.job_offers set status = 'expired' where status = 'sent' and expires_on < public.riyadh_today();
    get diagnostics x = row_count;
  exception when others then bad := bad + 1;
  end;
  return jsonb_build_object('job_changes', n, 'failed', bad, 'surveys', s, 'offers_expired', x);
end $$;
revoke all on function public.hr4_daily() from public, anon, authenticated;

-- 0289 it_jobs_run (now run by the same 10-minute job): one company's failure is counted, the other companies still run
create or replace function public.it_jobs_run() returns jsonb language plpgsql security definer set search_path = public as $$
declare c uuid; e int := 0; x int := 0; bad int := 0; r jsonb;
begin
  for c in select distinct company_id from public.it_tickets where status in ('open','in_progress') and esc_level < 2
           union select distinct company_id from public.it_access where revoked_on is null and expires_on < public.riyadh_today() loop
    begin
      r := public.it_housekeep_co(c); e := e + coalesce((r->>'escalated')::int, 0); x := x + coalesce((r->>'expired')::int, 0);
    exception when others then bad := bad + 1;
    end;
  end loop;
  return jsonb_build_object('escalated', e, 'expired', x, 'failed', bad);
end $$;
revoke all on function public.it_jobs_run() from public, anon, authenticated;

/* ===================== 2. the 9-box: a manager proposes, HR decides ===================== */
create table if not exists public.talent_grid_props (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  period text not null check (period ~ '^\d{4}$'),
  performance int not null check (performance between 1 and 3),
  potential int not null check (potential between 1 and 3),
  note text check (note is null or length(note) <= 500),
  proposed_by uuid default auth.uid(), proposed_at timestamptz not null default now(),
  status text not null default 'pending' check (status in ('pending','approved','adjusted','rejected')),
  final_perf int check (final_perf between 1 and 3), final_pot int check (final_pot between 1 and 3),
  decision_note text check (decision_note is null or length(decision_note) <= 500),
  decided_by uuid, decided_at timestamptz
);
create unique index if not exists talent_grid_props_open on public.talent_grid_props(employee_id, period) where status = 'pending';
create index if not exists talent_grid_props_co on public.talent_grid_props(company_id, status);
create index if not exists talent_grid_props_by on public.talent_grid_props(proposed_by, decided_at);
alter table public.talent_grid_props enable row level security;
revoke all on public.talent_grid_props from anon, authenticated;
grant select on public.talent_grid_props to authenticated;
drop policy if exists tgp_read on public.talent_grid_props;
-- the proposing manager reads his own proposals; HR (and owner/admin) of the branch reads all, never a proposal about himself
create policy tgp_read on public.talent_grid_props for select using (proposed_by = (select auth.uid())
  or (((company_id in (select public.unscoped_cos())) or public.emp_branch_ok(company_id, employee_id))
      and (company_id in (select public.role_cos(array['owner','admin','hr'])))
      and employee_id not in (select public.my_emp_ids())));
drop trigger if exists a0_ro_guard on public.talent_grid_props;
create trigger a0_ro_guard before insert or update or delete on public.talent_grid_props for each row execute function public.ro_guard();
drop trigger if exists audit_talent_grid_props on public.talent_grid_props;
create trigger audit_talent_grid_props after insert or update or delete on public.talent_grid_props for each row execute function public.audit_trigger();

-- HR / owner / admin: final at once; the direct manager: a proposal waiting for HR
create or replace function public.grid_set(p_company uuid, p_emp uuid, p_period text, p_perf int, p_pot int, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company);
begin
  if not exists(select 1 from public.employees where id = p_emp and company_id = p_company) then raise exception 'الموظف غير موجود' using errcode = 'P0002'; end if;
  if coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then
    if not coalesce(public.emp_branch_ok(p_company, p_emp), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
    -- nobody places himself (the same rule as grid_decide and the manager's path)
    if coalesce(p_emp = me, false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
    insert into public.talent_grid(employee_id, company_id, period, performance, potential, note) values (p_emp, p_company, p_period, p_perf, p_pot, nullif(btrim(coalesce(p_note, '')), ''))
      on conflict (employee_id, period) do update set performance = excluded.performance, potential = excluded.potential, note = excluded.note, assessed_by = (select auth.uid()), assessed_at = now();
    -- a manager's proposal for the same year is settled by HR's own placement
    update public.talent_grid_props set status = 'adjusted', final_perf = p_perf, final_pot = p_pot, decided_by = (select auth.uid()), decided_at = now(),
           decision_note = 'حدّدتها الموارد البشرية مباشرة'
     where employee_id = p_emp and period = p_period and status = 'pending';
    return;
  end if;
  if not (me is not null and me <> p_emp and exists(select 1 from public.employees where id = p_emp and manager_id = me)) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  insert into public.talent_grid_props(company_id, employee_id, period, performance, potential, note) values (p_company, p_emp, p_period, p_perf, p_pot, nullif(btrim(coalesce(p_note, '')), ''))
    on conflict (employee_id, period) where status = 'pending'
    do update set performance = excluded.performance, potential = excluded.potential, note = excluded.note, proposed_by = (select auth.uid()), proposed_at = now();
end $$;

-- HR approves (as proposed or adjusted) or rejects; returns the outcome
create or replace function public.grid_decide(p_id uuid, p_ok boolean, p_perf int, p_pot int, p_note text) returns text
language plpgsql security definer set search_path = public as $$
declare r public.talent_grid_props; pf int; pt int; st text;
begin
  select * into r from public.talent_grid_props where id = p_id for update;
  if not found or not coalesce(public.has_role(r.company_id, array['owner','admin','hr']), false) or not coalesce(public.emp_branch_ok(r.company_id, r.employee_id), false)
     or coalesce(r.employee_id = public.my_employee(r.company_id), false) or coalesce(r.proposed_by = (select auth.uid()), false) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status <> 'pending' then raise exception 'بُتّ في هذا الاقتراح من قبل'; end if;
  if coalesce(p_ok, false) then
    pf := coalesce(p_perf, r.performance); pt := coalesce(p_pot, r.potential);
    if pf not between 1 and 3 or pt not between 1 and 3 then raise exception 'الأداء والإمكانات من 1 إلى 3'; end if;
    insert into public.talent_grid(employee_id, company_id, period, performance, potential, note, assessed_by)
    values (r.employee_id, r.company_id, r.period, pf, pt, coalesce(nullif(btrim(coalesce(p_note, '')), ''), r.note), (select auth.uid()))
      on conflict (employee_id, period) do update set performance = excluded.performance, potential = excluded.potential, note = excluded.note, assessed_by = (select auth.uid()), assessed_at = now();
    st := case when pf = r.performance and pt = r.potential then 'approved' else 'adjusted' end;
  else
    st := 'rejected';
  end if;
  update public.talent_grid_props set status = st, final_perf = pf, final_pot = pt, decision_note = nullif(btrim(coalesce(p_note, '')), ''), decided_by = (select auth.uid()), decided_at = now()
   where id = p_id;
  return st;
end $$;
revoke all on function public.grid_set(uuid, uuid, text, int, int, text), public.grid_decide(uuid, boolean, int, int, text) from public, anon;
grant execute on function public.grid_set(uuid, uuid, text, int, int, text), public.grid_decide(uuid, boolean, int, int, text) to authenticated;

/* ===================== 3. chat mentions for the bell: who and where ===================== */
create or replace function public.chat_mentions(p_company uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('channel', p.channel_id, 'post', p.id, 'at', p.at, 'by', p.by_name, 'kind', p.kind, 'name', p.cname) order by p.id desc), '[]') from (
    select p.*, c.kind, c.name cname,
           (select coalesce(e.full_name, split_part(u.email::text, '@', 1)) from auth.users u left join public.members m on m.user_id = u.id and m.company_id = p.company_id
              left join public.employees e on e.id = m.employee_id where u.id = p.user_id) by_name
      from public.chat_posts p join public.chat_channels c on c.id = p.channel_id
     where p.company_id = p_company and public.is_member(p_company) and (select auth.uid()) = any(p.mentions) and p.deleted_at is null
       and p.channel_id in (select public.my_chat_ids())
       and p.id > coalesce((select r.last_id from public.chat_reads r where r.channel_id = p.channel_id and r.user_id = (select auth.uid())), 0) order by p.id desc limit 20) p $$;
revoke all on function public.chat_mentions(uuid) from public, anon;
grant execute on function public.chat_mentions(uuid) to authenticated;

notify pgrst, 'reload schema';
