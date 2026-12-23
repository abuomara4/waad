-- 0335 — governance, risk, audit and IT capabilities from the «غير موجودة» list (owner, 2026-12-23), chunk c23:
--  1. balanced scorecard: strategic objectives per perspective, cause→effect links (the strategy map), library KPIs tied to an objective
--  2. the quarterly strategic performance review: a snapshot of objectives, KPIs, KRIs, risks, losses and digital work; issued (locked,
--     SHA-256), read by the board secretariat, which may put it on a meeting's agenda (governance data stays with gov_cos, 0307)
--  3. operational loss events tied to the risk register (gross, recovered, net, near misses, the source incident)
--  4. the supplier uploads its certificates through the questionnaire link (vendor_q, 0307); accepted files become vendor certificates
--  5. control self-assessment campaigns: each control owner confirms and attaches evidence; compliance reviews (never the owner himself)
--  6. CAPA kind (corrective / preventive) and the sources «internal nonconformity» and «management review» (the register is 0307 capa)
--  7. the quality management review: inputs read from Waad, decisions that become actions, approval by another person locks it
--  8. the internal audit charter (versions, approved outside the audit team), yearly independence declarations, a quality review after
--     each engagement by someone who did not prepare its papers, and the auditee's feedback
--  9. IT releases: changes grouped in a release with a maintenance window, approval by another person, a notice to staff in the bell
-- 10. IT cost charge-back to departments (licences and devices held + the shared remainder by headcount), approved by finance
-- 11. digital transformation initiatives; the inventory of paper / manual processes and the share already electronic
-- 12. no-code automation rules: «when X happens (amount ≥ N) → notify roles / a task for a person», shown in the app's bell
-- 13. Waad usage per department (members, active, actions by module, never signed in; names for the owner and admins only)
-- Already there (not rebuilt): whistle-blower attachments (0307 wb_attach / wb_files), the CAPA register (0307 capa), the questionnaire
-- link (0307 vendor_q), IT cost shown back per department (0289 it_spend by_dept). Built by another wave (0327, not here): board
-- independence reviews, attendance, notices, board pay, shareholder invitations, the board annual report, insiders, strategy initiatives.

/* ===================== 0. helpers ===================== */
create or replace function public.c23_patch(p_fn regprocedure, p_pairs text[]) returns void language plpgsql as $$
declare d text := pg_get_functiondef(p_fn); i int := 1;
begin
  while i < coalesce(array_length(p_pairs, 1), 0) loop
    if position(p_pairs[i + 1] in d) > 0 then i := i + 2; continue; end if;   -- already applied (re-run safe)
    if position(p_pairs[i] in d) = 0 then raise exception 'c23_patch: anchor not found in %: %', p_fn, left(p_pairs[i], 80); end if;
    d := replace(d, p_pairs[i], p_pairs[i + 1]); i := i + 2;
  end loop;
  execute d;
end $$;
-- the same company: a referenced row of p_table belongs to p_company (or the reference is empty)
create or replace function public.c23_same(p_company uuid, p_table text, p_id uuid) returns boolean language plpgsql stable security definer set search_path = public as $$
declare ok boolean;
begin
  if p_id is null then return true; end if;
  execute format('select exists(select 1 from public.%I where id = $1 and company_id = $2)', p_table) into ok using p_id, p_company;
  return coalesce(ok, false);
end $$;
create or replace function public.c23_member(p_company uuid, p_user uuid) returns boolean language sql stable security definer set search_path = public as $$
  select p_user is null or exists(select 1 from public.members m where m.company_id = p_company and m.user_id = p_user)
$$;
revoke all on function public.c23_same(uuid, text, uuid), public.c23_member(uuid, uuid) from public, anon, authenticated;
create or replace function public.c23_need(p_ok boolean) returns void language plpgsql immutable as $$
begin
  if not coalesce(p_ok, false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
end $$;
revoke all on function public.c23_need(boolean) from public, anon, authenticated;
create or replace function public.c23_name(p_company uuid, p_user uuid) returns text language sql stable security definer set search_path = public as $$
  select coalesce(e.full_name, u.email::text) from public.members m join auth.users u on u.id = m.user_id left join public.employees e on e.id = m.employee_id
   where m.company_id = p_company and m.user_id = p_user
$$;
revoke all on function public.c23_name(uuid, uuid) from public, anon, authenticated;

-- a file kept in a row (here: no size column for files_quota_guard 0270): the same two limits, the shared database and the company's space
create or replace function public.c23_room(p_company uuid, p_add bigint) returns void language plpgsql security definer set search_path = public as $$
declare q int; lim int;
begin
  select db_limit_mb into lim from public.platform_settings limit 1;
  if pg_database_size(current_database()) + p_add > coalesce(lim, 500)::bigint * 1048576 * 92 / 100 then
    raise exception 'مساحة النظام ممتلئة مؤقتا ولا تُقبل ملفات جديدة الآن. تواصل مع وعد' using errcode = '53100'; end if;
  select max_file_mb into q from public.company_subscriptions where company_id = p_company;
  if q is not null and public.company_files_bytes(p_company) + p_add > q::bigint * 1048576 then
    raise exception 'وصلت منشأتك إلى حد مساحة الملفات (% ميجابايت). احذف ملفات لا تحتاجها أو تواصل مع وعد', q; end if;
end $$;
revoke all on function public.c23_room(uuid, bigint) from public, anon, authenticated;

/* ===================== 1. balanced scorecard and the strategy map ===================== */
create table public.bsc_objectives (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  perspective text not null check (perspective in ('financial','customer','process','learning')),
  code text check (length(code) <= 20),
  title text not null check (length(btrim(title)) between 3 and 200),
  description text check (length(description) <= 2000),
  owner_user uuid,
  sort int not null default 1 check (sort between 1 and 99),
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create index bsc_objectives_co on public.bsc_objectives(company_id, perspective);
-- cause → effect (the arrows of the strategy map); switched off, never deleted
create table public.bsc_links (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  from_obj uuid not null references public.bsc_objectives(id) on delete cascade,
  to_obj uuid not null references public.bsc_objectives(id) on delete cascade,
  active boolean not null default true,
  unique (from_obj, to_obj), check (from_obj <> to_obj)
);
create index bsc_links_co on public.bsc_links(company_id);
create index bsc_links_to on public.bsc_links(to_obj);
alter table public.kpi_lib add column if not exists bsc_obj uuid references public.bsc_objectives(id) on delete set null;
create index if not exists kpi_lib_bsc on public.kpi_lib(bsc_obj);

create or replace function public.bsc_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_table_name = 'bsc_objectives' then
    if not public.c23_member(new.company_id, new.owner_user) then raise exception 'المسؤول ليس عضوا في المنشأة'; end if;
  elsif tg_table_name = 'bsc_links' then
    if not (public.c23_same(new.company_id, 'bsc_objectives', new.from_obj) and public.c23_same(new.company_id, 'bsc_objectives', new.to_obj)) then raise exception 'السجل المرتبط ليس في منشأتك'; end if;
  elsif new.bsc_obj is not null and not public.c23_same(new.company_id, 'bsc_objectives', new.bsc_obj) then raise exception 'السجل المرتبط ليس في منشأتك';
  end if;
  return new;
end $$;
create trigger bsc_guard before insert or update on public.bsc_objectives for each row execute function public.bsc_guard();
create trigger bsc_guard before insert or update on public.bsc_links for each row execute function public.bsc_guard();
create trigger bsc_guard before insert or update of bsc_obj on public.kpi_lib for each row execute function public.bsc_guard();

-- the scorecard: each objective's KPIs (met = at or beyond the target in the KPI's own direction); objective score = share of its
-- KPIs met; a perspective's score = the average of its objectives that have a reading. Internal (no permission test): bsc_view checks.
create or replace function public.bsc_data(p_company uuid) returns jsonb language sql stable security definer set search_path = public as $$
  with k as (select l.*, case when l.last_value is null then null when l.direction = 'below' then l.last_value <= l.target else l.last_value >= l.target end met
               from public.kpi_lib l where l.company_id = p_company and l.active and l.bsc_obj is not null),
       o as (select b.*, (select round(100.0 * count(*) filter (where k.met) / nullif(count(k.met), 0)) from k where k.bsc_obj = b.id) score,
                    coalesce((select jsonb_agg(jsonb_build_object('id', k.id, 'name', k.name, 'value', k.last_value, 'target', k.target, 'direction', k.direction, 'unit', k.unit, 'met', k.met) order by k.name) from k where k.bsc_obj = b.id), '[]') kpis
               from public.bsc_objectives b where b.company_id = p_company and b.active)
  select jsonb_build_object(
    'objectives', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'perspective', o.perspective, 'code', o.code, 'title', o.title, 'owner', public.c23_name(p_company, o.owner_user), 'score', o.score, 'kpis', o.kpis) order by o.perspective, o.sort, o.title) from o), '[]'),
    'links', coalesce((select jsonb_agg(jsonb_build_object('from', l.from_obj, 'to', l.to_obj)) from public.bsc_links l where l.company_id = p_company and l.active
                         and l.from_obj in (select id from o) and l.to_obj in (select id from o)), '[]'),
    'perspectives', coalesce((select jsonb_object_agg(perspective, s) from (select perspective, round(avg(score)) s from o group by perspective) x), '{}'))
