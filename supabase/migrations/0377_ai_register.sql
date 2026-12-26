-- 0377: the register of the AI systems a company uses, inside the risk and compliance centre (#/grc?t=ai)
--   ai_systems        what it is, who answers for it, whom it decides about, where the data goes, how to leave the supplier, the next review
--   ai_answers        Waad's own guiding questions by the six layers and the two that cross them (yes / partly / no / not applicable), with a document
--   ai_system_risks   the risks of the system in the company's own risk register (0207): no second matrix
-- Links go to what exists: suppliers and their assessment (parties, vendor_risk), IT systems (0289), the record of processing (0287), documents.
-- In use only by a decision of the risk or compliance team, never of the person who asked or answers for it; a change of what was decided on
-- opens the decision again. An employee reports a tool he uses: it enters as under study.
-- Background (guidance, not binding): spa.gov.sa/N2762813 (22 Dec 2026, the layers), spa.gov.sa/N2633725 (14 Jul 2026, the four stages).

create or replace function public.c77_patch(p_fn text, p_from text, p_to text) returns void language plpgsql set search_path = public as $$
declare d text; o oid; n int;
begin
  select p.oid into strict o from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = p_fn;
  d := pg_get_functiondef(o);
  if position(p_to in d) > 0 then return; end if;   -- already patched
  n := (length(d) - length(replace(d, p_from, ''))) / length(p_from);
  if n <> 1 then raise exception 'c77_patch: % has the text % times (expected 1): %', p_fn, n, left(p_from, 80); end if;
  execute replace(d, p_from, p_to);
end $$;
revoke all on function public.c77_patch(text, text, text) from public, anon, authenticated;

/* ================= 1. tables ================= */
create table if not exists public.ai_systems (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text,
  name text not null check (length(btrim(name)) between 2 and 200),
  purpose text check (length(purpose) <= 2000),
  in_house boolean not null default false,
  party_id uuid references public.parties(id) on delete set null,          -- its assessment is vendor_risk of the same supplier
  supplier_name text check (length(supplier_name) <= 200),
  department_id uuid references public.departments(id) on delete set null,
  owner_user uuid,
  it_system_id uuid references public.it_systems(id) on delete set null,
  status text not null default 'study' check (status in ('study','trial','use','stopped')),
  used_by text check (length(used_by) <= 500),
  users_count int check (users_count between 0 and 1000000),
  -- null = nobody answered yet
  decides_people boolean, decides_on text[] not null default '{}' check (decides_on <@ array['hiring','pay','discipline','appraisal','termination','customers','other']),
  human_review boolean, personal_data boolean, leaves_ksa boolean,
  ropa_id uuid references public.pdpl_ropa(id) on delete set null,
  data_where text check (length(data_where) <= 300),
  exit_plan text check (length(exit_plan) <= 2000),
  risk_notes text check (length(risk_notes) <= 2000),
  review_months int not null default 12 check (review_months between 1 and 36),
  review_on date, reviewed_on date, reviewed_by_name text, review_note text check (length(review_note) <= 2000),
  decision text check (decision in ('approved','rejected')), decided_by uuid, decided_by_name text, decided_at timestamptz, decision_note text check (length(decision_note) <= 2000),
  reported_by uuid, reported_by_name text,
  created_by uuid default auth.uid(), created_by_name text, created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (company_id, no)
);
create index if not exists ai_systems_party on public.ai_systems(party_id);
create index if not exists ai_systems_dept on public.ai_systems(department_id);
create index if not exists ai_systems_it on public.ai_systems(it_system_id);
create index if not exists ai_systems_ropa on public.ai_systems(ropa_id);
create index if not exists ai_systems_owner on public.ai_systems(owner_user);
create table if not exists public.ai_answers (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  system_id uuid not null references public.ai_systems(id) on delete cascade,
  q text not null check (q ~ '^(infra|data|models|ops|orch|apps|gov|sec)[12]$'),
  answer text not null check (answer in ('yes','partly','no','na')),
  note text check (length(note) <= 1000),
  doc_kind text check (doc_kind in ('policy','company_doc','control')), doc_id uuid, check ((doc_kind is null) = (doc_id is null)),
  by_name text, at timestamptz not null default now(),
  unique (system_id, q)
);
create index if not exists ai_answers_co on public.ai_answers(company_id);
create table if not exists public.ai_system_risks (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  system_id uuid not null references public.ai_systems(id) on delete cascade,
  risk_id uuid not null references public.risks(id) on delete cascade,
  created_at timestamptz not null default now(),
  unique (system_id, risk_id)
);
create index if not exists ai_system_risks_co on public.ai_system_risks(company_id);
create index if not exists ai_system_risks_risk on public.ai_system_risks(risk_id);

-- who keeps the register: the risk team and the compliance team (owner and admin are in both, 0287)
create or replace function public.ai_cos() returns setof uuid language sql stable security definer set search_path = public as $$
  select public.grc_cos('risk') union select public.grc_cos('compliance') $$;
revoke all on function public.ai_cos() from public, anon;
grant execute on function public.ai_cos() to authenticated;

create or replace function public.ai_systems_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.c23_same(new.company_id, 'parties', new.party_id) and public.c23_same(new.company_id, 'departments', new.department_id)
      and public.c23_same(new.company_id, 'it_systems', new.it_system_id) and public.c23_same(new.company_id, 'pdpl_ropa', new.ropa_id), false) then raise exception 'السجل المرتبط ليس في منشأتك'; end if;
  if (tg_op = 'INSERT' or new.owner_user is distinct from old.owner_user) and not coalesce(public.c23_member(new.company_id, new.owner_user), false) then raise exception 'المسؤول ليس من مستخدمي المنشأة'; end if;
  if new.party_id is not null and exists(select 1 from public.parties p where p.id = new.party_id and p.kind <> 'supplier') then raise exception 'اختر موردا'; end if;
  if new.in_house then new.party_id := null; new.supplier_name := null; end if;
  if new.decides_people is not true then new.decides_on := '{}'; new.human_review := null; end if;
  if new.personal_data is not true then new.ropa_id := null; end if;
  new.name := btrim(new.name); new.updated_at := now();
  if tg_op = 'INSERT' then
    new.no := public.next_doc_no(new.company_id, 'AI'); new.created_by := (select auth.uid()); new.created_by_name := public.signer_name(new.company_id);
    if new.status = 'use' then raise exception 'يُسجَّل النظام قيد الدراسة أو التجربة، ثم يُعتمد للاستخدام'; end if;
    return new;
  end if;
  new.no := old.no; new.company_id := old.company_id; new.created_by := old.created_by; new.created_by_name := old.created_by_name; new.reported_by := old.reported_by; new.reported_by_name := old.reported_by_name;
  -- what the decision was taken on has changed, or a stopped system comes back: a new decision
  if old.decision is not null and new.decided_at is not distinct from old.decided_at
     and ((old.status = 'stopped' and new.status <> 'stopped')
       or (new.purpose, new.in_house, new.party_id, new.supplier_name, new.decides_people, new.decides_on, new.human_review, new.personal_data, new.leaves_ksa, new.data_where)
          is distinct from (old.purpose, old.in_house, old.party_id, old.supplier_name, old.decides_people, old.decides_on, old.human_review, old.personal_data, old.leaves_ksa, old.data_where)) then
    new.decision := null; new.decided_by := null; new.decided_by_name := null; new.decided_at := null; new.decision_note := null;
  end if;
  if new.status = 'use' and old.status <> 'use' and new.decision is distinct from 'approved' then raise exception 'لا يبدأ استخدام النظام قبل اعتماده'; end if;
  return new;
