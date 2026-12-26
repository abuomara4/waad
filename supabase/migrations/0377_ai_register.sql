-- 0377: the register of the AI systems a company uses, inside the risk and compliance centre (#/grc?t=ai)
--   ai_systems        what it is, who answers for it, whom it decides about, where the data goes, how to leave the supplier, the next review
--   ai_answers        Waad's own guiding questions by the six layers and the two that cross them (yes / partly / no / not applicable), with a document
--   ai_system_risks   the risks of the system in the company's own risk register (0207): no second matrix
-- Links go to what exists: suppliers and their assessment (parties, vendor_risk), IT systems (0289), the record of processing (0287), documents.
-- In use only by a decision of the risk or compliance team, never of anybody who is or was its owner, registered it, reported it or
-- changed what it is decided on; when nobody else is left the company's owner decides, and the history says he was alone. A trial starts
-- freely only when the system handles no personal data, sends nothing out of the Kingdom and decides about nobody, and was not refused; otherwise it
-- takes the same decision. A change of what was decided on (its name too) cancels the approval, and the person answerable is told once.
-- ai_history keeps every decision with its reason, every change of owner, every cancellation and review; names are read through ai_log only, so that
-- somebody limited to branches meets none of another branch. An employee reports a tool he uses: it enters as under study.
-- Background: spa.gov.sa/N2762813 (22 Dec 2026, the layers: a technical reference that helps entities), spa.gov.sa/N2633725 (14 Jul 2026, the
-- national framework: a guiding reference for government and private entities).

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
  review_on date, reviewed_on date, review_note text check (length(review_note) <= 2000),
  decision text check (decision in ('approved','rejected')), decided_for text check (decided_for in ('trial','use')), decided_by uuid, decided_at timestamptz, decision_note text check (length(decision_note) <= 2000),
  refused_on date, refused_note text check (length(refused_note) <= 2000),   -- the last refusal, until a new approval
  cancelled_at timestamptz, cancel_told boolean not null default true,       -- the approval fell; the person answerable has not seen it yet
  involved uuid[] not null default '{}',                                     -- whoever is or was its owner, registered or reported it: does not decide on it
  editors uuid[] not null default '{}',                                      -- whoever changed a key answer since the last decision: neither
  decided_alone boolean not null default false,                              -- the company's owner decided though tied, nobody else could
  peer_due boolean not null default false,                                   -- the decider became the owner afterwards: the next review is another person's
  reported_by uuid,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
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
  at timestamptz not null default now(),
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

create table if not exists public.ai_history (
  id bigint generated always as identity primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  system_id uuid not null references public.ai_systems(id) on delete cascade,
  kind text not null check (kind in ('created','reported','approved','rejected','cancelled','owner','review')),
  note text check (length(note) <= 2000),
  alone boolean not null default false, by_uid uuid, by_name text, from_uid uuid, from_name text, to_uid uuid, to_name text,
  at timestamptz not null default clock_timestamp()
);
create index if not exists ai_history_sys on public.ai_history(system_id, id);
create index if not exists ai_history_co on public.ai_history(company_id);

-- who keeps the register: the risk team and the compliance team (owner and admin are in both, 0287)
create or replace function public.ai_cos() returns setof uuid language sql stable security definer set search_path = public as $$
  select public.grc_cos('risk') union select public.grc_cos('compliance') $$;
revoke all on function public.ai_cos() from public, anon;
grant execute on function public.ai_cos() to authenticated;

-- a trial starts without a decision only when each of the three questions was answered «no» and it was never refused
create or replace function public.ai_sensitive(s public.ai_systems) returns boolean language sql immutable set search_path = public as $$
  select not coalesce(s.personal_data = false and s.leaves_ksa = false and s.decides_people = false and s.refused_on is null, false) $$;
revoke all on function public.ai_sensitive(public.ai_systems) from public, anon, authenticated;
create or replace function public.ai_systems_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare td date := public.riyadh_today(); ok boolean; keyed boolean; me uuid := (select auth.uid());
begin
  if not coalesce(public.c23_same(new.company_id, 'parties', new.party_id) and public.c23_same(new.company_id, 'departments', new.department_id)
      and public.c23_same(new.company_id, 'it_systems', new.it_system_id) and public.c23_same(new.company_id, 'pdpl_ropa', new.ropa_id), false) then raise exception 'السجل المرتبط ليس في منشأتك'; end if;
  if new.owner_user is not null and (tg_op = 'INSERT' or new.owner_user is distinct from old.owner_user) and not coalesce(public.member_now(new.company_id, new.owner_user), false) then raise exception 'المسؤول ليس من مستخدمي المنشأة'; end if;
  if new.party_id is not null and exists(select 1 from public.parties p where p.id = new.party_id and p.kind <> 'supplier') then raise exception 'اختر موردا'; end if;
  if new.review_on is not null and (tg_op = 'INSERT' or new.review_on is distinct from old.review_on) and new.review_on > (td + interval '3 years')::date then raise exception 'موعد المراجعة خلال ثلاث سنوات على الأكثر'; end if;
  if new.in_house then new.party_id := null; new.supplier_name := null; end if;
  if new.decides_people is not true then new.decides_on := '{}'; new.human_review := null; end if;
  if new.personal_data is not true then new.ropa_id := null; end if;
  new.name := btrim(new.name); new.updated_at := now();
  if tg_op = 'INSERT' then
    new.no := public.next_doc_no(new.company_id, 'AI'); new.created_by := (select auth.uid());
    new.involved := array_remove(array[new.created_by, new.reported_by, new.owner_user], null);
    if new.status = 'use' then raise exception 'يُسجَّل النظام قيد الدراسة أو التجربة، ثم يُعتمد للاستخدام'; end if;
    if new.status = 'trial' and public.ai_sensitive(new) then raise exception 'تحتاج التجربة قرارا إذا عالج النظام بيانات شخصية أو أخرج بيانات من المملكة أو قرر في شؤون الأشخاص، أو لم تُجب هذه الأسئلة، أو سبق رفضه. سجّله قيد الدراسة'; end if;
    return new;
  end if;
  new.no := old.no; new.company_id := old.company_id; new.created_by := old.created_by; new.reported_by := old.reported_by;
  if new.owner_user is distinct from old.owner_user then new.involved := array(select distinct u from unnest(old.involved || old.owner_user || new.owner_user) u where u is not null); else new.involved := old.involved; end if;
  if new.decided_at is distinct from old.decided_at then new.editors := '{}'; new.peer_due := false; return new; end if;   -- the decision itself (ai_decide)
  keyed := (new.name, new.purpose, new.in_house, new.party_id, new.supplier_name, new.decides_people, new.decides_on, new.human_review, new.personal_data, new.leaves_ksa, new.data_where)
          is distinct from (old.name, old.purpose, old.in_house, old.party_id, old.supplier_name, old.decides_people, old.decides_on, old.human_review, old.personal_data, old.leaves_ksa, old.data_where);
  new.editors := case when keyed and me is not null and not me = any(old.editors) then old.editors || me else old.editors end;
  -- what the decision was taken on has changed, or a stopped system comes back: a new decision
  if old.decision is not null and ((old.status = 'stopped' and new.status <> 'stopped') or keyed) then
    if old.decision = 'approved' and old.status <> 'stopped' then new.cancelled_at := clock_timestamp(); new.cancel_told := false; end if;
    new.decision := null; new.decided_for := null; new.decided_by := null; new.decided_at := null; new.decision_note := null;
  end if;
  ok := coalesce(new.decision = 'approved', false);
  -- the decider answers for it now: the approval stays, the next review is somebody else's
  if not ok or new.owner_user is distinct from new.decided_by then new.peer_due := false; elsif new.owner_user is distinct from old.owner_user then new.peer_due := true; end if;
  if new.status = 'use' and old.status <> 'use' and not (ok and coalesce(new.decided_for = 'use', false)) then raise exception 'لا يبدأ استخدام النظام قبل اعتماده'; end if;
  -- into a trial, or a free trial that is free no longer. A trial whose approval has just fallen goes on, and is shown as such
  if new.status = 'trial' and not ok and public.ai_sensitive(new) and (old.status <> 'trial' or (not public.ai_sensitive(old) and old.decision is distinct from 'approved')) then
    raise exception 'تحتاج التجربة قرارا إذا عالج النظام بيانات شخصية أو أخرج بيانات من المملكة أو قرر في شؤون الأشخاص، أو لم تُجب هذه الأسئلة، أو سبق رفضه. سجّله قيد الدراسة'; end if;
  return new;
end $$;
revoke all on function public.ai_systems_guard() from public, anon, authenticated;
-- the history: written by itself, whatever the way in; read through ai_log only
create or replace function public.ai_history_add() returns trigger language plpgsql security definer set search_path = public as $$
declare me uuid := (select auth.uid()); k text; nt text; o uuid; begin
  if tg_op = 'INSERT' then
    insert into public.ai_history(company_id, system_id, kind, by_uid, by_name) values (new.company_id, new.id, case when new.reported_by is null then 'created' else 'reported' end, me, public.signer_name(new.company_id));
    return null; end if;
  if new.owner_user is distinct from old.owner_user then
    insert into public.ai_history(company_id, system_id, kind, by_uid, by_name, from_uid, from_name, to_uid, to_name)
    values (new.company_id, new.id, 'owner', me, public.signer_name(new.company_id), old.owner_user, public.c23_name(new.company_id, old.owner_user), new.owner_user, public.c23_name(new.company_id, new.owner_user)); end if;
  if new.decided_at is not null and new.decided_at is distinct from old.decided_at then k := new.decision; nt := new.decision_note;
  elsif new.cancelled_at is distinct from old.cancelled_at then k := 'cancelled'; nt := case when new.name is distinct from old.name then old.name || ' ← ' || new.name end; end if;
  if k is not null then insert into public.ai_history(company_id, system_id, kind, note, alone, by_uid, by_name) values (new.company_id, new.id, k, left(nt, 2000), k in ('approved', 'rejected') and new.decided_alone, me, public.signer_name(new.company_id)); end if;
  if (new.reviewed_on, new.review_note) is distinct from (old.reviewed_on, old.review_note) then insert into public.ai_history(company_id, system_id, kind, note, by_uid, by_name) values (new.company_id, new.id, 'review', new.review_note, me, public.signer_name(new.company_id)); end if;
  return null;
end $$;
revoke all on function public.ai_history_add() from public, anon, authenticated;
drop trigger if exists ai_history_add on public.ai_systems;
create trigger ai_history_add after insert or update on public.ai_systems for each row execute function public.ai_history_add();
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
    -- somebody limited to branches: the systems of his people (whoever answers for it, or reported it while nobody does), those that name nobody, and his own
    x := case when t = 'ai_systems' then '(company_id in (select public.unscoped_cos()) or coalesce(owner_user, reported_by) is null or (company_id, coalesce(owner_user, reported_by)) in (select z.company_id, z.user_id from public.scoped_users() z) or (select auth.uid()) in (created_by, reported_by))'
              else '(company_id in (select public.unscoped_cos()) or system_id in (select s.id from public.ai_systems s))' end;
    execute format('drop policy if exists branch_scope on public.%I', t);
    execute format('create policy branch_scope on public.%I as restrictive for all to authenticated using %s with check %s', t, x, x);
  end loop;
  alter table public.ai_history enable row level security; revoke all on public.ai_history from anon, authenticated;
  drop trigger if exists a0_ro_guard on public.ai_history;
  create trigger a0_ro_guard before insert or update or delete on public.ai_history for each row execute function public.ro_guard();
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
-- the systems the caller may see, by branch (the rule branch_scope above, for the functions)
create or replace function public.ai_scoped_docs(p_company uuid) returns setof uuid language sql stable security definer set search_path = public as $$
  select s.id from public.ai_systems s where s.company_id = p_company and (p_company in (select public.unscoped_cos()) or coalesce(s.owner_user, s.reported_by) is null
    or (s.company_id, coalesce(s.owner_user, s.reported_by)) in (select z.company_id, z.user_id from public.scoped_users() z) or (select auth.uid()) in (s.created_by, s.reported_by)) $$;
revoke all on function public.ai_scoped_docs(uuid) from public, anon, authenticated;
create or replace function public.ai_scope_need(p_id uuid) returns public.ai_systems language plpgsql security definer set search_path = public as $$
declare s public.ai_systems;
begin
  select * into s from public.ai_systems where id = p_id for update;
  perform public.c23_need(s.id is not null and s.company_id in (select public.ai_cos()) and s.id in (select public.ai_scoped_docs(s.company_id)));
  return s;
end $$;
revoke all on function public.ai_scope_need(uuid) from public, anon, authenticated;

-- is there anybody of the risk or compliance team, besides the caller, who sees the system and is not among p_not?
create or replace function public.ai_scope_others(s public.ai_systems, p_not uuid[]) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.members m where m.company_id = s.company_id and m.user_id is distinct from (select auth.uid()) and not m.user_id = any(p_not) and public.member_live(m.employee_id, m.role)
    and (m.role in ('owner', 'admin') or coalesce(m.extra_roles && array['owner', 'admin'], false) or exists(select 1 from public.grc_team t where t.company_id = m.company_id and t.user_id = m.user_id and t.area in ('risk', 'compliance')))
    and public.member_sees(m, (select o.employee_id from public.members o where o.company_id = s.company_id and o.user_id = coalesce(s.owner_user, s.reported_by)))) $$;