$$;
revoke all on function public.bsc_data(uuid) from public, anon, authenticated;
create or replace function public.bsc_view(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.c23_need(p_company in (select public.role_cos(array['owner','admin'])));
  return public.bsc_data(p_company);
end $$;
create or replace function public.bsc_link_set(p_from uuid, p_to uuid, p_on boolean) returns void language plpgsql security definer set search_path = public as $$
declare c uuid := (select company_id from public.bsc_objectives where id = p_from);
begin
  perform public.c23_need(c in (select public.role_cos(array['owner','admin'])));
  if p_from = p_to then raise exception 'اختر هدفين مختلفين'; end if;
  insert into public.bsc_links(company_id, from_obj, to_obj, active) values (c, p_from, p_to, coalesce(p_on, true))
  on conflict (from_obj, to_obj) do update set active = excluded.active;
end $$;

/* ===================== 2. the quarterly strategic review ===================== */
create table public.strat_reviews (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  year int not null check (year between 2000 and 2100), quarter int not null check (quarter between 1 and 4),
  summary text check (length(summary) <= 8000), asks text check (length(asks) <= 4000),
  snapshot jsonb not null default '{}', status text not null default 'draft' check (status in ('draft','issued')),
  issued_at timestamptz, issued_by_name text, hash text, meeting_id uuid references public.gov_meetings(id) on delete set null,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  unique (company_id, year, quarter)
);
create index strat_reviews_meeting on public.strat_reviews(meeting_id);

/* ===================== 3. operational loss events ===================== */
create table public.loss_events (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text, title text not null check (length(btrim(title)) between 3 and 200),
  category text not null default 'process' check (category in ('internal_fraud','external_fraud','employment','clients','assets','systems','process')),
  occurred_on date not null, discovered_on date not null default public.riyadh_today(), check (discovered_on >= occurred_on),
  department_id uuid references public.departments(id) on delete set null, branch_id uuid references public.branches(id) on delete set null,
  risk_id uuid references public.risks(id) on delete set null,
  source_kind text check (source_kind in ('safety','security','it_security','pdpl','it_major')), source_id uuid,
  near_miss boolean not null default false,
  gross_loss numeric(14,2) not null default 0 check (gross_loss >= 0), recovered numeric(14,2) not null default 0 check (recovered >= 0), check (recovered <= gross_loss),
  description text check (length(description) <= 4000), root_cause text check (length(root_cause) <= 4000), actions text check (length(actions) <= 4000),
  status text not null default 'open' check (status in ('open','investigating','closed')), closed_on date,
  created_by uuid default auth.uid(), created_by_name text, created_at timestamptz not null default now(),
  unique (company_id, no), check (not near_miss or gross_loss = 0), check ((source_kind is null) = (source_id is null))
);
create index loss_events_co on public.loss_events(company_id, occurred_on);
create index loss_events_risk on public.loss_events(risk_id);
create index loss_events_dept on public.loss_events(department_id);
create index loss_events_branch on public.loss_events(branch_id);
create or replace function public.loss_src_table(p_kind text) returns text language sql immutable as $$
  select case p_kind when 'safety' then 'safety_incidents' when 'security' then 'sec_incidents' when 'it_security' then 'it_sec_incidents' when 'pdpl' then 'pdpl_breaches' when 'it_major' then 'it_majors' end
$$;
revoke all on function public.loss_src_table(text) from public, anon, authenticated;
create or replace function public.loss_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not (public.c23_same(new.company_id, 'departments', new.department_id) and public.c23_same(new.company_id, 'branches', new.branch_id) and public.c23_same(new.company_id, 'risks', new.risk_id)
          and (new.source_id is null or public.c23_same(new.company_id, public.loss_src_table(new.source_kind), new.source_id))) then raise exception 'السجل المرتبط ليس في منشأتك'; end if;
  if tg_op = 'INSERT' then new.no := public.next_doc_no(new.company_id, 'LE'); new.created_by := (select auth.uid()); new.created_by_name := public.signer_name(new.company_id);
  else new.no := old.no; new.created_by := old.created_by; new.created_by_name := old.created_by_name;
    if old.status = 'closed' and new.status = 'closed' then raise exception 'الحدث مغلق، أعد فتحه أولا'; end if; end if;
  if new.status = 'closed' then
    if length(btrim(coalesce(new.root_cause, ''))) < 5 then raise exception 'اكتب السبب الجذري قبل الإغلاق'; end if;
    new.closed_on := coalesce(new.closed_on, public.riyadh_today());
  else new.closed_on := null; end if;
  return new;
end $$;
create trigger loss_guard before insert or update on public.loss_events for each row execute function public.loss_guard();
-- the incidents already recorded elsewhere, to link a loss to its source (last 400 days, not linked yet)
create or replace function public.loss_sources(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare r jsonb := '[]'; k text; x record;
begin
  perform public.c23_need(p_company in (select public.grc_cos('risk')));
  foreach k in array array['safety','security','it_security','pdpl','it_major'] loop
    for x in execute format('select t.id, left(coalesce(to_jsonb(t)->>''no'', '''') || '' '' || coalesce(to_jsonb(t)->>''title'', to_jsonb(t)->>''description'', ''''), 140) lbl, left(coalesce(to_jsonb(t)->>''created_at'', to_jsonb(t)->>''started_at'', ''''), 10) d
        from public.%I t where t.company_id = $1 and coalesce(to_jsonb(t)->>''created_at'', to_jsonb(t)->>''started_at'', ''9999'') >= $2
         and not exists(select 1 from public.loss_events l where l.source_id = t.id) order by 3 desc limit 100', public.loss_src_table(k)) using p_company, (public.riyadh_today() - 400)::text loop
      r := r || jsonb_build_object('kind', k, 'id', x.id, 'label', btrim(x.lbl), 'on', x.d);
    end loop;
  end loop;
  return r;
end $$;
-- the losses of a period: by category, by risk (with its rating), by month; risks rated unlikely that still lost money
create or replace function public.loss_report(p_company uuid, p_from date, p_to date) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.c23_need(p_company in (select public.grc_cos('read')));
  return (with e as (select * from public.loss_events where company_id = p_company and occurred_on between p_from and p_to)
    select jsonb_build_object(
      'events', (select count(*) from e), 'near_miss', (select count(*) from e where near_miss), 'open', (select count(*) from e where status <> 'closed'),
      'gross', coalesce((select sum(gross_loss) from e), 0), 'recovered', coalesce((select sum(recovered) from e), 0), 'net', coalesce((select sum(gross_loss - recovered) from e), 0),
      'by_category', coalesce((select jsonb_agg(jsonb_build_object('k', category, 'n', n, 'net', net) order by net desc) from (select category, count(*) n, sum(gross_loss - recovered) net from e group by 1) x), '[]'),
      'by_month', coalesce((select jsonb_agg(jsonb_build_object('m', m, 'net', net, 'n', n) order by m) from (select to_char(occurred_on, 'YYYY-MM') m, sum(gross_loss - recovered) net, count(*) n from e group by 1) x), '[]'),
      'by_risk', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'title', r.title, 'likelihood', r.likelihood, 'impact', r.impact, 'n', x.n, 'net', x.net, 'review', r.likelihood <= 2 and x.n >= 2) order by x.net desc)
          from (select risk_id, count(*) n, sum(gross_loss - recovered) net from e where risk_id is not null group by 1) x join public.risks r on r.id = x.risk_id), '[]'),
      'unlinked', (select count(*) from e where risk_id is null and not near_miss)));
end $$;

/* ===================== 4. supplier certificates through the questionnaire link ===================== */
create table public.vendor_q_files (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  vq_id uuid not null references public.vendor_q(id) on delete cascade,
  kind text not null check (kind in ('iso27001','iso9001','insurance','cr','zakat','gosi','saudization','license','other')),
  ref text check (length(ref) <= 100), issued_on date, expires_on date, check (expires_on is null or issued_on is null or expires_on >= issued_on),
  name text not null check (length(name) between 1 and 200), mime text not null, data text not null check (length(data) <= 4300000),
  status text not null default 'pending' check (status in ('pending','accepted','rejected')), cert_id uuid references public.vendor_certs(id) on delete set null,
  decided_by_name text, on_date date not null default public.riyadh_today()
);
create index vendor_q_files_vq on public.vendor_q_files(vq_id);
create index vendor_q_files_co on public.vendor_q_files(company_id);
create index vendor_q_files_cert on public.vendor_q_files(cert_id);
-- the supplier, by the link (no sign-in): PDF or picture, 3 MB, ten files a questionnaire, while the link is open
create or replace function public.vendor_q_upload(p_token text, p jsonb) returns void language plpgsql security definer set search_path = public as $$
declare q public.vendor_q; d text := p->>'data';
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then raise exception 'الرابط غير صالح'; end if;
  select * into q from public.vendor_q where token_hash = encode(sha256(convert_to(p_token, 'UTF8')), 'hex') and expires_at > now();
  if not found then raise exception 'الرابط غير صالح أو انتهت مدته'; end if;
  if q.status not in ('sent','returned') then raise exception 'أُرسلت الإجابات من قبل'; end if;
  if coalesce(p->>'mime', '') not in ('application/pdf','image/jpeg','image/png','image/webp') then raise exception 'المرفق ملف PDF أو صورة'; end if;
  if d is null or length(d) < 20 or d !~ '^[A-Za-z0-9+/=]+$' then raise exception 'الملف غير صحيح'; end if;
  if length(d) > 4200000 then raise exception 'الملف أكبر من 3 ميجابايت'; end if;
  if (select count(*) from public.vendor_q_files where vq_id = q.id) >= 10 then raise exception 'عشرة ملفات على الأكثر'; end if;
  perform public.c23_room(q.company_id, length(d)::bigint * 3 / 4);
  insert into public.vendor_q_files(company_id, vq_id, kind, ref, issued_on, expires_on, name, mime, data)
  values (q.company_id, q.id, coalesce(nullif(p->>'kind', ''), 'other'), left(nullif(btrim(coalesce(p->>'ref', '')), ''), 100), nullif(p->>'issued', '')::date, nullif(p->>'expires', '')::date,
          left(coalesce(nullif(btrim(p->>'name'), ''), 'file'), 200), p->>'mime', d);
end $$;
create or replace function public.vendor_q_file(p_id uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare f public.vendor_q_files;
begin
  select * into f from public.vendor_q_files where id = p_id;
  perform public.c23_need(found and f.company_id in (select public.grc_cos('read')));
  return jsonb_build_object('name', f.name, 'mime', f.mime, 'data', f.data);
end $$;
-- accepted: the file's details become a certificate of the supplier (its expiry then alerts like any other)
create or replace function public.vendor_q_file_decide(p_id uuid, p_ok boolean) returns void language plpgsql security definer set search_path = public as $$
declare f public.vendor_q_files; pid uuid; c uuid;
begin
  select * into f from public.vendor_q_files where id = p_id for update;
  perform public.c23_need(found and f.company_id in (select public.grc_cos('risk')));
  if f.status <> 'pending' then raise exception 'سبق البت في هذا الملف'; end if;
  if p_ok then
    select v.party_id into pid from public.vendor_q q join public.vendor_risk v on v.id = q.vendor_id where q.id = f.vq_id;
    insert into public.vendor_certs(company_id, party_id, kind, ref, issued_on, expires_on, note) values (f.company_id, pid, f.kind, f.ref, f.issued_on, f.expires_on, left('من رابط المورد: ' || f.name, 1000)) returning id into c;
  end if;
  update public.vendor_q_files set status = case when p_ok then 'accepted' else 'rejected' end, cert_id = c, decided_by_name = public.signer_name(f.company_id) where id = p_id;
end $$;
select public.c23_patch('public.vendor_q_view(text)'::regprocedure, array[
  '''expires'', q.expires_at);', '''expires'', q.expires_at,
    ''files'', coalesce((select jsonb_agg(jsonb_build_object(''name'', f.name, ''kind'', f.kind, ''expires'', f.expires_on, ''status'', f.status) order by f.on_date, f.name) from public.vendor_q_files f where f.vq_id = q.id), ''[]''));']);

/* ===================== 5. control self-assessment ===================== */
create table public.csa_campaigns (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text, title text not null check (length(btrim(title)) between 3 and 200), period text check (length(period) <= 60), due date not null,
  key_only boolean not null default false, status text not null default 'open' check (status in ('open','closed')),
  created_by uuid default auth.uid(), created_by_name text, created_at timestamptz not null default now(), closed_at timestamptz, unique (company_id, no)
);
create table public.csa_items (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  campaign_id uuid not null references public.csa_campaigns(id) on delete cascade,
  control_id uuid not null references public.grc_controls(id) on delete cascade,
  owner_user uuid not null,
  answer text check (answer in ('effective','partial','not_effective','na')), comment text check (length(comment) <= 2000),
  file_name text check (length(file_name) <= 200), file_mime text, file_data text check (length(file_data) <= 4300000),
  answered_at timestamptz, answered_by_name text,
  review text not null default 'pending' check (review in ('pending','accepted','returned')), review_note text check (length(review_note) <= 2000), reviewed_by_name text, reviewed_at timestamptz,
  unique (campaign_id, control_id)
);
create index csa_campaigns_co on public.csa_campaigns(company_id);
create index csa_items_co on public.csa_items(company_id);
create index csa_items_ctl on public.csa_items(control_id);
create index csa_items_owner on public.csa_items(owner_user, review);
-- compliance opens a campaign: one task per active control whose owner is a live member (key controls only if asked)
create or replace function public.csa_start(p_company uuid, p_title text, p_period text, p_due date, p_key_only boolean) returns jsonb language plpgsql security definer set search_path = public as $$
declare c uuid; n int; skipped int;
begin
  perform public.c23_need(p_company in (select public.grc_cos('compliance')));
  if length(btrim(coalesce(p_title, ''))) < 3 then raise exception 'اكتب عنوان الحملة'; end if;
  if p_due is null or p_due < public.riyadh_today() then raise exception 'اختر موعدا لم يمض'; end if;
  insert into public.csa_campaigns(company_id, no, title, period, due, key_only, created_by_name) values (p_company, public.next_doc_no(p_company, 'CSA'), btrim(p_title), nullif(btrim(coalesce(p_period, '')), ''), p_due, coalesce(p_key_only, false), public.signer_name(p_company)) returning id into c;
  insert into public.csa_items(company_id, campaign_id, control_id, owner_user)
  select p_company, c, g.id, g.owner_user from public.grc_controls g join public.members m on m.company_id = g.company_id and m.user_id = g.owner_user
   where g.company_id = p_company and g.active and (not coalesce(p_key_only, false) or g.key_control) and coalesce(public.member_live(m.employee_id, m.role), false);
  get diagnostics n = row_count;
  select count(*) into skipped from public.grc_controls g where g.company_id = p_company and g.active and (not coalesce(p_key_only, false) or g.key_control)
     and not exists(select 1 from public.csa_items i where i.campaign_id = c and i.control_id = g.id);
  if n = 0 then raise exception 'لا توجد ضوابط نشطة لها مسؤول من أعضاء المنشأة'; end if;
  return jsonb_build_object('id', c, 'items', n, 'no_owner', skipped);
end $$;
-- the control owner: what waits for my confirmation
create or replace function public.csa_mine(p_company uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'campaign', c.title, 'no', c.no, 'due', c.due, 'code', g.code, 'control', g.title, 'description', g.description, 'frequency', g.frequency,
      'answer', i.answer, 'comment', i.comment, 'file', i.file_name, 'review', i.review, 'note', i.review_note) order by c.due, g.code), '[]')
    from public.csa_items i join public.csa_campaigns c on c.id = i.campaign_id join public.grc_controls g on g.id = i.control_id
   where i.company_id = p_company and i.owner_user = (select auth.uid()) and c.status = 'open' and i.review <> 'accepted' and (i.answer is null or i.review = 'returned')
     and public.is_member(p_company) and public.aal_ok()