end $$;
revoke all on function public.ai_systems_guard() from public, anon, authenticated;
drop trigger if exists ai_systems_guard on public.ai_systems;
create trigger ai_systems_guard before insert or update on public.ai_systems for each row execute function public.ai_systems_guard();

/* ================= 2. rules ================= */
do $$
declare t text; x text;
begin
  foreach t in array array['ai_systems','ai_answers','ai_system_risks'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('drop policy if exists %I on public.%I', t || '_r', t);
    execute format('create policy %I on public.%I for select to authenticated using (company_id in (select public.grc_cos(''read'')))', t || '_r', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('drop trigger if exists a0_ro_guard on public.%I', t);
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
    execute format('drop trigger if exists %I on public.%I', 'audit_' || t, t);
    execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_trigger()', 'audit_' || t, t);
    -- somebody limited to branches: the systems of nobody, of his people, and his own; and what lies behind them
    x := case when t = 'ai_systems' then '(company_id in (select public.unscoped_cos()) or owner_user is null or (company_id, owner_user) in (select z.company_id, z.user_id from public.scoped_users() z) or (select auth.uid()) in (created_by, reported_by))'
              else '(company_id in (select public.unscoped_cos()) or system_id in (select s.id from public.ai_systems s))' end;
    execute format('drop policy if exists branch_scope on public.%I', t);
    execute format('create policy branch_scope on public.%I as restrictive for all to authenticated using %s with check %s', t, x, x);
  end loop;
  x := '(company_id is null or ((select public.aal_ok()) and company_id not in (select public.shut_cos())))';   -- a rule that names the person waits for his second factor (0364)
  drop policy if exists person_open on public.ai_systems;
  execute format('create policy person_open on public.ai_systems as restrictive for all to authenticated using %s with check %s', x, x);
end $$;
drop policy if exists ai_systems_w on public.ai_systems;
create policy ai_systems_w on public.ai_systems for insert to authenticated with check (company_id in (select public.ai_cos()));
drop policy if exists ai_systems_u on public.ai_systems;
create policy ai_systems_u on public.ai_systems for update to authenticated using (company_id in (select public.ai_cos())) with check (company_id in (select public.ai_cos()));
-- the decision, the review and who reported are written by their functions only; a system is stopped, never deleted
grant insert (company_id, name, purpose, in_house, party_id, supplier_name, department_id, owner_user, it_system_id, status, used_by, users_count, decides_people, decides_on, human_review, personal_data, leaves_ksa, ropa_id,
  data_where, exit_plan, risk_notes, review_months, review_on) on public.ai_systems to authenticated;
grant update (name, purpose, in_house, party_id, supplier_name, department_id, owner_user, it_system_id, status, used_by, users_count, decides_people, decides_on, human_review, personal_data, leaves_ksa, ropa_id,
  data_where, exit_plan, risk_notes, review_months, review_on) on public.ai_systems to authenticated;

/* ================= 3. functions ================= */
-- the system, locked, if the caller keeps the register and the system is within his branches; otherwise «not allowed» without saying whether it exists
create or replace function public.ai_scope_need(p_id uuid) returns public.ai_systems language plpgsql security definer set search_path = public as $$
declare s public.ai_systems; me uuid := (select auth.uid());
begin
  select * into s from public.ai_systems where id = p_id for update;
  perform public.c23_need(s.id is not null and s.company_id in (select public.ai_cos())
    and (s.company_id in (select public.unscoped_cos()) or s.owner_user is null or (s.company_id, s.owner_user) in (select z.company_id, z.user_id from public.scoped_users() z) or coalesce(me in (s.created_by, s.reported_by), false)));
  return s;
end $$;
revoke all on function public.ai_scope_need(uuid) from public, anon, authenticated;

create or replace function public.ai_decide(p_id uuid, p_ok boolean, p_note text default null) returns void language plpgsql security definer set search_path = public as $$
declare s public.ai_systems := public.ai_scope_need(p_id); me uuid := (select auth.uid());
begin
  if s.status = 'stopped' then raise exception 'النظام متوقف، أعده إلى الدراسة أولا'; end if;
  if s.decision = 'approved' and p_ok then raise exception 'النظام معتمد'; end if;
  if coalesce(me in (s.owner_user, s.created_by, s.reported_by), false) and not coalesce(public.sole_owner_ok(s.company_id, array['owner','admin']), false) then raise exception 'يعتمده غير من سجّله ومن يتولى مسؤوليته'; end if;
  if length(coalesce(p_note, '')) > 2000 then raise exception 'الملاحظة أطول من 2000 حرف'; end if;
  if coalesce(p_ok, false) then
    if s.owner_user is null or length(btrim(coalesce(s.purpose, ''))) = 0 or s.decides_people is null or s.personal_data is null or s.leaves_ksa is null or (s.decides_people and s.human_review is null) then
      raise exception 'أكمل الغرض والمسؤول وأسئلة القرار والبيانات قبل الاعتماد'; end if;
  elsif length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
  update public.ai_systems set decision = case when coalesce(p_ok, false) then 'approved' else 'rejected' end, decided_by = me, decided_by_name = public.signer_name(s.company_id), decided_at = clock_timestamp(), decision_note = nullif(btrim(coalesce(p_note, '')), ''),
    status = case when coalesce(p_ok, false) then 'use' else 'stopped' end,
    review_on = case when coalesce(p_ok, false) and coalesce(review_on <= public.riyadh_today(), true) then (public.riyadh_today() + make_interval(months => review_months))::date else review_on end where id = p_id;
end $$;

-- the review: by the person answerable for the system, or by the register's keepers
create or replace function public.ai_review_done(p_id uuid, p_note text, p_next date default null) returns date language plpgsql security definer set search_path = public as $$
declare s public.ai_systems; nx date;
begin
  select * into s from public.ai_systems where id = p_id for update;
  if not coalesce(s.owner_user = (select auth.uid()) and public.is_member(s.company_id), false) then s := public.ai_scope_need(p_id); end if;
  if s.status = 'stopped' then raise exception 'النظام متوقف، أعده إلى الدراسة أولا'; end if;
  if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب نتيجة المراجعة'; end if;
  if length(p_note) > 2000 then raise exception 'الملاحظة أطول من 2000 حرف'; end if;
  nx := coalesce(p_next, (public.riyadh_today() + make_interval(months => s.review_months))::date);
  if nx <= public.riyadh_today() then raise exception 'موعد المراجعة القادمة بعد اليوم'; end if;
  update public.ai_systems set reviewed_on = public.riyadh_today(), reviewed_by_name = public.signer_name(s.company_id), review_note = btrim(p_note), review_on = nx where id = p_id;
  return nx;
end $$;

-- p = [{"q": question, "a": answer or "" to clear, "note": …, "dk": document kind, "di": document}]
create or replace function public.ai_answers_save(p_id uuid, p jsonb) returns void language plpgsql security definer set search_path = public as $$
declare s public.ai_systems := public.ai_scope_need(p_id); x jsonb; dk text; di uuid;
begin
  if coalesce(jsonb_typeof(p), '') <> 'array' or jsonb_array_length(p) > 16 then raise exception 'الإجابات غير صحيحة'; end if;
  for x in select v from jsonb_array_elements(p) v loop
    if coalesce(x->>'q', '') !~ '^(infra|data|models|ops|orch|apps|gov|sec)[12]$' or coalesce(x->>'a', '') not in ('', 'yes', 'partly', 'no', 'na') then raise exception 'الإجابات غير صحيحة'; end if;
    if coalesce(x->>'a', '') = '' then delete from public.ai_answers where system_id = p_id and q = x->>'q'; continue; end if;
    dk := nullif(x->>'dk', ''); di := nullif(x->>'di', '')::uuid;
    if dk is null or di is null then dk := null; di := null;
    elsif dk not in ('policy', 'company_doc', 'control') or not coalesce(public.c23_same(s.company_id, case dk when 'policy' then 'policies' when 'company_doc' then 'company_documents' else 'grc_controls' end, di), false) then raise exception 'السجل المرتبط ليس في منشأتك'; end if;
    insert into public.ai_answers as t (company_id, system_id, q, answer, note, doc_kind, doc_id, by_name) values (s.company_id, p_id, x->>'q', x->>'a', left(nullif(btrim(coalesce(x->>'note', '')), ''), 1000), dk, di, public.signer_name(s.company_id))
      on conflict (system_id, q) do update set answer = excluded.answer, note = excluded.note, doc_kind = excluded.doc_kind, doc_id = excluded.doc_id, by_name = excluded.by_name, at = now()
      where (t.answer, t.note, t.doc_kind, t.doc_id) is distinct from (excluded.answer, excluded.note, excluded.doc_kind, excluded.doc_id);
  end loop;
end $$;

create or replace function public.ai_risk_link(p_id uuid, p_risk uuid, p_on boolean) returns void language plpgsql security definer set search_path = public as $$
declare s public.ai_systems := public.ai_scope_need(p_id);
begin
  if p_risk is null or not coalesce(public.c23_same(s.company_id, 'risks', p_risk), false) then raise exception 'السجل المرتبط ليس في منشأتك'; end if;
  if coalesce(p_on, false) then insert into public.ai_system_risks(company_id, system_id, risk_id) values (s.company_id, p_id, p_risk) on conflict (system_id, risk_id) do nothing;
  else delete from public.ai_system_risks where system_id = p_id and risk_id = p_risk; end if;
end $$;

-- the names the form offers: the compliance team reads neither the suppliers nor the IT register. Names only
create or replace function public.ai_lookups(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.c23_need(p_company in (select public.grc_cos('read')));
  return jsonb_build_object(
    'suppliers', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name) order by p.name) from public.parties p where p.company_id = p_company and p.kind = 'supplier'
        and (p.active is not false or exists(select 1 from public.ai_systems a where a.party_id = p.id))), '[]'),
    'systems', coalesce((select jsonb_agg(jsonb_build_object('id', y.id, 'name', y.name) order by y.name) from public.it_systems y where y.company_id = p_company
        and (y.active or exists(select 1 from public.ai_systems a where a.it_system_id = y.id))), '[]'));