-- may the caller decide: 'yes', 'alone' (tied, but he owns the company and nobody else can), 'other' (somebody else can), 'none'
create or replace function public.ai_scope_may(s public.ai_systems) returns text language sql stable security definer set search_path = public as $$
  select case when not (select auth.uid()) = any(s.involved || s.editors) then 'yes' when public.ai_scope_others(s, s.involved || s.editors) then 'other'
              when coalesce(public.has_role(s.company_id, array['owner']), false) then 'alone' else 'none' end $$;
revoke all on function public.ai_scope_others(public.ai_systems, uuid[]), public.ai_scope_may(public.ai_systems) from public, anon, authenticated;

create or replace function public.ai_decide(p_id uuid, p_ok boolean, p_note text default null, p_for text default 'use') returns void language plpgsql security definer set search_path = public as $$
declare s public.ai_systems := public.ai_scope_need(p_id); me uuid := (select auth.uid()); ok boolean := coalesce(p_ok, false); may text := public.ai_scope_may(s);
begin
  if s.status = 'stopped' then raise exception 'النظام متوقف، أعده إلى الدراسة أولا'; end if;
  if coalesce(p_for, '') not in ('trial', 'use') then raise exception 'اختر الحالة'; end if;
  if ok and s.decision = 'approved' and (s.decided_for = 'use' or p_for = 'trial') then raise exception 'النظام معتمد'; end if;
  if ok and p_for = 'trial' and s.status = 'use' then raise exception 'النظام مستخدم، فالقرار للاستخدام'; end if;
  if may = 'other' then raise exception 'لا يقرر فيه من سجّله أو أبلغ عنه أو كان مسؤولا عنه أو غيّر إجاباته الأساسية'; end if;
  if may = 'none' then raise exception 'كل من يستطيع القرار مرتبط بهذا النظام. أضف شخصا آخر إلى فريق المخاطر، أو يقرر مالك المنشأة ويُسجّل ذلك'; end if;
  if length(coalesce(p_note, '')) > 2000 then raise exception 'الملاحظة أطول من 2000 حرف'; end if;
  if ok then
    if not coalesce(public.member_now(s.company_id, s.owner_user), false) or length(btrim(coalesce(s.purpose, ''))) = 0 or s.decides_people is null or s.personal_data is null or s.leaves_ksa is null or (s.decides_people and s.human_review is null) then
      raise exception 'أكمل الغرض والمسؤول وأسئلة القرار والبيانات قبل الاعتماد'; end if;
  elsif length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
  update public.ai_systems set decision = case when ok then 'approved' else 'rejected' end, decided_for = case when ok then p_for end, decided_by = me, decided_alone = (may = 'alone'), decided_at = clock_timestamp(), decision_note = nullif(btrim(coalesce(p_note, '')), ''),
    status = case when ok then p_for else 'stopped' end, cancel_told = true, refused_on = case when not ok then public.riyadh_today() end, refused_note = case when not ok then btrim(p_note) end,
    review_on = case when ok and coalesce(review_on <= public.riyadh_today(), true) then (public.riyadh_today() + make_interval(months => review_months))::date else review_on end where id = p_id;