$$;
create or replace function public.csa_answer(p_item uuid, p jsonb) returns void language plpgsql security definer set search_path = public as $$
declare i public.csa_items; d text := nullif(p->>'data', '');
begin
  select * into i from public.csa_items where id = p_item for update;
  perform public.c23_need(found and i.owner_user = (select auth.uid()) and public.is_member(i.company_id) and public.aal_ok());
  if (select status from public.csa_campaigns where id = i.campaign_id) <> 'open' then raise exception 'أُغلقت الحملة'; end if;
  if i.review = 'accepted' then raise exception 'قُبل تأكيدك من قبل'; end if;
  if coalesce(p->>'answer', '') not in ('effective','partial','not_effective','na') then raise exception 'اختر نتيجة التقييم'; end if;
  if p->>'answer' <> 'effective' and length(btrim(coalesce(p->>'comment', ''))) < 5 then raise exception 'اشرح ما ينقص الضابط وخطتك لمعالجته'; end if;
  if d is not null then
    if coalesce(p->>'mime', '') not in ('application/pdf','image/jpeg','image/png','image/webp','application/vnd.openxmlformats-officedocument.spreadsheetml.sheet') then raise exception 'المرفق ملف PDF أو صورة أو Excel'; end if;
    if d !~ '^[A-Za-z0-9+/=]+$' or length(d) > 4200000 then raise exception 'الملف أكبر من 3 ميجابايت'; end if;
    perform public.c23_room(i.company_id, (length(d)::bigint - coalesce(length(i.file_data), 0)) * 3 / 4);
  end if;
  update public.csa_items set answer = p->>'answer', comment = nullif(btrim(coalesce(p->>'comment', '')), ''), answered_at = now(), answered_by_name = public.signer_name(i.company_id), review = 'pending',
         file_name = case when d is null then file_name else left(coalesce(nullif(btrim(p->>'name'), ''), 'evidence'), 200) end, file_mime = case when d is null then file_mime else p->>'mime' end, file_data = coalesce(d, file_data)
   where id = p_item;
end $$;
-- compliance reviews: accepted or back to the owner with a note; never the control's own owner (four eyes, sole owner excepted)
create or replace function public.csa_review(p_item uuid, p_ok boolean, p_note text) returns void language plpgsql security definer set search_path = public as $$
declare i public.csa_items;
begin
  select * into i from public.csa_items where id = p_item for update;
  perform public.c23_need(found and i.company_id in (select public.grc_cos('compliance')));
  if i.owner_user = (select auth.uid()) and not coalesce(public.sole_owner_ok(i.company_id, array['owner','admin']), false) then raise exception 'لا تراجع تأكيدك بنفسك'; end if;
  if i.answer is null then raise exception 'لم يرسل المسؤول تأكيده'; end if;
  if i.review <> 'pending' then raise exception 'سبقت مراجعته'; end if;
  if not p_ok and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب المطلوب من المسؤول'; end if;
  update public.csa_items set review = case when p_ok then 'accepted' else 'returned' end, review_note = nullif(btrim(coalesce(p_note, '')), ''), reviewed_by_name = public.signer_name(i.company_id), reviewed_at = now() where id = p_item;
end $$;
create or replace function public.csa_file(p_item uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare i public.csa_items;
begin
  select * into i from public.csa_items where id = p_item;
  perform public.c23_need(found and i.file_data is not null and (i.company_id in (select public.grc_cos('read')) or i.owner_user = (select auth.uid())));
  return jsonb_build_object('name', i.file_name, 'mime', i.file_mime, 'data', i.file_data);
end $$;
create or replace function public.csa_close(p_campaign uuid) returns void language plpgsql security definer set search_path = public as $$
declare c public.csa_campaigns;
begin
  select * into c from public.csa_campaigns where id = p_campaign for update;
  perform public.c23_need(found and c.company_id in (select public.grc_cos('compliance')));
  if c.status = 'closed' then raise exception 'الحملة مغلقة'; end if;
  update public.csa_campaigns set status = 'closed', closed_at = now() where id = p_campaign;
end $$;
-- the campaign's sheet (no file contents)
create or replace function public.csa_view(p_campaign uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare c public.csa_campaigns;
begin
  select * into c from public.csa_campaigns where id = p_campaign;
  perform public.c23_need(found and c.company_id in (select public.grc_cos('read')));
  return jsonb_build_object('campaign', to_jsonb(c), 'items', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'code', g.code, 'control', g.title, 'key', g.key_control, 'process', g.process,
      'owner', public.c23_name(c.company_id, i.owner_user), 'mine', i.owner_user = (select auth.uid()), 'answer', i.answer, 'comment', i.comment, 'file', i.file_name, 'at', i.answered_at, 'review', i.review, 'note', i.review_note, 'by', i.reviewed_by_name)
      order by g.code, g.title) from public.csa_items i join public.grc_controls g on g.id = i.control_id where i.campaign_id = c.id), '[]'));
end $$;

/* ===================== 6 + 7. CAPA kind and the quality management review ===================== */
create table public.qms_reviews (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text, held_on date not null, period_from date not null, period_to date not null, check (period_to >= period_from),
  chair text check (length(chair) <= 150), attendees text check (length(attendees) <= 2000),
  inputs jsonb not null default '{}', notes jsonb not null default '{}', outputs jsonb not null default '[]',
  status text not null default 'draft' check (status in ('draft','approved')), approved_by_name text, approved_at timestamptz, hash text,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), unique (company_id, no)
);
create index qms_reviews_co on public.qms_reviews(company_id, held_on);
alter table public.capa add column if not exists kind text not null default 'corrective' check (kind in ('corrective','preventive'));
alter table public.capa add column if not exists review_id uuid references public.qms_reviews(id) on delete set null;
create index if not exists capa_review on public.capa(review_id);
alter table public.capa drop constraint if exists capa_source_check;
alter table public.capa add constraint capa_source_check check (source in ('complaint','inspection','calibration','audit','supplier','internal','review','other'));
create or replace function public.capa_review_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.review_id is not null and not public.c23_same(new.company_id, 'qms_reviews', new.review_id) then raise exception 'السجل المرتبط ليس في منشأتك'; end if;
  return new;