end $$;

-- «أستخدم أداة ذكاء اصطناعي»: anybody in the company; it enters as under study and waits for the team
create or replace function public.ai_tool_report(p_company uuid, p jsonb) returns text language plpgsql security definer set search_path = public as $$
declare me uuid := (select auth.uid()); nm text := btrim(coalesce(p->>'name', '')); r text; dep uuid;
begin
  perform public.c23_need(public.is_member(p_company));
  if length(nm) not between 2 and 200 then raise exception 'اكتب اسم الأداة'; end if;
  if length(btrim(coalesce(p->>'purpose', ''))) < 3 then raise exception 'اكتب فيم تستخدمها'; end if;
  if length(p->>'purpose') > 2000 then raise exception 'الملاحظة أطول من 2000 حرف'; end if;
  perform pg_advisory_xact_lock(hashtext('ai_report:' || me::text));
  if exists(select 1 from public.ai_systems a where a.company_id = p_company and a.reported_by = me and a.decision is null and lower(a.name) = lower(nm)) then raise exception 'أبلغت عن هذه الأداة من قبل وهي قيد الدراسة'; end if;
  if (select count(*) from public.ai_systems a where a.company_id = p_company and a.reported_by = me and a.decision is null) >= 20 then raise exception 'لديك 20 أداة قيد الدراسة، انتظر القرار فيها'; end if;
  select e.department_id into dep from public.employees e where e.id = public.my_employee(p_company);
  insert into public.ai_systems(company_id, name, purpose, department_id, personal_data, reported_by, reported_by_name)
  values (p_company, nm, btrim(p->>'purpose'), dep, case p->>'personal' when 'yes' then true when 'no' then false end, me, public.signer_name(p_company)) returning no into r;
  return r;