end $$;

-- the review: by the person answerable for the system, or by the register's keepers
create or replace function public.ai_review_done(p_id uuid, p_note text, p_next date default null) returns date language plpgsql security definer set search_path = public as $$
declare s public.ai_systems; nx date;
begin
  select * into s from public.ai_systems where id = p_id for update;
  if not coalesce(s.owner_user = (select auth.uid()) and s.status in ('trial', 'use') and public.is_member(s.company_id), false) then s := public.ai_scope_need(p_id); end if;
  if s.status = 'stopped' then raise exception 'النظام متوقف، أعده إلى الدراسة أولا'; end if;
  if s.peer_due and s.owner_user = (select auth.uid()) and (public.ai_scope_others(s, '{}') or not coalesce(public.has_role(s.company_id, array['owner']), false)) then raise exception 'اعتمدت النظام ثم صرت مسؤولا عنه: يراجعه هذه المرة شخص آخر من فريق المخاطر'; end if;
  if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب نتيجة المراجعة'; end if;
  if length(p_note) > 2000 then raise exception 'الملاحظة أطول من 2000 حرف'; end if;
  nx := coalesce(p_next, (public.riyadh_today() + make_interval(months => s.review_months))::date);
  if nx <= public.riyadh_today() then raise exception 'موعد المراجعة القادمة بعد اليوم'; end if;
  update public.ai_systems set reviewed_on = public.riyadh_today(), review_note = btrim(p_note), review_on = nx, peer_due = false where id = p_id;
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
    insert into public.ai_answers as t (company_id, system_id, q, answer, note, doc_kind, doc_id) values (s.company_id, p_id, x->>'q', x->>'a', left(nullif(btrim(coalesce(x->>'note', '')), ''), 1000), dk, di)
      on conflict (system_id, q) do update set answer = excluded.answer, note = excluded.note, doc_kind = excluded.doc_kind, doc_id = excluded.doc_id, at = now()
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
  if exists(select 1 from public.ai_systems a where a.company_id = p_company and a.reported_by = me and a.decision is null and a.status = 'study' and lower(a.name) = lower(nm)) then raise exception 'أبلغت عن هذه الأداة من قبل وهي قيد الدراسة'; end if;
  if (select count(*) from public.ai_systems a where a.company_id = p_company and a.reported_by = me and a.decision is null and a.status = 'study') >= 20 then raise exception 'لديك 20 أداة قيد الدراسة، انتظر القرار فيها'; end if;
  select e.department_id into dep from public.employees e where e.id = public.my_employee(p_company);
  insert into public.ai_systems(company_id, name, purpose, department_id, personal_data, reported_by)
  values (p_company, nm, btrim(p->>'purpose'), dep, case p->>'personal' when 'yes' then true when 'no' then false end, me) returning no into r;
  return r;