end $$;
create trigger capa_review_guard before insert or update of review_id on public.capa for each row execute function public.capa_review_guard();
-- what Waad already knows for the review (ISO 9001 asks for the review's inputs; the headings are the company's own notes)
create or replace function public.qms_inputs(p_company uuid, p_from date, p_to date) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare q jsonb := public.quality_dashboard(p_company, p_from, p_to);
begin
  return jsonb_build_object('quality', q,
    'capa_opened', (select count(*) from public.capa where company_id = p_company and created_at::date between p_from and p_to),
    'capa_closed', (select count(*) from public.capa where company_id = p_company and closed_on between p_from and p_to),
    'capa_open', (select count(*) from public.capa where company_id = p_company and status <> 'closed'),
    'findings', coalesce((select jsonb_object_agg(rating, n) from (select f.rating, count(*) n from public.audit_findings f join public.audit_engagements e on e.id = f.engagement_id
        where f.company_id = p_company and e.report_on between p_from and p_to group by 1) x), '{}'),
    'suppliers_failed', (select count(*) from public.vendor_assessments where company_id = p_company and result = 'fail' and created_at::date between p_from and p_to),
    'losses', coalesce((select sum(gross_loss - recovered) from public.loss_events where company_id = p_company and occurred_on between p_from and p_to), 0),
    'prev_open', coalesce((select jsonb_agg(jsonb_build_object('no', c.no, 'title', c.title, 'status', c.status, 'due', c.due)) from public.capa c
        where c.company_id = p_company and c.source = 'review' and c.status <> 'closed'), '[]'));
end $$;
revoke all on function public.qms_inputs(uuid, date, date) from public, anon, authenticated;
create or replace function public.qms_review_save(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid; r public.qms_reviews; f date := (p->>'from')::date; t date := (p->>'to')::date; o jsonb := coalesce(p->'outputs', '[]');
begin
  perform public.c23_need(p_company in (select public.quality_cos()));
  if f is null or t is null or t < f then raise exception 'اختر فترة المراجعة'; end if;
  if jsonb_typeof(o) <> 'array' or jsonb_array_length(o) > 40 or length(o::text) > 40000 or exists(select 1 from jsonb_array_elements(o) x where length(btrim(coalesce(x->>'text', ''))) < 3
       or coalesce(x->>'kind', 'improvement') not in ('improvement','change','resources') or not public.c23_same(p_company, 'employees', nullif(x->>'owner', '')::uuid)) then raise exception 'راجع القرارات: نص ونوع ومسؤول من المنشأة'; end if;
  if v is not null then
    select * into r from public.qms_reviews where id = v and company_id = p_company for update;
    if not found then raise exception 'غير موجود'; end if;
    if r.status = 'approved' then raise exception 'اعتُمدت المراجعة ولا تُعدّل'; end if;
    update public.qms_reviews set held_on = coalesce((p->>'held')::date, held_on), period_from = f, period_to = t, chair = left(nullif(btrim(coalesce(p->>'chair', '')), ''), 150), attendees = left(nullif(btrim(coalesce(p->>'attendees', '')), ''), 2000),
           notes = coalesce(p->'notes', '{}'), outputs = o, inputs = public.qms_inputs(p_company, f, t) where id = v;
  else
    insert into public.qms_reviews(company_id, no, held_on, period_from, period_to, chair, attendees, notes, outputs, inputs)
    values (p_company, public.next_doc_no(p_company, 'MR'), coalesce((p->>'held')::date, public.riyadh_today()), f, t, left(nullif(btrim(coalesce(p->>'chair', '')), ''), 150), left(nullif(btrim(coalesce(p->>'attendees', '')), ''), 2000),
            coalesce(p->'notes', '{}'), o, public.qms_inputs(p_company, f, t)) returning id into v;
  end if;
  return v;
end $$;
-- approval by the owner or an admin who did not prepare it: locked, hashed, each decision with an owner becomes a preventive action
create or replace function public.qms_review_approve(p_id uuid) returns int language plpgsql security definer set search_path = public as $$
declare r public.qms_reviews; x jsonb; n int := 0;
begin
  select * into r from public.qms_reviews where id = p_id for update;
  perform public.c23_need(found and r.company_id in (select public.role_cos(array['owner','admin'])));
  if r.status = 'approved' then raise exception 'اعتُمدت المراجعة من قبل'; end if;
  if r.created_by = (select auth.uid()) and not coalesce(public.sole_owner_ok(r.company_id, array['owner','admin']), false) then raise exception 'يعتمدها غير من أعدّها'; end if;
  if jsonb_array_length(r.outputs) = 0 then raise exception 'سجّل قرارات المراجعة أولا'; end if;
  for x in select * from jsonb_array_elements(r.outputs) loop
    if nullif(x->>'owner', '') is not null then
      insert into public.capa(company_id, title, source, kind, review_id, owner_emp, due, problem) values (r.company_id, left(r.no || ' · ' || btrim(x->>'text'), 200), 'review', 'preventive', r.id, (x->>'owner')::uuid, nullif(x->>'due', '')::date, left(x->>'text', 4000));
      n := n + 1;
    end if;
  end loop;
  update public.qms_reviews set status = 'approved', approved_by_name = public.signer_name(r.company_id), approved_at = now(),
         hash = encode(sha256(convert_to(r.inputs::text || r.notes::text || r.outputs::text || coalesce(r.attendees, ''), 'UTF8')), 'hex') where id = p_id;
  return n;
end $$;

/* ===================== 8. audit charter, independence, quality of each engagement ===================== */
create table public.audit_charter (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  version int not null, body text not null check (length(btrim(body)) between 50 and 30000), review_on date,
  status text not null default 'draft' check (status in ('draft','approved','superseded')),
  approved_by_name text, approved_at timestamptz, approval_ref text check (length(approval_ref) <= 200), hash text,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), unique (company_id, version)
);
create table public.audit_indep (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid not null, year int not null check (year between 2000 and 2100),
  no_conflict boolean not null, threats text check (length(threats) <= 2000), charter_version int,
  signed_name text not null, signed_at timestamptz not null default now(), hash text not null, unique (company_id, user_id, year)
);
create table public.audit_qa (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  engagement_id uuid not null unique references public.audit_engagements(id) on delete cascade,
  scores jsonb, score numeric(4,2), comment text check (length(comment) <= 2000), reviewer uuid, reviewer_name text, reviewed_at timestamptz,
  auditee_rating int check (auditee_rating between 1 and 5), auditee_comment text check (length(auditee_comment) <= 2000), auditee_name text, auditee_at timestamptz
);
create index audit_qa_co on public.audit_qa(company_id);
create index audit_indep_co on public.audit_indep(company_id, year);
create or replace function public.audit_charter_save(p_company uuid, p_body text, p_review date) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  perform public.c23_need(p_company in (select public.grc_cos('audit')));
  if length(btrim(coalesce(p_body, ''))) < 50 then raise exception 'اكتب نص الميثاق (50 حرفا على الأقل)'; end if;
  select id into v from public.audit_charter where company_id = p_company and status = 'draft' for update;
  if v is null then
    insert into public.audit_charter(company_id, version, body, review_on) values (p_company, coalesce((select max(version) from public.audit_charter where company_id = p_company), 0) + 1, btrim(p_body), p_review) returning id into v;
  else update public.audit_charter set body = btrim(p_body), review_on = p_review where id = v; end if;
  return v;