end $$;

-- the caller's own part: the systems he answers for and the tools he reported
create or replace function public.ai_mine(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid := (select auth.uid()); td date := public.riyadh_today();
begin
  perform public.c23_need(public.is_member(p_company));
  return jsonb_build_object(
    'owned', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'no', a.no, 'name', a.name, 'status', a.status, 'review_on', a.review_on, 'due', coalesce(a.review_on <= td, false)) order by a.review_on nulls last)
        from public.ai_systems a where a.company_id = p_company and a.owner_user = me and a.status in ('trial', 'use')), '[]'),
    'reported', coalesce((select jsonb_agg(jsonb_build_object('no', a.no, 'name', a.name, 'status', a.status, 'decision', a.decision, 'note', a.decision_note, 'at', a.created_at) order by a.created_at desc)
        from public.ai_systems a where a.company_id = p_company and a.reported_by = me), '[]'));
end $$;
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('ai_decide','ai_review_done','ai_answers_save','ai_risk_link','ai_lookups','ai_tool_report','ai_mine') loop
    execute format('revoke all on function %s from public, anon', f); execute format('grant execute on function %s to authenticated', f); end loop;
end $$;

/* ================= 4. the bell, the report, the change log, whoever leaves ================= */
-- one line for the person answerable when the review is due; the team sees what waits for its decision
select public.c77_patch('grc_bell', '''coi_due'', case when me is not null', '''ai_review'', (select count(*) from public.ai_systems where company_id = p_company and owner_user = (select auth.uid()) and status in (''trial'', ''use'') and review_on <= td),
    ''coi_due'', case when me is not null');
select public.c77_patch('grc_bell', 'if p_company in (select public.pol_cos()) then', 'if p_company in (select public.ai_cos()) then
    r := r || jsonb_build_object(''ai_new'', (select count(*) from public.ai_systems where company_id = p_company and reported_by is not null and decision is null and status in (''study'', ''trial'')
      and (p_company in (select public.unscoped_cos()) or owner_user is null or (company_id, owner_user) in (select z.company_id, z.user_id from public.scoped_users() z))));
  end if;
  if p_company in (select public.pol_cos()) then');
-- counts only; needs attention = the list of the dashboard (airegpure.js AIREG.flags)
create or replace function public.ai_counts(p_company uuid) returns table(used bigint, attention bigint) language sql stable security definer set search_path = public as $$
  select count(*) filter (where s.status = 'use'),
         count(*) filter (where (s.status = 'use' and (s.owner_user is null or s.decision is distinct from 'approved' or (s.decides_people is true and s.human_review is not true) or (s.personal_data is true and s.ropa_id is null)))
                             or (s.status in ('trial', 'use') and s.review_on <= public.riyadh_today()))
    from public.ai_systems s where s.company_id = p_company $$;
revoke all on function public.ai_counts(uuid) from public, anon, authenticated;
select public.c77_patch('dept_figs', 'select (select count(*) from public.risks where company_id = p_company and status = ''open'') rk,', 'select (select used from public.ai_counts(p_company)) aiu, (select attention from public.ai_counts(p_company)) aia, (select count(*) from public.risks where company_id = p_company and status = ''open'') rk,');
select public.c77_patch('dept_figs', 'if x.rk + x.f', 'if x.aiu + x.aia + x.rk + x.f');
select public.c77_patch('dept_figs', 'public.rpt_k(''التزامات نظامية متابَعة'', ''Obligations tracked'', ''#/compliance'', x.oa)', 'public.rpt_k(''التزامات نظامية متابَعة'', ''Obligations tracked'', ''#/compliance'', x.oa), public.rpt_k(''أنظمة ذكاء اصطناعي مستخدمة'', ''AI systems in use'', ''#/grc?t=ai'', x.aiu)');
select public.c77_patch('dept_figs', 'public.rpt_t(1, ''سياسات فات موعد مراجعتها''', 'public.rpt_t(1, ''أنظمة ذكاء اصطناعي تحتاج متابعة'', ''AI systems needing attention'', ''#/grc?t=ai'', x.aia), public.rpt_t(1, ''سياسات فات موعد مراجعتها''');
select public.c77_patch('area_changes', 'l.entity like ''capa%''', 'l.entity like ''ai\_%'' or l.entity like ''capa%''');
select public.c77_patch('account_uses', '(''grc'', (select count(*) from public.grc_settings g', '(''ai'', (select count(*) from public.ai_systems a where a.company_id = p_company and a.owner_user = p_user and a.status <> ''stopped'')),
    (''grc'', (select count(*) from public.grc_settings g');
notify pgrst, 'reload schema';