end $$;

-- the caller's own part: the systems he answers for and the tools he reported
create or replace function public.ai_mine(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid := (select auth.uid()); td date := public.riyadh_today();
begin
  perform public.c23_need(public.is_member(p_company));
  return jsonb_build_object(
    'owned', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'no', a.no, 'name', a.name, 'status', a.status, 'review_on', a.review_on, 'due', coalesce(a.review_on <= td, false), 'cancelled', not a.cancel_told, 'peer', a.peer_due) order by a.review_on nulls last)
        from public.ai_systems a where a.company_id = p_company and a.owner_user = me and a.status in ('trial', 'use')), '[]'),
    'reported', coalesce((select jsonb_agg(jsonb_build_object('no', a.no, 'name', a.name, 'status', a.status, 'decision', case when a.decision is null and a.refused_on is not null then 'rejected' else a.decision end, 'note', coalesce(a.decision_note, a.refused_note), 'at', a.created_at) order by a.created_at desc)
        from public.ai_systems a where a.company_id = p_company and a.reported_by = me), '[]'));
end $$;
-- he has seen that the approval of a system he answers for was cancelled: the bell says it once
create or replace function public.ai_cancel_seen(p_company uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.c23_need(public.is_member(p_company));
  update public.ai_systems set cancel_told = true where company_id = p_company and owner_user = (select auth.uid()) and not cancel_told;
end $$;
-- what the register shows beside its rows: the owners who are here no longer, the people a branch-limited officer may choose, and the history.
-- Without p_id only the last decision of each system. A name of another branch is not told
create or replace function public.ai_log(p_company uuid, p_id uuid default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid := (select auth.uid()); un boolean := p_company in (select public.unscoped_cos()); ppl uuid[]; vis uuid[];
begin
  perform public.c23_need(p_company in (select public.grc_cos('read')));
  ppl := array(select z.user_id from public.scoped_users() z where z.company_id = p_company) || me; vis := array(select public.ai_scoped_docs(p_company));
  return jsonb_build_object('may', case when p_id = any(vis) and p_company in (select public.ai_cos()) then (select public.ai_scope_may(s) from public.ai_systems s where s.id = p_id and s.company_id = p_company) end,
    'gone', coalesce((select jsonb_agg(s.id) from public.ai_systems s where s.id = any(vis) and s.owner_user is not null and not public.member_now(p_company, s.owner_user)), '[]'),
    'people', case when not un then to_jsonb(ppl) end,
    'log', coalesce((select jsonb_agg(jsonb_build_object('sys', h.system_id, 'kind', h.kind, 'note', h.note, 'at', h.at, 'alone', h.alone, 'by', case when un or h.by_uid = any(ppl) then h.by_name end,
        'from', case when un or h.from_uid = any(ppl) then h.from_name end, 'to', case when un or h.to_uid = any(ppl) then h.to_name end,
        'hid', not un and (coalesce(h.by_uid <> all(ppl), false) or coalesce(h.from_uid <> all(ppl), false) or coalesce(h.to_uid <> all(ppl), false))) order by h.id desc)
      from (select * from public.ai_history x where p_id is not null and x.system_id = p_id and x.system_id = any(vis)
            union all select * from (select distinct on (y.system_id) y.* from public.ai_history y where p_id is null and y.company_id = p_company and y.system_id = any(vis) and y.kind in ('approved', 'rejected') order by y.system_id, y.id desc) z) h), '[]'));
end $$;
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('ai_decide','ai_review_done','ai_answers_save','ai_risk_link','ai_lookups','ai_tool_report','ai_mine','ai_cancel_seen','ai_log') loop
    execute format('revoke all on function %s from public, anon', f); execute format('grant execute on function %s to authenticated', f); end loop;
end $$;

/* ================= 4. the bell, the report, the change log, whoever leaves ================= */
-- one line for the person answerable when the review is due; the team sees what waits for its decision
select public.c77_patch('grc_bell', '''coi_due'', case when me is not null', '''ai_review'', (select count(*) from public.ai_systems where company_id = p_company and owner_user = (select auth.uid()) and status in (''trial'', ''use'') and review_on <= td and not peer_due),
    ''ai_cancel'', (select count(*) from public.ai_systems where company_id = p_company and owner_user = (select auth.uid()) and not cancel_told and status in (''trial'', ''use'')),
    ''coi_due'', case when me is not null');
select public.c77_patch('grc_bell', 'if p_company in (select public.pol_cos()) then', 'if p_company in (select public.ai_cos()) then
    r := r || jsonb_build_object(''ai_new'', (select count(*) from public.ai_systems where id in (select public.ai_scoped_docs(p_company)) and reported_by is not null and decision is null and status = ''study''),
      ''ai_peer'', (select count(*) from public.ai_systems where id in (select public.ai_scoped_docs(p_company)) and peer_due and status in (''trial'', ''use'') and owner_user is distinct from (select auth.uid())),
      ''ai_lone'', (select count(*) from public.ai_systems where id in (select public.ai_scoped_docs(p_company)) and status in (''trial'', ''use'') and (review_on <= td or not cancel_told) and not coalesce(public.member_now(p_company, owner_user), false)));   -- nobody answers for it: the team is told
  end if;
  if p_company in (select public.pol_cos()) then');
-- counts only; needs attention = the list of the dashboard (airegpure.js AIREG.flags)
create or replace function public.ai_counts(p_company uuid) returns table(used bigint, attention bigint) language sql stable security definer set search_path = public as $$
  select count(*) filter (where s.status = 'use'),
         count(*) filter (where (s.status in ('trial', 'use') and s.peer_due)
                             or (s.status = 'use' and (not coalesce(public.member_now(p_company, s.owner_user), false) or s.decision is distinct from 'approved' or (s.decides_people is true and s.human_review is not true) or (s.personal_data is true and s.ropa_id is null)))
                             or (s.status = 'trial' and s.decision is distinct from 'approved' and public.ai_sensitive(s))
                             or (s.status in ('trial', 'use') and s.review_on <= public.riyadh_today()))
    from public.ai_systems s where s.company_id = p_company $$;
revoke all on function public.ai_counts(uuid) from public, anon, authenticated;
select public.c77_patch('dept_figs', 'select (select count(*) from public.risks where company_id = p_company and status = ''open'') rk,', 'select (select used from public.ai_counts(p_company)) aiu, (select attention from public.ai_counts(p_company)) aia, (select count(*) from public.risks where company_id = p_company and status = ''open'') rk,');
select public.c77_patch('dept_figs', 'if x.rk + x.f', 'if x.aiu + x.aia + x.rk + x.f');
select public.c77_patch('dept_figs', 'public.rpt_k(''التزامات نظامية متابَعة'', ''Obligations tracked'', ''#/compliance'', x.oa)', 'public.rpt_k(''التزامات نظامية متابَعة'', ''Obligations tracked'', ''#/compliance'', x.oa), public.rpt_k(''أنظمة ذكاء اصطناعي قيد الاستخدام'', ''AI systems in use'', ''#/grc?t=ai'', x.aiu)');
select public.c77_patch('dept_figs', 'public.rpt_t(1, ''سياسات فات موعد مراجعتها''', 'public.rpt_t(1, ''أنظمة ذكاء اصطناعي تحتاج متابعة'', ''AI systems needing attention'', ''#/grc?t=ai'', x.aia), public.rpt_t(1, ''سياسات فات موعد مراجعتها''');
select public.c77_patch('area_changes', 'l.entity like ''capa%''', 'l.entity like ''ai\_%'' or l.entity like ''capa%''');
select public.c77_patch('account_uses', '(''grc'', (select count(*) from public.grc_settings g', '(''ai'', (select count(*) from public.ai_systems a where a.company_id = p_company and a.owner_user = p_user and a.status <> ''stopped'')),
    (''grc'', (select count(*) from public.grc_settings g');
notify pgrst, 'reload schema';