end $$;
-- approved outside the audit team: the owner or the board secretariat (recording the committee's resolution); a listed company needs its reference
create or replace function public.audit_charter_approve(p_id uuid, p_ref text) returns void language plpgsql security definer set search_path = public as $$
declare c public.audit_charter;
begin
  select * into c from public.audit_charter where id = p_id for update;
  perform public.c23_need(found and (c.company_id in (select public.role_cos(array['owner'])) or c.company_id in (select public.gov_cos())));
  if c.status <> 'draft' then raise exception 'ليست مسودة'; end if;
  if exists(select 1 from public.grc_team t where t.company_id = c.company_id and t.area = 'audit' and t.user_id = (select auth.uid())) and not coalesce(public.sole_owner_ok(c.company_id, array['owner','admin']), false) then raise exception 'لا يعتمد فريق التدقيق ميثاقه'; end if;
  if coalesce((select listed from public.grc_settings where company_id = c.company_id), false) and length(btrim(coalesce(p_ref, ''))) < 2 then raise exception 'اكتب رقم قرار لجنة المراجعة'; end if;
  update public.audit_charter set status = 'superseded' where company_id = c.company_id and status = 'approved';
  update public.audit_charter set status = 'approved', approved_by_name = public.signer_name(c.company_id), approved_at = now(), approval_ref = nullif(btrim(coalesce(p_ref, '')), ''),
         hash = encode(sha256(convert_to(c.body, 'UTF8')), 'hex') where id = p_id;
end $$;
-- each auditor, once a year, by himself
create or replace function public.audit_indep_sign(p_company uuid, p_year int, p_no_conflict boolean, p_threats text) returns void language plpgsql security definer set search_path = public as $$
declare nm text;
begin
  perform public.c23_need(public.is_member(p_company) and public.aal_ok() and (exists(select 1 from public.grc_team t where t.company_id = p_company and t.area = 'audit' and t.user_id = (select auth.uid()))
    or exists(select 1 from public.grc_settings s where s.company_id = p_company and s.audit_chief = (select auth.uid()))));
  if p_year is null or p_year not between extract(year from public.riyadh_today())::int - 1 and extract(year from public.riyadh_today())::int + 1 then raise exception 'اختر السنة'; end if;
  if not coalesce(p_no_conflict, false) and length(btrim(coalesce(p_threats, ''))) < 10 then raise exception 'اذكر ما قد يمس استقلاليتك'; end if;
  if exists(select 1 from public.audit_indep where company_id = p_company and user_id = (select auth.uid()) and year = p_year) then raise exception 'وقّعت إقرار هذه السنة'; end if;
  nm := public.signer_name(p_company);
  insert into public.audit_indep(company_id, user_id, year, no_conflict, threats, charter_version, signed_name, hash)
  values (p_company, (select auth.uid()), p_year, coalesce(p_no_conflict, false), nullif(btrim(coalesce(p_threats, '')), ''), (select max(version) from public.audit_charter where company_id = p_company and status = 'approved'), nm,
          encode(sha256(convert_to(p_company::text || (select auth.uid())::text || p_year || coalesce(p_no_conflict, false)::text || coalesce(p_threats, '') || nm, 'UTF8')), 'hex'));
end $$;
create or replace function public.audit_indep_status(p_company uuid, p_year int) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.c23_need(p_company in (select public.grc_cos('read')));
  return coalesce((select jsonb_agg(jsonb_build_object('user', u.user_id, 'name', public.c23_name(p_company, u.user_id), 'signed', i.signed_at, 'no_conflict', i.no_conflict, 'threats', i.threats, 'hash', i.hash) order by i.signed_at nulls first)
    from (select user_id from public.grc_team where company_id = p_company and area = 'audit' union select audit_chief from public.grc_settings where company_id = p_company and audit_chief is not null) u
    left join public.audit_indep i on i.company_id = p_company and i.user_id = u.user_id and i.year = p_year), '[]');
end $$;
-- the quality review of an engagement, after its report: by an auditor who prepared none of its working papers (or the owner)
create or replace function public.audit_qa_review(p_eng uuid, p_scores jsonb, p_comment text) returns void language plpgsql security definer set search_path = public as $$
declare e public.audit_engagements; s numeric;
begin
  select * into e from public.audit_engagements where id = p_eng;
  perform public.c23_need(found and e.company_id in (select public.grc_cos('audit')));
  if e.status not in ('reported','closed') then raise exception 'بعد صدور تقرير المهمة'; end if;
  if exists(select 1 from public.audit_steps st where st.engagement_id = p_eng and st.prepared_by = (select auth.uid())) then raise exception 'يقيّم الجودة غير من أعدّ أوراق العمل'; end if;
  if exists(select 1 from public.audit_qa where engagement_id = p_eng and reviewed_at is not null) then raise exception 'قُيّمت المهمة من قبل'; end if;
  if jsonb_typeof(p_scores) <> 'object' or (select count(*) from jsonb_each_text(p_scores) x where x.key in ('plan','evidence','papers','agreed','time','report') and x.value ~ '^[1-5]$') <> 6 then raise exception 'قيّم كل البنود من 1 إلى 5'; end if;
  select round(avg(x.value::int), 2) into s from jsonb_each_text(p_scores) x where x.key in ('plan','evidence','papers','agreed','time','report');
  insert into public.audit_qa(company_id, engagement_id, scores, score, comment, reviewer, reviewer_name, reviewed_at) values (e.company_id, p_eng, p_scores, s, nullif(btrim(coalesce(p_comment, '')), ''), (select auth.uid()), public.signer_name(e.company_id), now())
  on conflict (engagement_id) do update set scores = excluded.scores, score = excluded.score, comment = excluded.comment, reviewer = excluded.reviewer, reviewer_name = excluded.reviewer_name, reviewed_at = excluded.reviewed_at;
end $$;
-- the auditee (a person the report was sent to, outside the audit team) rates the engagement once
create or replace function public.audit_qa_feedback(p_eng uuid, p_rating int, p_comment text) returns void language plpgsql security definer set search_path = public as $$
declare e public.audit_engagements;
begin
  select * into e from public.audit_engagements where id = p_eng;
  perform public.c23_need(found and public.is_member(e.company_id) and public.aal_ok() and (select auth.uid()) = any(coalesce(e.distribution, '{}')));
  if e.status not in ('reported','closed') then raise exception 'بعد صدور تقرير المهمة'; end if;
  if p_rating is null or p_rating not between 1 and 5 then raise exception 'اختر التقييم من 1 إلى 5'; end if;
  if exists(select 1 from public.audit_qa where engagement_id = p_eng and auditee_at is not null) then raise exception 'سبق تقييم هذه المهمة'; end if;
  insert into public.audit_qa(company_id, engagement_id, auditee_rating, auditee_comment, auditee_name, auditee_at) values (e.company_id, p_eng, p_rating, nullif(btrim(coalesce(p_comment, '')), ''), public.signer_name(e.company_id), now())
  on conflict (engagement_id) do update set auditee_rating = excluded.auditee_rating, auditee_comment = excluded.auditee_comment, auditee_name = excluded.auditee_name, auditee_at = excluded.auditee_at;
end $$;
-- reports sent to me that I have not rated yet
create or replace function public.audit_qa_mine(p_company uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'title', e.title, 'on', e.report_on) order by e.report_on desc), '[]') from public.audit_engagements e
   where e.company_id = p_company and e.status in ('reported','closed') and (select auth.uid()) = any(coalesce(e.distribution, '{}')) and e.report_on >= public.riyadh_today() - 90
     and not exists(select 1 from public.audit_qa q where q.engagement_id = e.id and q.auditee_at is not null) and public.is_member(p_company) and public.aal_ok()
$$;

/* ===================== 9. IT releases ===================== */
create table public.it_releases (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text, name text not null check (length(btrim(name)) between 3 and 200), version text check (length(version) <= 40),
  notes text check (length(notes) <= 4000), notice text check (length(notice) <= 1000),
  window_start timestamptz, window_end timestamptz, check (window_end is null or window_start is null or window_end > window_start),
  status text not null default 'planned' check (status in ('planned','approved','deployed','rolled_back','cancelled')),
  created_by uuid default auth.uid(), created_by_name text, approved_by_name text, approved_at timestamptz, deployed_at timestamptz, result_note text check (length(result_note) <= 2000),
  created_at timestamptz not null default now(), unique (company_id, no)
);
create index it_releases_co on public.it_releases(company_id, status);
alter table public.it_changes add column if not exists release_id uuid references public.it_releases(id) on delete set null;
create index if not exists it_changes_release on public.it_changes(release_id);
create or replace function public.it_release_save(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid; r public.it_releases; ws timestamptz := nullif(p->>'start', '')::timestamptz; we timestamptz := nullif(p->>'end', '')::timestamptz;
begin
  perform public.it_need(p_company);
  if length(btrim(coalesce(p->>'name', ''))) < 3 then raise exception 'اكتب اسم الإصدار'; end if;
  if ws is not null and we is not null and we <= ws then raise exception 'نهاية النافذة بعد بدايتها'; end if;
  if v is null then
    insert into public.it_releases(company_id, no, name, version, notes, notice, window_start, window_end, created_by_name)
    values (p_company, public.next_doc_no(p_company, 'REL'), btrim(p->>'name'), left(nullif(btrim(coalesce(p->>'version', '')), ''), 40), left(nullif(btrim(coalesce(p->>'notes', '')), ''), 4000), left(nullif(btrim(coalesce(p->>'notice', '')), ''), 1000), ws, we, public.signer_name(p_company)) returning id into v;
  else
    select * into r from public.it_releases where id = v and company_id = p_company for update;
    if not found then raise exception 'غير موجود'; end if;
    if r.status <> 'planned' then raise exception 'يُعدّل الإصدار قبل اعتماده فقط'; end if;
    update public.it_releases set name = btrim(p->>'name'), version = left(nullif(btrim(coalesce(p->>'version', '')), ''), 40), notes = left(nullif(btrim(coalesce(p->>'notes', '')), ''), 4000),
           notice = left(nullif(btrim(coalesce(p->>'notice', '')), ''), 1000), window_start = ws, window_end = we where id = v;
  end if;
  return v;
end $$;
-- a change joins or leaves a release while the release is planned (a closed change stays where it was)
create or replace function public.it_release_link(p_release uuid, p_change uuid, p_on boolean) returns void language plpgsql security definer set search_path = public as $$
declare r public.it_releases; c public.it_changes;
begin
  select * into r from public.it_releases where id = p_release;
  if not found then raise exception 'غير موجود'; end if;
  perform public.it_need(r.company_id);
  select * into c from public.it_changes where id = p_change and company_id = r.company_id for update;
  if not found then raise exception 'السجل المرتبط ليس في منشأتك'; end if;
  if r.status <> 'planned' then raise exception 'يُعدّل الإصدار قبل اعتماده فقط'; end if;
  if c.status in ('done','failed','cancelled','rejected') then raise exception 'التغيير منتهٍ'; end if;
  if p_on then
    if c.release_id is not null and c.release_id <> p_release then raise exception 'التغيير في إصدار آخر'; end if;
    update public.it_changes set release_id = p_release where id = p_change;
  else update public.it_changes set release_id = null where id = p_change and release_id = p_release; end if;
end $$;
-- planned → approved (another person; every change approved; a window) → deployed / rolled back; cancelled before deployment
create or replace function public.it_release_step(p_id uuid, p_status text, p_note text) returns void language plpgsql security definer set search_path = public as $$
declare r public.it_releases; n int; bad int;
begin
  select * into r from public.it_releases where id = p_id for update;
  if not found then raise exception 'غير موجود'; end if;
  perform public.it_need(r.company_id);
  if p_status = 'approved' then
    if r.status <> 'planned' then raise exception 'الإصدار ليس مخططا'; end if;
    if r.created_by = (select auth.uid()) and not coalesce(public.sole_owner_ok(r.company_id, array['owner','admin']), false) then raise exception 'يعتمده غير من أعدّه'; end if;
    if r.window_start is null or r.window_end is null then raise exception 'حدد نافذة الصيانة'; end if;
    select count(*), count(*) filter (where status not in ('approved','done')) into n, bad from public.it_changes where release_id = p_id;
    if n = 0 then raise exception 'أضف تغييرا واحدا على الأقل'; end if;
    if bad > 0 then raise exception 'كل تغييرات الإصدار معتمدة أولا'; end if;
    update public.it_releases set status = 'approved', approved_by_name = public.signer_name(r.company_id), approved_at = now() where id = p_id;
  elsif p_status in ('deployed','rolled_back') then
    if r.status not in ('approved') and not (p_status = 'rolled_back' and r.status = 'deployed') then raise exception 'بعد اعتماد الإصدار'; end if;
    if p_status = 'rolled_back' and length(btrim(coalesce(p_note, ''))) < 5 then raise exception 'اكتب سبب التراجع'; end if;
    update public.it_releases set status = p_status, deployed_at = case when p_status = 'deployed' then now() else deployed_at end, result_note = nullif(btrim(coalesce(p_note, '')), '') where id = p_id;
  elsif p_status = 'cancelled' then
    if r.status not in ('planned','approved') then raise exception 'لا يُلغى بعد النشر'; end if;
    update public.it_releases set status = 'cancelled', result_note = nullif(btrim(coalesce(p_note, '')), '') where id = p_id;
    update public.it_changes set release_id = null where release_id = p_id and status not in ('done','failed');
  else raise exception 'حالة غير معروفة'; end if;
end $$;
-- every member: approved maintenance windows from now to three days ahead (the bell)
create or replace function public.it_release_notices(p_company uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'name', r.name, 'notice', r.notice, 'start', r.window_start, 'end', r.window_end) order by r.window_start), '[]')
    from public.it_releases r where r.company_id = p_company and r.status = 'approved' and r.window_end > now() and r.window_start < now() + interval '3 days' and public.is_member(p_company)
$$;

/* ===================== 10. IT charge-back to departments ===================== */
create table public.it_alloc_runs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text, period_from date not null, period_to date not null, check (period_to >= period_from), months numeric(5,2) not null,
  lines jsonb not null default '[]', direct numeric(14,2) not null default 0, shared numeric(14,2) not null default 0, total numeric(14,2) not null default 0,
  note text check (length(note) <= 1000), status text not null default 'draft' check (status in ('draft','approved','void')),
  created_by uuid default auth.uid(), created_by_name text, approved_by_name text, approved_at timestamptz, void_reason text check (length(void_reason) <= 500),
  created_at timestamptz not null default now(), unique (company_id, no)
);
create index it_alloc_runs_co on public.it_alloc_runs(company_id, period_from);
-- the period's IT cost (the year's plan from the registers × months ÷ 12): what each department holds (licences, devices) is its own;
-- the rest is shared by headcount. Company-wide only (every branch).
create or replace function public.it_alloc_calc(p_company uuid, p_from date, p_to date) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare s jsonb; mo numeric; tot numeric; dir numeric; sh numeric; heads int; ls jsonb;
begin
  perform public.it_need(p_company);
  perform public.c23_need(p_company in (select public.unscoped_cos()));
  if p_from is null or p_to is null or p_to < p_from or p_to > p_from + 366 then raise exception 'اختر فترة لا تزيد على سنة'; end if;
  s := public.it_spend(p_company, extract(year from p_from)::int);
  mo := round(((p_to - p_from + 1) / 30.4375)::numeric, 2);
  tot := round((select coalesce(sum(value::numeric), 0) from jsonb_each_text(s->'plan')) * mo / 12, 2);
  with h as (select e.department_id dep, count(*) n from public.employees e where e.company_id = p_company and e.hire_date <= p_to and (e.end_date is null or e.end_date >= p_from) group by 1),
       d as (select x->>'dept' nm, round((x->>'total')::numeric * mo / 12, 2) amt from jsonb_array_elements(s->'by_dept') x),
       j as (select h.dep, coalesce(dp.name, '—') nm, h.n, coalesce(d.amt, 0) amt from h left join public.departments dp on dp.id = h.dep left join d on d.nm = coalesce(dp.name, '—'))
  select coalesce(sum(amt), 0), coalesce(sum(n), 0), coalesce(jsonb_agg(jsonb_build_object('dept_id', dep, 'dept', nm, 'people', n, 'direct', amt) order by nm), '[]') into dir, heads, ls from j;
  sh := greatest(tot - dir, 0);
  ls := coalesce((select jsonb_agg(x || jsonb_build_object('shared', round(sh * (x->>'people')::numeric / nullif(heads, 0), 2), 'total', round((x->>'direct')::numeric + sh * (x->>'people')::numeric / nullif(heads, 0), 2))) from jsonb_array_elements(ls) x), '[]');
  return jsonb_build_object('months', mo, 'total', round(dir + sh, 2), 'direct', dir, 'shared', sh, 'people', heads, 'lines', ls);
end $$;
create or replace function public.it_alloc_save(p_company uuid, p_from date, p_to date, p_note text) returns uuid language plpgsql security definer set search_path = public as $$
declare x jsonb := public.it_alloc_calc(p_company, p_from, p_to); v uuid;
begin
  insert into public.it_alloc_runs(company_id, no, period_from, period_to, months, lines, direct, shared, total, note, created_by_name)
  values (p_company, public.next_doc_no(p_company, 'ITC'), p_from, p_to, (x->>'months')::numeric, x->'lines', (x->>'direct')::numeric, (x->>'shared')::numeric, (x->>'total')::numeric, left(nullif(btrim(coalesce(p_note, '')), ''), 1000), public.signer_name(p_company)) returning id into v;
  return v;
end $$;
-- finance approves (not who prepared it): the departments' share becomes the record of the period; void with a reason
create or replace function public.it_alloc_decide(p_id uuid, p_ok boolean, p_reason text) returns void language plpgsql security definer set search_path = public as $$
declare r public.it_alloc_runs;
begin
  select * into r from public.it_alloc_runs where id = p_id for update;
  perform public.c23_need(found and r.company_id in (select public.role_cos(array['owner','admin','finance'])));
  if p_ok then
    if r.status <> 'draft' then raise exception 'ليست مسودة'; end if;
    if r.created_by = (select auth.uid()) and not coalesce(public.sole_owner_ok(r.company_id, array['owner','admin','finance']), false) then raise exception 'يعتمده غير من أعدّه'; end if;
    update public.it_alloc_runs set status = 'approved', approved_by_name = public.signer_name(r.company_id), approved_at = now() where id = p_id;
  else
    if r.status = 'void' then raise exception 'أُلغي من قبل'; end if;
    if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب الإلغاء'; end if;
    update public.it_alloc_runs set status = 'void', void_reason = btrim(p_reason) where id = p_id;
  end if;
end $$;

/* ===================== 11. digital transformation and paper processes ===================== */
create or replace function public.dx_cos() returns setof uuid language sql stable security definer set search_path = public as $$
  select x from public.role_cos(array['owner','admin']) x union select x from public.it_cos() x
$$;
revoke all on function public.dx_cos() from public, anon;
grant execute on function public.dx_cos() to authenticated;
create table public.dx_initiatives (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text, title text not null check (length(btrim(title)) between 3 and 200), description text check (length(description) <= 4000),
  department_id uuid references public.departments(id) on delete set null, owner_user uuid,
  budget numeric(14,2) check (budget >= 0), spent numeric(14,2) not null default 0 check (spent >= 0),
  start_on date, end_on date, check (end_on is null or start_on is null or end_on >= start_on),
  progress int not null default 0 check (progress between 0 and 100),
  status text not null default 'planned' check (status in ('idea','planned','in_progress','on_hold','done','cancelled')),
  kpi_id uuid references public.kpi_lib(id) on delete set null, benefit text check (length(benefit) <= 2000),
  created_at timestamptz not null default now(), unique (company_id, no)
);
create index dx_initiatives_co on public.dx_initiatives(company_id, status);
create index dx_initiatives_dept on public.dx_initiatives(department_id);
create index dx_initiatives_kpi on public.dx_initiatives(kpi_id);
create table public.paper_procs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 3 and 200), department_id uuid references public.departments(id) on delete set null,
  kind text not null default 'form' check (kind in ('form','approval','register','report','other')),
  per_month int check (per_month between 0 and 1000000),
  state text not null default 'paper' check (state in ('paper','partial','waad','other_system')),
  waad_route text check (waad_route is null or waad_route ~ '^#/[a-z0-9/_?=&-]{1,80}$'), initiative_id uuid references public.dx_initiatives(id) on delete set null,
  target_on date, done_on date, note text check (length(note) <= 1000), active boolean not null default true,
  created_at timestamptz not null default now(), unique (company_id, name)
);
create index paper_procs_co on public.paper_procs(company_id, state);
create index paper_procs_dept on public.paper_procs(department_id);
create index paper_procs_init on public.paper_procs(initiative_id);
create or replace function public.dx_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_table_name = 'dx_initiatives' then
    if not (public.c23_same(new.company_id, 'departments', new.department_id) and public.c23_same(new.company_id, 'kpi_lib', new.kpi_id) and public.c23_member(new.company_id, new.owner_user)) then raise exception 'السجل المرتبط ليس في منشأتك'; end if;
    if tg_op = 'INSERT' then new.no := public.next_doc_no(new.company_id, 'DX'); else new.no := old.no; end if;
    if new.status = 'done' then new.progress := 100; end if;
  else
    if not (public.c23_same(new.company_id, 'departments', new.department_id) and public.c23_same(new.company_id, 'dx_initiatives', new.initiative_id)) then raise exception 'السجل المرتبط ليس في منشأتك'; end if;
    if new.state in ('waad','other_system') then new.done_on := coalesce(new.done_on, public.riyadh_today()); else new.done_on := null; end if;
  end if;
  return new;
end $$;
create trigger dx_guard before insert or update on public.dx_initiatives for each row execute function public.dx_guard();
create trigger dx_guard before insert or update on public.paper_procs for each row execute function public.dx_guard();
-- the share electronic: by count and weighted by monthly volume (a process half moved counts half); per department
create or replace function public.dx_data(p_company uuid) returns jsonb language sql stable security definer set search_path = public as $$
  with p as (select pp.*, case pp.state when 'paper' then 0 when 'partial' then 0.5 else 1 end w, greatest(coalesce(pp.per_month, 1), 1) v from public.paper_procs pp where pp.company_id = p_company and pp.active),
       i as (select * from public.dx_initiatives where company_id = p_company and status <> 'cancelled')
  select jsonb_build_object(
    'procs', (select count(*) from p), 'by_state', coalesce((select jsonb_object_agg(state, n) from (select state, count(*) n from p group by 1) x), '{}'),
    'pct', (select round(100 * sum(w) / nullif(count(*), 0)) from p), 'pct_volume', (select round(100 * sum(w * v) / nullif(sum(v), 0)) from p),
    'by_dept', coalesce((select jsonb_agg(jsonb_build_object('dept', coalesce(d.name, '—'), 'n', x.n, 'paper', x.paper, 'pct', x.pct) order by x.pct, d.name) from
        (select department_id, count(*) n, count(*) filter (where state in ('paper','partial')) paper, round(100 * sum(w) / count(*)) pct from p group by 1) x left join public.departments d on d.id = x.department_id), '[]'),
    'initiatives', (select count(*) from i), 'done', (select count(*) from i where status = 'done'), 'late', (select count(*) from i where status not in ('done','idea') and end_on < public.riyadh_today()),
    'progress', (select round(avg(progress)) from i where status <> 'idea'), 'budget', coalesce((select sum(budget) from i), 0), 'spent', coalesce((select sum(spent) from i), 0))
$$;
revoke all on function public.dx_data(uuid) from public, anon, authenticated;
create or replace function public.dx_summary(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.c23_need(p_company in (select public.dx_cos()));
  return public.dx_data(p_company);
end $$;

/* ===================== 12. automation rules ===================== */
create table public.auto_rules (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 3 and 150),
  event text not null check (event in ('agreement_active','po_created','sales_invoice','sales_void','purchase_bill','complaint_new','employee_hired','employee_left')),
  min_amount numeric(14,2) check (min_amount >= 0), action text not null default 'notify' check (action in ('notify','task')),
  roles text[] not null default '{}', user_id uuid, due_days int check (due_days between 0 and 90), message text check (length(message) <= 500),
  active boolean not null default true, fired int not null default 0, last_fired_at timestamptz,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  check (roles <@ array['owner','admin','hr','finance','accountant','storekeeper','sales','purch','manager']::text[]),
  check ((action = 'notify' and (cardinality(roles) > 0 or user_id is not null)) or (action = 'task' and user_id is not null))
);
create index auto_rules_co on public.auto_rules(company_id, event) where active;
create table public.auto_tasks (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  rule_id uuid not null references public.auto_rules(id) on delete cascade,
  event text not null, ref_id uuid, ref_label text, amount numeric(14,2), roles text[] not null default '{}', user_id uuid,
  action text not null, message text, due date, status text not null default 'open' check (status in ('open','done')),
  done_by_name text, done_at timestamptz, note text check (length(note) <= 1000), created_at timestamptz not null default now()
);
create index auto_tasks_co on public.auto_tasks(company_id, status);
create index auto_tasks_rule on public.auto_tasks(rule_id);
create index auto_tasks_user on public.auto_tasks(user_id) where status = 'open';
create or replace function public.auto_rules_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not public.c23_member(new.company_id, new.user_id) then raise exception 'المسؤول ليس عضوا في المنشأة'; end if;
  if tg_op = 'UPDATE' and current_setting('waad.autofire', true) is distinct from '1' then new.fired := old.fired; new.last_fired_at := old.last_fired_at; new.created_by := old.created_by; end if;
  return new;
end $$;
create trigger auto_rules_guard before insert or update on public.auto_rules for each row execute function public.auto_rules_guard();
-- after a business record is written: the company's active rules for the event. A rule never stops the record (errors are swallowed).
create or replace function public.auto_fire() returns trigger language plpgsql security definer set search_path = public as $$
declare j jsonb := to_jsonb(new); o jsonb; ev text; c uuid := (to_jsonb(new)->>'company_id')::uuid; amt numeric; r record;
begin
  if tg_op = 'UPDATE' then o := to_jsonb(old); end if;
  ev := case tg_table_name
    when 'agreements' then case when j->>'status' = 'active' and (o is null or o->>'status' is distinct from 'active') then 'agreement_active' end
    when 'purchase_orders' then case when tg_op = 'INSERT' then 'po_created' end
    when 'sales_invoices' then case when tg_op = 'INSERT' and j->>'status' = 'posted' then 'sales_invoice' when tg_op = 'UPDATE' and j->>'status' = 'void' and o->>'status' <> 'void' then 'sales_void' end
    when 'purchase_bills' then case when tg_op = 'INSERT' and j->>'status' = 'posted' then 'purchase_bill' end
    when 'service_tickets' then case when tg_op = 'INSERT' and j->>'kind' = 'complaint' then 'complaint_new' end
    when 'employees' then case when tg_op = 'INSERT' then 'employee_hired' when tg_op = 'UPDATE' and j->>'end_date' is not null and o->>'end_date' is null then 'employee_left' end end;
  if ev is null or not exists(select 1 from public.auto_rules where company_id = c and event = ev and active) then return null; end if;
  begin
    amt := nullif(coalesce(j->>'total', j->>'value'), '')::numeric;
    for r in select * from public.auto_rules where company_id = c and event = ev and active and (min_amount is null or coalesce(amt, 0) >= min_amount) loop
      insert into public.auto_tasks(company_id, rule_id, event, ref_id, ref_label, amount, roles, user_id, action, message, due)
      values (c, r.id, ev, (j->>'id')::uuid, left(coalesce(j->>'no', j->>'title', j->>'full_name', ''), 150), amt, r.roles, r.user_id, r.action, coalesce(r.message, r.name),
              case when r.action = 'task' then public.riyadh_today() + coalesce(r.due_days, 3) end);
      perform set_config('waad.autofire', '1', true);
      update public.auto_rules set fired = fired + 1, last_fired_at = now() where id = r.id;
      perform set_config('waad.autofire', '', true);
    end loop;
  exception when others then null;
  end;
  return null;
end $$;
revoke all on function public.auto_fire() from public, anon, authenticated;
do $$ declare t text; begin
  foreach t in array array['agreements','purchase_orders','sales_invoices','purchase_bills','service_tickets','employees'] loop
    execute format('drop trigger if exists zz_auto_fire on public.%I', t);
    execute format('create trigger zz_auto_fire after insert or update on public.%I for each row execute function public.auto_fire()', t);
  end loop; end $$;
-- mine: a task named to me, or a notice to one of my roles (two-step check as every role check)
create or replace function public.auto_my(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare rs text[];
begin
  select array[m.role] || coalesce(m.extra_roles, '{}') into rs from public.members m where m.company_id = p_company and m.user_id = (select auth.uid()) and coalesce(public.member_live(m.employee_id, m.role), false);
  if rs is null or not coalesce(public.aal_ok(), false) then return '[]'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'event', t.event, 'label', t.ref_label, 'amount', t.amount, 'action', t.action, 'message', t.message, 'due', t.due, 'at', t.created_at, 'ref', t.ref_id) order by t.created_at desc)
    from public.auto_tasks t where t.company_id = p_company and t.status = 'open' and (t.user_id = (select auth.uid()) or t.roles && rs) and t.created_at > now() - interval '60 days'), '[]');
end $$;
create or replace function public.auto_done(p_id uuid, p_note text) returns void language plpgsql security definer set search_path = public as $$
declare t public.auto_tasks;
begin
  select * into t from public.auto_tasks where id = p_id for update;
  perform public.c23_need(found and exists(select 1 from jsonb_array_elements(public.auto_my(t.company_id)) x where (x->>'id')::uuid = p_id));
  update public.auto_tasks set status = 'done', done_by_name = public.signer_name(t.company_id), done_at = now(), note = nullif(btrim(coalesce(p_note, '')), '') where id = p_id and status = 'open';
end $$;

/* ===================== 13. Waad usage per department ===================== */
create or replace function public.waad_usage(p_company uuid, p_days int) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare names boolean; d int := least(greatest(coalesce(p_days, 30), 7), 180);
begin
  perform public.c23_need(p_company in (select public.dx_cos()));
  names := p_company in (select public.role_cos(array['owner','admin']));
  return (with mem as (select m.user_id, m.role, e.department_id dep, coalesce(e.full_name, u.email::text) nm, u.last_sign_in_at ls from public.members m join auth.users u on u.id = m.user_id
                        left join public.employees e on e.id = m.employee_id where m.company_id = p_company and coalesce(public.member_live(m.employee_id, m.role), false)),
               lg as (select a.actor, case when a.entity ~ '^(sales_|quotes|customer|pos_|shop_|parties)' then 'sales' when a.entity ~ '^(purchase|po_|rfq|supplier)' then 'purch'
                         when a.entity ~ '^(payroll|payslip|gosi)' then 'payroll' when a.entity ~ '^(leave|attendance|att_|shift|overtime)' then 'time' when a.entity ~ '^(employees|requests|contracts|candidate|job|training|perf|review)' then 'hr'
                         when a.entity ~ '^(journal|account|bank|payment|budget|fixed_asset|expense|petty)' then 'finance' when a.entity ~ '^(items|stock|warehouse|production|bom|mo_)' then 'stock'
                         when a.entity ~ '^(it_)' then 'it' when a.entity ~ '^(gov_|grc_|audit_|risk|policy|wb_|capa|legal|agreement)' then 'gov' when a.entity ~ '^(project|task)' then 'projects' else 'other' end md, a.at
                     from public.audit_log a where a.company_id = p_company and a.at >= now() - make_interval(days => d) and a.actor is not null),
               act as (select actor, count(*) n, max(at) last from lg group by 1),
               pa as (select department_id dep, count(*) filter (where state in ('paper','partial')) paper from public.paper_procs where company_id = p_company and active group by 1)
    select jsonb_build_object('days', d,
      'members', (select count(*) from mem), 'active', (select count(*) from mem where user_id in (select actor from act)), 'never', (select count(*) from mem where ls is null),
      'actions', coalesce((select sum(n) from act), 0),
      'modules', coalesce((select jsonb_object_agg(md, n) from (select md, count(*) n from lg where actor in (select user_id from mem) group by 1) x), '{}'),
      'by_dept', coalesce((select jsonb_agg(jsonb_build_object('dept', coalesce(dp.name, '—'), 'members', x.members, 'active', x.active, 'never', x.never, 'actions', x.actions, 'paper', coalesce(pa.paper, 0),
            'modules', coalesce((select jsonb_object_agg(md, n) from (select lg.md, count(*) n from lg join mem mm on mm.user_id = lg.actor where mm.dep is not distinct from x.dep group by 1) y), '{}')) order by x.actions desc)
          from (select mem.dep, count(*) members, count(*) filter (where act.actor is not null) active, count(*) filter (where mem.ls is null) never, coalesce(sum(act.n), 0) actions
                  from mem left join act on act.actor = mem.user_id group by mem.dep) x left join public.departments dp on dp.id = x.dep left join pa on pa.dep is not distinct from x.dep), '[]'),
      'people', case when names then coalesce((select jsonb_agg(jsonb_build_object('name', mem.nm, 'role', mem.role, 'dept', coalesce(dp.name, '—'), 'last_sign_in', mem.ls, 'actions', coalesce(act.n, 0), 'last', act.last) order by coalesce(act.n, 0), mem.nm)
          from mem left join act on act.actor = mem.user_id left join public.departments dp on dp.id = mem.dep), '[]') end));
end $$;

/* ===================== 2 (cont.). the quarterly review's snapshot, issue and the board's agenda ===================== */
create or replace function public.strat_snapshot(p_company uuid, p_year int, p_q int) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare f date := make_date(p_year, (p_q - 1) * 3 + 1, 1); t date := (make_date(p_year, (p_q - 1) * 3 + 1, 1) + interval '3 months - 1 day')::date;
begin
  return jsonb_build_object('from', f, 'to', t, 'at', now(),
    'bsc', public.bsc_data(p_company),
    'kpis', (select jsonb_build_object('n', count(*), 'read', count(last_value), 'met', count(*) filter (where last_value is not null and case when direction = 'below' then last_value <= target else last_value >= target end))
               from public.kpi_lib where company_id = p_company and active),
    'kri', (select jsonb_build_object('n', count(*), 'breach', count(*) filter (where level = 'breach'), 'warn', count(*) filter (where level = 'warn'))
               from (select distinct on (kri_id) level from public.grc_kri_values where company_id = p_company and at < t + 1 order by kri_id, at desc) x),
    'risks', coalesce((select jsonb_agg(jsonb_build_object('title', title, 'score', likelihood * impact, 'category', category) order by likelihood * impact desc) from
               (select * from public.risks where company_id = p_company and status = 'open' order by likelihood * impact desc limit 5) x), '[]'),
    'losses', (select jsonb_build_object('n', count(*), 'net', coalesce(sum(gross_loss - recovered), 0)) from public.loss_events where company_id = p_company and occurred_on between f and t),
    'dx', public.dx_data(p_company),
    'okr', (select jsonb_build_object('n', count(*)) from public.okr_objectives where company_id = p_company));
end $$;
revoke all on function public.strat_snapshot(uuid, int, int) from public, anon, authenticated;
create or replace function public.strat_review_save(p_company uuid, p_year int, p_quarter int, p_summary text, p_asks text) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid; s text;
begin
  perform public.c23_need(p_company in (select public.role_cos(array['owner','admin'])));
  if p_year is null or p_year not between 2000 and 2100 or p_quarter is null or p_quarter not between 1 and 4 then raise exception 'اختر السنة والربع'; end if;
  select id, status into v, s from public.strat_reviews where company_id = p_company and year = p_year and quarter = p_quarter for update;
  if s = 'issued' then raise exception 'صدرت مراجعة هذا الربع ولا تُعدّل'; end if;
  if v is null then
    insert into public.strat_reviews(company_id, year, quarter, summary, asks, snapshot) values (p_company, p_year, p_quarter, left(nullif(btrim(coalesce(p_summary, '')), ''), 8000), left(nullif(btrim(coalesce(p_asks, '')), ''), 4000), public.strat_snapshot(p_company, p_year, p_quarter)) returning id into v;
  else
    update public.strat_reviews set summary = left(nullif(btrim(coalesce(p_summary, '')), ''), 8000), asks = left(nullif(btrim(coalesce(p_asks, '')), ''), 4000), snapshot = public.strat_snapshot(p_company, p_year, p_quarter) where id = v;
  end if;
  return v;
end $$;
-- issued: the figures are taken once more and frozen with their SHA-256; the board secretariat reads it from then on
create or replace function public.strat_review_issue(p_id uuid) returns text language plpgsql security definer set search_path = public as $$
declare r public.strat_reviews; s jsonb; h text;
begin
  select * into r from public.strat_reviews where id = p_id for update;
  perform public.c23_need(found and r.company_id in (select public.role_cos(array['owner','admin'])));
  if r.status = 'issued' then raise exception 'صدرت من قبل'; end if;
  if length(btrim(coalesce(r.summary, ''))) < 20 then raise exception 'اكتب ملخص الإدارة (20 حرفا على الأقل)'; end if;
  s := public.strat_snapshot(r.company_id, r.year, r.quarter);
  h := encode(sha256(convert_to(s::text || r.summary || coalesce(r.asks, ''), 'UTF8')), 'hex');
  update public.strat_reviews set snapshot = s, status = 'issued', issued_at = now(), issued_by_name = public.signer_name(r.company_id), hash = h where id = p_id;
  return h;
end $$;
-- the board secretariat puts an issued review on a meeting's agenda (for information); the meeting must still be open
create or replace function public.strat_review_to_meeting(p_id uuid, p_meeting uuid) returns void language plpgsql security definer set search_path = public as $$
declare r public.strat_reviews; m public.gov_meetings;
begin
  select * into r from public.strat_reviews where id = p_id for update;
  perform public.c23_need(found and r.status = 'issued' and r.company_id in (select public.gov_cos()));
  select * into m from public.gov_meetings where id = p_meeting and company_id = r.company_id;
  if not found then raise exception 'السجل المرتبط ليس في منشأتك'; end if;
  if r.meeting_id is not null then raise exception 'أُدرجت في اجتماع من قبل'; end if;
  insert into public.gov_agenda_items(company_id, meeting_id, seq, title, kind, discussion)
  values (r.company_id, p_meeting, least(coalesce((select max(seq) from public.gov_agenda_items where meeting_id = p_meeting), 0) + 1, 200), 'المراجعة الربعية للأداء الاستراتيجي ' || r.quarter || '/' || r.year, 'info', left(r.summary, 8000));
  update public.strat_reviews set meeting_id = p_meeting where id = p_id;
end $$;

/* ===================== 14. rules, change log, the read-only guard, grants, files ===================== */
do $$
declare t text; w text; r text;
begin
  -- table, who writes, who reads ('' = written by functions only)
  for t, w, r in values
    ('bsc_objectives','public.role_cos(array[''owner'',''admin''])','public.role_cos(array[''owner'',''admin''])'), ('bsc_links','','public.role_cos(array[''owner'',''admin''])'),
    ('strat_reviews','','public.role_cos(array[''owner'',''admin''])'), ('loss_events','public.grc_cos(''risk'')','public.grc_cos(''read'')'), ('vendor_q_files','',''),
    ('csa_campaigns','','public.grc_cos(''read'')'), ('csa_items','',''), ('qms_reviews','','public.quality_cos()'),
    ('audit_charter','','public.grc_cos(''read'')'), ('audit_indep','','public.grc_cos(''read'')'), ('audit_qa','','public.grc_cos(''read'')'),
    ('it_releases','','public.it_cos()'), ('it_alloc_runs','','public.it_cos()'), ('dx_initiatives','public.dx_cos()','public.dx_cos()'), ('paper_procs','public.dx_cos()','public.dx_cos()'),
    ('auto_rules','public.role_cos(array[''owner'',''admin''])','public.role_cos(array[''owner'',''admin''])'), ('auto_tasks','','public.role_cos(array[''owner'',''admin''])') loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    if w <> '' then
      execute format('create policy %I on public.%I for all using (company_id in (select %s)) with check (company_id in (select %s))', t || '_w', t, w, w);
      execute format('grant select, insert, update on public.%I to authenticated', t); end if;
    if r <> '' then
      execute format('create policy %I on public.%I for select using (company_id in (select %s))', t || '_r', t, r);
      execute format('grant select on public.%I to authenticated', t); end if;
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
    if t not in ('vendor_q_files','auto_tasks') then execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_trigger()', 'audit_' || t, t); end if;
  end loop;
end $$;
-- more readers: the board secretariat reads issued reviews and approved charters; finance reads the charge-back; each auditor his declaration;
-- the control owner his own items (without the evidence column: the client selects it only through csa_file)
create policy strat_reviews_gov on public.strat_reviews for select using (status = 'issued' and company_id in (select public.gov_read_cos()));
create policy audit_charter_gov on public.audit_charter for select using (status <> 'draft' and company_id in (select public.gov_read_cos()));
create policy it_alloc_runs_fin on public.it_alloc_runs for select using (company_id in (select public.role_cos(array['owner','admin','finance'])));
create policy audit_indep_mine on public.audit_indep for select using (user_id = (select auth.uid()) and company_id in (select public.my_cos()));
create policy csa_items_r on public.csa_items for select using (company_id in (select public.grc_cos('read')));
create policy csa_campaigns_mine on public.csa_campaigns for select using (id in (select i.campaign_id from public.csa_items i where i.owner_user = (select auth.uid())));
grant select (id, company_id, campaign_id, control_id, owner_user, answer, comment, file_name, answered_at, answered_by_name, review, review_note, reviewed_by_name, reviewed_at) on public.csa_items to authenticated;
-- the data columns of files are read through their functions only
revoke select on public.vendor_q_files from authenticated;
create policy vendor_q_files_r on public.vendor_q_files for select using (company_id in (select public.grc_cos('read')));
grant select (id, company_id, vq_id, kind, ref, issued_on, expires_on, name, mime, status, cert_id, decided_by_name, on_date) on public.vendor_q_files to authenticated;
-- the files kept in rows count in the company's storage
do $$ declare d text := pg_get_functiondef('public.company_files_bytes(uuid)'::regprocedure); a text := 'union all select company_id, size from public.audit_evidence'; begin
  if position('public.vendor_q_files' in d) = 0 then
    if position(a in d) = 0 then raise exception '0335: storage anchor not found'; end if;
    execute replace(d, a, a || '
    union all select company_id, length(data)::bigint * 3 / 4 from public.vendor_q_files   -- 0335
    union all select company_id, length(file_data)::bigint * 3 / 4 from public.csa_items where file_data is not null');
  end if; end $$;
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('bsc_view','bsc_link_set','strat_review_save','strat_review_issue','strat_review_to_meeting','loss_sources','loss_report',
      'vendor_q_file','vendor_q_file_decide','csa_start','csa_mine','csa_answer','csa_review','csa_file','csa_close','csa_view','qms_review_save','qms_review_approve','audit_charter_save','audit_charter_approve',
      'audit_indep_sign','audit_indep_status','audit_qa_review','audit_qa_feedback','audit_qa_mine','it_release_save','it_release_link','it_release_step','it_release_notices','it_alloc_calc','it_alloc_save','it_alloc_decide',
      'dx_summary','auto_my','auto_done','waad_usage') loop
    execute format('revoke all on function %s from public, anon', f); execute format('grant execute on function %s to authenticated', f); end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('vendor_q_upload') loop
    execute format('revoke all on function %s from public', f); execute format('grant execute on function %s to anon, authenticated', f); end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('bsc_guard','loss_guard','capa_review_guard','dx_guard','auto_rules_guard','auto_fire','loss_src_table','c23_patch') loop
    execute format('revoke all on function %s from public, anon, authenticated', f); end loop;
end $$;
drop function public.c23_patch(regprocedure, text[]);
notify pgrst, 'reload schema';
