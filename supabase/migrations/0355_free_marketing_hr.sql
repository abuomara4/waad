-- 0355 — free batch, marketing and HR (builder 1): the job share page's data, pay compared with a salary survey the company bought,
-- marketing e-mail from the company's own mailbox, the public relations register, the content calendar.
-- Nothing here states a law or a market figure: the survey is the company's own file; the duty to hold consent is the company's, Waad keeps
-- the record (0329), checks it again before every message and puts the sender's identity, the word «advertisement» and a link to withdraw in each.
-- Marketing e-mail never leaves from Waad's sender: only from the company's own tested mailbox (company_mail_out, 0332), within its daily limit.

create or replace function public.g55_patch(p_fn regprocedure, p_pairs text[]) returns void language plpgsql set search_path = public as $$
declare src text := pg_get_functiondef(p_fn); i int := 1; n int;
begin
  while i < array_length(p_pairs, 1) loop
    n := (length(src) - length(replace(src, p_pairs[i], ''))) / greatest(length(p_pairs[i]), 1);
    if n = 0 then
      if position(p_pairs[i + 1] in src) = 0 then raise exception '0355: text not found in %: %', p_fn, left(p_pairs[i], 90); end if;
    elsif n > 1 then raise exception '0355: text found % times in %: %', n, p_fn, left(p_pairs[i], 90);
    else src := replace(src, p_pairs[i], p_pairs[i + 1]); end if;
    i := i + 2;
  end loop;
  execute src;
end $$;
revoke all on function public.g55_patch(regprocedure, text[]) from public, anon, authenticated;

-- my companies whose plan holds a section (for the row rules, as a set)
create or replace function public.module_cos(p_module text) returns setof uuid language sql stable security definer set search_path = public as $$
  select m.company_id from public.members m where m.user_id = (select auth.uid()) and public.module_on(m.company_id, p_module)
$$;
revoke all on function public.module_cos(text) from public, anon;
grant execute on function public.module_cos(text) to authenticated;

/* ============================ 1. sharing a published job ============================ */
-- what the share page needs: the opening, the company's name and its public careers address (made on first use, as careers_link_get does).
-- HR and whoever holds the recruitment permission; nothing is sent anywhere.
create or replace function public.job_share(p_opening uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare o public.job_openings; c public.companies; t text;
begin
  select * into o from public.job_openings where id = p_opening;
  if o.id is null or not coalesce(public.has_role(o.company_id, array['owner','admin','hr']) or public.fin_can(o.company_id, 'hr_recruit'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into c from public.companies where id = o.company_id;
  t := c.careers_token;
  if t is null then
    perform public.ro_check(o.company_id);
    t := replace(gen_random_uuid()::text, '-', ''); update public.companies set careers_token = t where id = o.company_id;
  end if;
  return jsonb_build_object('id', o.id, 'title', o.title, 'title_en', o.title_en, 'positions', o.positions, 'description', o.description, 'requirements', o.requirements,
    'live', o.public and o.status = 'open', 'company', c.name, 'company_en', c.name_en, 'city', c.city, 'slug', c.careers_slug, 'token', t,
    'dept', (select d.name from public.departments d where d.id = o.department_id));
end $$;

/* ============================ 2. pay compared with the market ============================ */
create table if not exists public.pay_surveys (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 120),
  survey_date date not null,
  basis text not null default 'total' check (basis in ('basic','total')),   -- what the survey's figures cover: basic pay, or basic + allowances
  note text check (length(note) <= 500),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (company_id, name, survey_date)
);
create table if not exists public.pay_survey_rows (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  survey_id uuid not null references public.pay_surveys(id) on delete cascade,
  label text not null check (length(btrim(label)) between 1 and 160),
  p25 numeric(12,2) check (p25 > 0), median numeric(12,2) not null check (median > 0), p75 numeric(12,2) check (p75 > 0),   -- a month's pay
  grade_id uuid references public.job_grades(id) on delete set null,
  job_title text check (length(job_title) <= 160),
  sort int not null default 0,
  check (grade_id is null or job_title is null),
  check ((p25 is null or p25 <= median) and (p75 is null or p75 >= median))
);
create index if not exists pay_survey_rows_survey on public.pay_survey_rows(survey_id, sort);
create index if not exists pay_survey_rows_co on public.pay_survey_rows(company_id);
create index if not exists pay_survey_rows_grade on public.pay_survey_rows(grade_id);

create or replace function public.pay_survey_need(p_company uuid) returns void language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.pay_read_ok(p_company), false) or not coalesce(public.module_on(p_company, 'hr'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
end $$;
-- one survey row's place in the company: a grade or a job title, each used once in a survey
create or replace function public.pay_survey_row_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  new.label := btrim(new.label); new.job_title := nullif(btrim(coalesce(new.job_title, '')), '');
  if not exists(select 1 from public.pay_surveys s where s.id = new.survey_id and s.company_id = new.company_id) then raise exception 'الدراسة غير موجودة'; end if;
  if new.grade_id is not null and not exists(select 1 from public.job_grades g where g.id = new.grade_id and g.company_id = new.company_id) then raise exception 'الدرجة غير موجودة'; end if;
  if exists(select 1 from public.pay_survey_rows r where r.survey_id = new.survey_id and r.id <> new.id
      and ((new.grade_id is not null and r.grade_id = new.grade_id) or (new.job_title is not null and public.loc_key(r.job_title) = public.loc_key(new.job_title)))) then
    raise exception 'الدرجة أو المسمى مربوط بسطر آخر في الدراسة: %', new.label; end if;
  return new;
end $$;
drop trigger if exists pay_survey_row_guard on public.pay_survey_rows;
create trigger pay_survey_row_guard before insert or update on public.pay_survey_rows for each row execute function public.pay_survey_row_guard();

create or replace function public.pay_survey_save(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare sid uuid; x jsonb; i int := 0; rows_ jsonb := coalesce(p->'rows', '[]');
begin
  perform public.pay_survey_need(p_company);
  if jsonb_typeof(rows_) <> 'array' or jsonb_array_length(rows_) = 0 then raise exception 'لا توجد سطور في الدراسة'; end if;
  if jsonb_array_length(rows_) > 2000 then raise exception 'الدراسة أكثر من 2000 سطر، قسّمها'; end if;
  if nullif(p->>'date', '') is null or (p->>'date')::date > public.riyadh_today() then raise exception 'أدخل تاريخ الدراسة، ولا يكون في المستقبل'; end if;
  begin
    insert into public.pay_surveys(company_id, name, survey_date, basis, note) values (p_company, btrim(coalesce(p->>'name', '')), (p->>'date')::date, coalesce(nullif(p->>'basis', ''), 'total'), nullif(btrim(coalesce(p->>'note', '')), '')) returning id into sid;
  exception when unique_violation then raise exception 'توجد دراسة بالاسم والتاريخ نفسهما';
    when check_violation then raise exception 'أدخل اسم الدراسة'; end;
  for x in select * from jsonb_array_elements(rows_) loop
    i := i + 1;
    begin
      insert into public.pay_survey_rows(company_id, survey_id, label, p25, median, p75, grade_id, job_title, sort)
      values (p_company, sid, x->>'label', nullif(x->>'p25', '')::numeric, nullif(x->>'median', '')::numeric, nullif(x->>'p75', '')::numeric, nullif(x->>'grade', '')::uuid, x->>'title', i);
    exception when check_violation or not_null_violation or invalid_text_representation then raise exception 'السطر % غير صحيح: الوسيط أكبر من صفر، والربيع الأدنى لا يزيد عنه، والأعلى لا يقل عنه', i; end;
  end loop;
  return sid;
end $$;
create or replace function public.pay_survey_map(p_row uuid, p_grade uuid, p_title text) returns void language plpgsql security definer set search_path = public as $$
declare r public.pay_survey_rows;
begin
  select * into r from public.pay_survey_rows where id = p_row;
  perform public.pay_survey_need(r.company_id);
  if p_grade is not null and nullif(btrim(coalesce(p_title, '')), '') is not null then raise exception 'اختر درجة أو مسمى، لا كليهما'; end if;
  update public.pay_survey_rows set grade_id = p_grade, job_title = p_title where id = p_row;
end $$;
create or replace function public.pay_survey_delete(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare s public.pay_surveys;
begin
  select * into s from public.pay_surveys where id = p_id;
  perform public.pay_survey_need(s.company_id);
  delete from public.pay_surveys where id = p_id;
end $$;
-- the employees in service (the caller's branches only) beside the survey row of their job title, else of their grade
create or replace function public.pay_market(p_survey uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare s public.pay_surveys;
begin
  select * into s from public.pay_surveys where id = p_survey;
  perform public.pay_survey_need(s.company_id);
  return jsonb_build_object('survey', to_jsonb(s) - 'created_by', 'rows', coalesce((
    select jsonb_agg(jsonb_build_object('emp', e.id, 'no', e.emp_no, 'name', e.full_name, 'job', e.job_title, 'grade', g.name, 'dept', d.name, 'pay', round(e.pay, 2),
        'row', m.id, 'label', m.label, 'p25', m.p25, 'median', m.median, 'p75', m.p75) order by e.emp_no)
      from (select x.*, x.basic + case when s.basis = 'total' then coalesce(x.housing, 0) + coalesce(x.transport, 0) + public.emp_allow(x.id, public.riyadh_today()) else 0 end pay
              from public.employees x where x.company_id = s.company_id and (x.end_date is null or x.end_date >= public.riyadh_today()) and coalesce(x.pay_basis, 'monthly') = 'monthly'
                and public.emp_branch_ok(s.company_id, x.id)) e
      left join public.job_grades g on g.id = e.grade_id left join public.departments d on d.id = e.department_id
      left join lateral (select r.* from public.pay_survey_rows r where r.survey_id = s.id
          and ((r.job_title is not null and public.loc_key(r.job_title) = public.loc_key(e.job_title)) or (r.grade_id is not null and r.grade_id = e.grade_id))
        order by (r.job_title is not null) desc limit 1) m on true), '[]'));
end $$;

/* ============================ 3. marketing e-mail from the company's own mailbox ============================ */
-- 3.1 the link to withdraw also serves leads and event registrants (0329 made it for customers)
alter table public.mkt_unsub_keys alter column party_id drop not null;
alter table public.mkt_unsub_keys add column if not exists lead_id uuid references public.crm_leads(id) on delete cascade;
alter table public.mkt_unsub_keys add column if not exists reg_id uuid references public.mkt_event_regs(id) on delete cascade;
alter table public.mkt_unsub_keys drop constraint if exists mkt_unsub_keys_one;
alter table public.mkt_unsub_keys add constraint mkt_unsub_keys_one check (num_nonnulls(party_id, lead_id, reg_id) = 1);
create unique index if not exists mkt_unsub_keys_lead on public.mkt_unsub_keys(lead_id) where lead_id is not null;
create unique index if not exists mkt_unsub_keys_reg on public.mkt_unsub_keys(reg_id) where reg_id is not null;
create or replace function public.mkt_key(p_company uuid, p_party uuid, p_lead uuid, p_reg uuid) returns text language plpgsql security definer set search_path = public as $$
declare k text;
begin
  select key into k from public.mkt_unsub_keys where company_id = p_company and (party_id = p_party or lead_id = p_lead or reg_id = p_reg) limit 1;
  if k is null then insert into public.mkt_unsub_keys(company_id, party_id, lead_id, reg_id) values (p_company, p_party, p_lead, p_reg) returning key into k; end if;
  return k;
end $$;
create or replace function public.unsub_view(p_key text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare k public.mkt_unsub_keys; c public.companies;
begin
  if coalesce(p_key, '') !~ '^[0-9a-f]{32}$' then return null; end if;
  select * into k from public.mkt_unsub_keys where key = p_key;
  if not found then return null; end if;
  select * into c from public.companies where id = k.company_id;
  return jsonb_build_object('company', c.name, 'company_en', c.name_en, 'logo', c.logo,
    'now', coalesce((select jsonb_object_agg(x.channel, x.granted) from (select distinct on (m.channel) m.channel, m.granted from public.mkt_consents m
        where m.company_id = k.company_id and (m.party_id = k.party_id or m.lead_id = k.lead_id or m.reg_id = k.reg_id) order by m.channel, m.at desc, m.id desc) x), '{}'));
end $$;
select public.g55_patch('public.unsub_set(text, text[])', array[
  'insert into public.mkt_consents(company_id, party_id, channel, granted, source, evidence, ip, by_user) values (k.company_id, k.party_id, ch,',
  'insert into public.mkt_consents(company_id, party_id, lead_id, reg_id, channel, granted, source, evidence, ip, by_user) values (k.company_id, k.party_id, k.lead_id, k.reg_id, ch,']);

-- 3.2 settings, templates, mailings, recipients
create table if not exists public.mkt_mail_set (
  company_id uuid primary key references public.companies(id) on delete cascade,
  daily_cap int not null default 100 check (daily_cap between 1 and 2000),   -- the company's own limit, below what its e-mail provider allows
  identity text check (length(identity) between 5 and 300),                   -- who is writing: legal name, address or phone, shown in every message
  paused_until timestamptz,                                                   -- the provider refused more for today
  tests_on date, tests_n int not null default 0,
  updated_by uuid, updated_at timestamptz not null default now()
);
create table if not exists public.mkt_mail_templates (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 80),
  subject text not null check (length(btrim(subject)) between 2 and 150 and subject !~ '[\r\n]'),
  body text not null check (length(btrim(body)) between 10 and 8000),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (company_id, name)
);
create table if not exists public.mkt_mailings (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  name text not null check (length(btrim(name)) between 2 and 120),
  subject text not null check (length(btrim(subject)) between 2 and 150 and subject !~ '[\r\n]'),
  body text not null check (length(btrim(body)) between 10 and 8000),
  audience jsonb not null default '{"kind":"customers"}' check (jsonb_typeof(audience) = 'object'),
  campaign_id uuid references public.marketing_campaigns(id) on delete set null,
  status text not null default 'draft' check (status in ('draft','scheduled','sending','done','cancelled')),
  send_at timestamptz, scheduled_by uuid, finished_at timestamptz,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (company_id, no),
  check (status in ('draft','cancelled') or send_at is not null)
);
create index if not exists mkt_mailings_campaign on public.mkt_mailings(campaign_id);
create index if not exists mkt_mailings_due on public.mkt_mailings(send_at) where status in ('scheduled','sending');
create table if not exists public.mkt_mail_rcpts (   -- no grants: the screens read counts only
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  mailing_id uuid not null references public.mkt_mailings(id) on delete cascade,
  party_id uuid references public.parties(id) on delete cascade, lead_id uuid references public.crm_leads(id) on delete cascade, reg_id uuid references public.mkt_event_regs(id) on delete cascade,
  email text not null, name text,
  status text not null default 'waiting' check (status in ('waiting','queued','sent','failed','skipped')),   -- skipped = consent withdrawn before sending, or cancelled
  hard boolean not null default false,                                          -- the address itself was refused: left out of later mailings
  released_at timestamptz, sent_at timestamptz,
  check (num_nonnulls(party_id, lead_id, reg_id) = 1),
  unique (mailing_id, email)
);
create index if not exists mkt_mail_rcpts_co on public.mkt_mail_rcpts(company_id, released_at);
create index if not exists mkt_mail_rcpts_wait on public.mkt_mail_rcpts(mailing_id) where status in ('waiting','queued');
create index if not exists mkt_mail_rcpts_hard on public.mkt_mail_rcpts(company_id, email) where hard;
create index if not exists mkt_mail_rcpts_party on public.mkt_mail_rcpts(party_id);
create index if not exists mkt_mail_rcpts_lead on public.mkt_mail_rcpts(lead_id);
create index if not exists mkt_mail_rcpts_reg on public.mkt_mail_rcpts(reg_id);

-- the marketing screens: the sales or marketing permission, with the sales section in the plan
create or replace function public.mk5_need(p_company uuid) returns void language plpgsql stable security definer set search_path = public as $$
begin
  perform public.sx_mkt(p_company);
  if not coalesce(public.module_on(p_company, 'sales'), false) then raise exception 'هذا القسم غير مشمول في باقة منشأتك' using errcode = '42501'; end if;
end $$;
-- e-mail to many: not a salesperson limited to his own customers
create or replace function public.mk5_mailer(p_company uuid) returns void language plpgsql stable security definer set search_path = public as $$
begin
  perform public.mk5_need(p_company); perform public.ro_check(p_company);
  if p_company in (select public.rep_own_cos()) then raise exception 'الرسائل التسويقية لمدير المبيعات أو التسويق' using errcode = '42501'; end if;
end $$;
-- the addresses that may receive marketing e-mail now: the latest word recorded for the address, whoever's record it sits on, is a consent
create or replace function public.mkt_mail_ok(p_company uuid) returns table(email text) language sql stable security definer set search_path = public as $$
  select x.em from (
    select distinct on (y.em) y.em, y.granted from (
      select lower(btrim(coalesce(pa.email, l.email, r.email))) em, c.granted, c.at, c.id
        from public.mkt_consents c left join public.parties pa on pa.id = c.party_id left join public.crm_leads l on l.id = c.lead_id left join public.mkt_event_regs r on r.id = c.reg_id
       where c.company_id = p_company and c.channel = 'email') y
     where y.em ~ '^[^@\s,;<>"]+@[^@\s,;<>"]+\.[^@\s,;<>"]+$' and length(y.em) <= 200
     order by y.em, y.at desc, y.id desc) x
   where x.granted and not exists(select 1 from public.mkt_mail_rcpts f where f.company_id = p_company and f.email = x.em and f.hard)
$$;
-- who a choice of audience reaches: {matched, rows [{party|lead|reg, email, name}]}, one row per address, consent in force only
create or replace function public.mkt_mail_aud(p_company uuid, p_aud jsonb) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare k text := coalesce(p_aud->>'kind', ''); rl jsonb := '{}'; n int; src jsonb; res jsonb; cid uuid := nullif(p_aud->>'campaign', '')::uuid; eid uuid := nullif(p_aud->>'event', '')::uuid;
begin
  if k in ('customers','segment') then
    if k = 'segment' then
      select s.rules into rl from public.mkt_segments s where s.id = nullif(p_aud->>'segment', '')::uuid and s.company_id = p_company;
      if rl is null then raise exception 'اختر شريحة محفوظة'; end if;
    end if;
    n := (public.seg_members(p_company, rl)->>'count')::int;
    src := public.seg_members(p_company, case when rl ? 'consent' then rl else rl || '{"consent":"email"}' end);
    if (src->>'count')::int > 5000 then raise exception 'الجمهور أكثر من 5000 شخص، قسّمه إلى شرائح أصغر'; end if;
    src := (select jsonb_agg(jsonb_build_object('party', x->>'id', 'email', x->>'email', 'name', x->>'name')) from jsonb_array_elements(src->'rows') x);
  elsif k = 'leads' then
    if cid is not null and not exists(select 1 from public.marketing_campaigns where id = cid and company_id = p_company) then raise exception 'الحملة غير موجودة'; end if;
    select count(*), jsonb_agg(jsonb_build_object('lead', l.id, 'email', l.email, 'name', coalesce(l.contact_name, l.prospect))) into n, src
      from public.crm_leads l where l.company_id = p_company and l.stage not in ('won','lost') and (cid is null or l.campaign_id = cid);
  elsif k = 'event' then
    if not exists(select 1 from public.mkt_events where id = eid and company_id = p_company) then raise exception 'اختر الفعالية'; end if;
    select count(*), jsonb_agg(jsonb_build_object('reg', r.id, 'email', r.email, 'name', r.name)) into n, src from public.mkt_event_regs r where r.event_id = eid and r.status <> 'cancelled';
  else raise exception 'اختر الجمهور'; end if;
  select coalesce(jsonb_agg(to_jsonb(z)), '[]') into res from (
    select distinct on (lower(btrim(x->>'email'))) x->>'party' party, x->>'lead' lead, x->>'reg' reg, lower(btrim(x->>'email')) email, x->>'name' name
      from jsonb_array_elements(coalesce(src, '[]')) x where lower(btrim(x->>'email')) in (select o.email from public.mkt_mail_ok(p_company) o) order by lower(btrim(x->>'email'))) z;
  if jsonb_array_length(res) > 5000 then raise exception 'الجمهور أكثر من 5000 شخص، قسّمه إلى شرائح أصغر'; end if;
  return jsonb_build_object('matched', coalesce(n, 0), 'rows', res);
end $$;
create or replace function public.mkt_mail_count(p_company uuid, p_aud jsonb) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  perform public.mk5_need(p_company);
  if p_company in (select public.rep_own_cos()) then raise exception 'الرسائل التسويقية لمدير المبيعات أو التسويق' using errcode = '42501'; end if;
  r := public.mkt_mail_aud(p_company, p_aud);
  return jsonb_build_object('matched', r->'matched', 'sendable', jsonb_array_length(r->'rows'),
    'cap', coalesce((select s.daily_cap from public.mkt_mail_set s where s.company_id = p_company), 100));
end $$;
create or replace function public.mkt_mail_set_save(p_company uuid, p jsonb) returns void language plpgsql security definer set search_path = public as $$
declare own boolean := coalesce(public.has_role(p_company, array['owner','admin']), false);
begin
  perform public.mk5_mailer(p_company);
  if p ? 'cap' and not own then raise exception 'الحد اليومي للمالك أو مدير النظام' using errcode = '42501'; end if;
  insert into public.mkt_mail_set(company_id) values (p_company) on conflict (company_id) do nothing;
  update public.mkt_mail_set set daily_cap = coalesce(nullif(p->>'cap', '')::int, daily_cap),
    identity = coalesce(nullif(btrim(coalesce(p->>'identity', '')), ''), identity)   -- changed, never emptied: messages waiting need it
    , updated_by = (select auth.uid()), updated_at = now() where company_id = p_company;
exception when check_violation then raise exception 'الحد اليومي من 1 إلى 2000، وتعريف المرسل من 5 إلى 300 حرف';
end $$;
create or replace function public.mkt_mailing_save(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare mid uuid := nullif(p->>'id', '')::uuid; m public.mkt_mailings; cp uuid := nullif(p->>'campaign', '')::uuid; a jsonb := coalesce(p->'audience', '{}');
begin
  perform public.mk5_mailer(p_company);
  if cp is not null and not exists(select 1 from public.marketing_campaigns where id = cp and company_id = p_company) then raise exception 'الحملة غير موجودة'; end if;
  perform public.mkt_mail_aud(p_company, a);   -- the choice must be complete and the company's own
  if mid is null then
    insert into public.mkt_mailings(company_id, no, name, subject, body, audience, campaign_id)
    values (p_company, public.next_doc_no(p_company, 'EM'), btrim(p->>'name'), btrim(p->>'subject'), btrim(p->>'body'), a, cp) returning id into mid;
  else
    select * into m from public.mkt_mailings where id = mid and company_id = p_company for update;
    if m.id is null then raise exception 'الرسالة غير موجودة'; end if;
    if m.status <> 'draft' then raise exception 'لا تُعدّل رسالة جُدولت، انسخها إلى رسالة جديدة'; end if;
    update public.mkt_mailings set name = btrim(p->>'name'), subject = btrim(p->>'subject'), body = btrim(p->>'body'), audience = a, campaign_id = cp, updated_at = now() where id = mid;
  end if;
  return mid;
exception when check_violation or not_null_violation then raise exception 'أكمل الاسم والعنوان (حتى 150 حرفا) والنص (من 10 إلى 8000 حرف)';
end $$;
-- what every message needs before anything leaves
create or replace function public.mkt_mail_ready_x(p_company uuid) returns void language plpgsql stable security definer set search_path = public as $$
begin
  if not public.company_mail_ready(p_company) then raise exception 'اربط بريد المنشأة أولا من الإعدادات، وانتظر نجاح رسالة الاختبار. الرسائل التسويقية لا تخرج من بريد وعد'; end if;
  if not exists(select 1 from public.mkt_mail_set s where s.company_id = p_company and s.identity is not null) then raise exception 'اكتب تعريف المرسل في إعدادات الإرسال: يظهر في كل رسالة'; end if;
end $$;
create or replace function public.mkt_mailing_test(p_id uuid) returns text language plpgsql security definer set search_path = public as $$
declare m public.mkt_mailings; me text; d date := public.riyadh_today();
begin
  select * into m from public.mkt_mailings where id = p_id;
  perform public.mk5_mailer(m.company_id);
  perform public.mkt_mail_ready_x(m.company_id);
  select u.email into me from auth.users u where u.id = (select auth.uid());
  if me is null then raise exception 'لا يوجد بريد في حسابك'; end if;
  update public.mkt_mail_set set tests_n = case when tests_on = d then tests_n + 1 else 1 end, tests_on = d where company_id = m.company_id and (tests_on is distinct from d or tests_n < 10);
  if not found then raise exception 'وصلت إلى 10 رسائل اختبار اليوم'; end if;
  insert into public.mail_outbox(company_id, kind, to_email, ref_id, payload) values (m.company_id, 'mkt', me, m.id, '{"test":true}');
  return me;
end $$;
create or replace function public.mkt_mailing_schedule(p_id uuid, p_at timestamptz default null) returns int language plpgsql security definer set search_path = public as $$
declare m public.mkt_mailings; r jsonb; n int;
begin
  select * into m from public.mkt_mailings where id = p_id for update;
  perform public.mk5_mailer(m.company_id);
  if m.status <> 'draft' then raise exception 'جُدولت هذه الرسالة من قبل'; end if;
  perform public.mkt_mail_ready_x(m.company_id);
  if p_at is not null and (p_at < now() - interval '5 minutes' or p_at > now() + interval '1 year') then raise exception 'اختر وقتا قادما خلال سنة'; end if;
  r := public.mkt_mail_aud(m.company_id, m.audience);
  insert into public.mkt_mail_rcpts(company_id, mailing_id, party_id, lead_id, reg_id, email, name)
  select m.company_id, m.id, (x->>'party')::uuid, (x->>'lead')::uuid, (x->>'reg')::uuid, x->>'email', left(x->>'name', 120) from jsonb_array_elements(r->'rows') x;
  get diagnostics n = row_count;
  if n = 0 then raise exception 'لا يوجد في هذا الجمهور من وافق على التسويق بالبريد'; end if;
  update public.mkt_mailings set status = 'scheduled', send_at = coalesce(p_at, now()), scheduled_by = (select auth.uid()), updated_at = now() where id = m.id;
  return n;
end $$;
create or replace function public.mkt_mailing_cancel(p_id uuid) returns int language plpgsql security definer set search_path = public as $$
declare m public.mkt_mailings; n int;
begin
  select * into m from public.mkt_mailings where id = p_id for update;
  perform public.mk5_mailer(m.company_id);
  if m.status not in ('draft','scheduled','sending') then raise exception 'انتهت هذه الرسالة'; end if;
  delete from public.mail_outbox o where o.kind = 'mkt' and o.status = 'queued' and (o.ref_id = m.id or o.ref_id in (select id from public.mkt_mail_rcpts where mailing_id = m.id));
  update public.mkt_mail_rcpts set status = 'skipped' where mailing_id = m.id and status in ('waiting','queued');
  get diagnostics n = row_count;
  update public.mkt_mailings set status = 'cancelled', finished_at = now(), updated_at = now() where id = m.id;
  return n;
end $$;
-- the screen: the mailbox's state, the settings and every mailing with its counts (never the addresses)
create or replace function public.mkt_mail_home(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare s public.mkt_mail_set; d0 timestamptz := (public.riyadh_today()::timestamp at time zone 'Asia/Riyadh');
begin
  perform public.mk5_need(p_company);
  select * into s from public.mkt_mail_set where company_id = p_company;
  return jsonb_build_object('ready', public.company_mail_ready(p_company), 'box', (select jsonb_build_object('email', b.email, 'status', case when b.enabled then b.status else 'off' end) from public.company_mail_out b where b.company_id = p_company),
    'cap', coalesce(s.daily_cap, 100), 'identity', s.identity, 'paused', case when s.paused_until > now() then s.paused_until end,
    'today', (select count(*) from public.mkt_mail_rcpts r where r.company_id = p_company and r.released_at >= d0 and r.status <> 'skipped'),
    'consented', (select count(*) from public.mkt_mail_ok(p_company)),
    'rep', p_company in (select public.rep_own_cos()),
    'mailings', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'no', m.no, 'name', m.name, 'subject', m.subject, 'body', m.body, 'audience', m.audience, 'campaign', m.campaign_id, 'status', m.status,
        'send_at', m.send_at, 'finished_at', m.finished_at, 'total', c.total, 'waiting', c.waiting, 'sent', c.sent, 'failed', c.failed, 'skipped', c.skipped, 'unsub', c.unsub) order by m.created_at desc)
      from (select * from public.mkt_mailings where company_id = p_company order by created_at desc limit 300) m
      cross join lateral (select count(*) total, count(*) filter (where r.status in ('waiting','queued')) waiting, count(*) filter (where r.status = 'sent') sent, count(*) filter (where r.status = 'failed') failed,
          count(*) filter (where r.status = 'skipped') skipped,
          -- withdrew by the link after this message, and no later message had reached the same person before that
          count(*) filter (where r.status = 'sent' and exists(select 1 from public.mkt_consents w where w.company_id = p_company and w.channel = 'email' and not w.granted and w.source = 'link' and w.at >= r.sent_at
              and (w.party_id = r.party_id or w.lead_id = r.lead_id or w.reg_id = r.reg_id)
              and not exists(select 1 from public.mkt_mail_rcpts r2 where r2.company_id = p_company and r2.status = 'sent' and r2.sent_at > r.sent_at and r2.sent_at <= w.at
                and (r2.party_id = r.party_id or r2.lead_id = r.lead_id or r2.reg_id = r.reg_id)))) unsub
        from public.mkt_mail_rcpts r where r.mailing_id = m.id) c), '[]'));
end $$;

-- 3.3 the outbox: its own kind, never taken by the job that sends Waad's link e-mails
do $$
declare d text; k text[];
begin
  select pg_get_constraintdef(c.oid) into d from pg_constraint c where c.conrelid = 'public.mail_outbox'::regclass and c.conname = 'mail_outbox_kind_check';
  k := coalesce(case when d ~ '\{[a-z_,]+\}' then string_to_array(substring(d from '\{([a-z_,]+)\}'), ',') else array(select (regexp_matches(d, '''([a-z_]+)''', 'g'))[1]) end, '{}');
  if cardinality(k) < 5 then raise exception '0355: mail_outbox kinds not read (%)', d; end if;
  k := array(select distinct x from unnest(k || array['mkt']) x order by 1);
  alter table public.mail_outbox drop constraint if exists mail_outbox_kind_check;
  execute format('alter table public.mail_outbox add constraint mail_outbox_kind_check check (kind = any (%L::text[]))', k);
end $$;
select public.g55_patch('public.mail_outbox_due()', array['and o.kind <> ''payslip''', 'and o.kind not in (''payslip'', ''mkt'')']);
-- may this company's marketing e-mail leave now
create or replace function public.mkt_mail_open(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.company_mail_ready(p_company) and public.module_on(p_company, 'sales') and not public.co_readonly(p_company)
    and not exists(select 1 from public.mkt_mail_set s where s.company_id = p_company and s.paused_until > now()), false)
$$;
create or replace function public.mkt_mail_left(p_company uuid) returns int language sql stable security definer set search_path = public as $$
  select greatest(0, coalesce((select s.daily_cap from public.mkt_mail_set s where s.company_id = p_company), 100)
    - (select count(*)::int from public.mkt_mail_rcpts r where r.company_id = p_company and r.status <> 'skipped' and r.released_at >= (public.riyadh_today()::timestamp at time zone 'Asia/Riyadh')))
$$;
create or replace function public.mkt_mail_waiting() returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.mail_outbox o where o.kind = 'mkt' and o.status = 'queued' and public.mkt_mail_open(o.company_id))
      or exists(select 1 from public.mkt_mailings m where m.status in ('scheduled','sending') and m.send_at <= now() and public.mkt_mail_open(m.company_id) and public.mkt_mail_left(m.company_id) > 0)
$$;
select public.g55_patch('public.job_work_due()', array['if exists(select 1 from public.mail_outbox o where o.status = ''queued'') then return true; end if;',
  'if exists(select 1 from public.mail_outbox o where o.status = ''queued'' and o.kind <> ''mkt'') then return true; end if;
  if public.mkt_mail_waiting() then return true; end if;']);
create or replace function public.mkt_mail_close(p_company uuid) returns void language sql security definer set search_path = public as $$
  update public.mkt_mailings m set status = 'done', finished_at = now(), updated_at = now()
   where m.company_id = p_company and m.status in ('scheduled','sending') and m.send_at <= now() and not exists(select 1 from public.mkt_mail_rcpts r where r.mailing_id = m.id and r.status in ('waiting','queued'))
$$;
-- the notify job: release what the day's limit allows, the consent checked again, then everything waiting to leave with the company's mailbox
create or replace function public.mkt_mail_due(p_run int default 40) returns jsonb language plpgsql security definer set search_path = public as $$
declare c uuid; n int;
begin
  for c in select distinct m.company_id from public.mkt_mailings m where m.status in ('scheduled','sending') and m.send_at <= now() loop
    continue when not public.mkt_mail_open(c);
    with gone as (update public.mkt_mail_rcpts r set status = 'skipped' from public.mkt_mailings m
        where m.id = r.mailing_id and m.company_id = c and m.status in ('scheduled','sending') and m.send_at <= now() and r.status in ('waiting','queued')
          and r.email not in (select k.email from public.mkt_mail_ok(c) k) returning r.id)
    delete from public.mail_outbox o using gone where o.kind = 'mkt' and o.ref_id = gone.id;
    n := least(public.mkt_mail_left(c), greatest(p_run, 1));
    if n > 0 then
      with pick as (select r.id, r.email from public.mkt_mail_rcpts r join public.mkt_mailings m on m.id = r.mailing_id
            where m.company_id = c and m.status in ('scheduled','sending') and m.send_at <= now() and r.status = 'waiting' order by m.send_at, r.id limit n for update of r skip locked),
        q as (insert into public.mail_outbox(company_id, kind, to_email, ref_id, payload) select c, 'mkt', pick.email, pick.id, '{}'::jsonb from pick returning ref_id)
      update public.mkt_mail_rcpts r set status = 'queued', released_at = now() from q where r.id = q.ref_id;
      update public.mkt_mailings m set status = 'sending' where m.company_id = c and m.status = 'scheduled' and m.send_at <= now();
    end if;
    perform public.mkt_mail_close(c);
  end loop;
  return coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'to', o.to_email, 'company_id', o.company_id, 'sender', public.company_mail_sender(o.company_id), 'company', co.name, 'company_en', co.name_en,
      'identity', s.identity, 'subject', m.subject, 'body', m.body, 'name', r.name, 'test', r.id is null, 'key', case when r.id is not null then public.mkt_key(o.company_id, r.party_id, r.lead_id, r.reg_id) end) order by o.company_id, o.created_at)
    from public.mail_outbox o left join public.mkt_mail_rcpts r on r.id = o.ref_id and r.status = 'queued'
    join public.mkt_mailings m on m.id = coalesce(r.mailing_id, o.ref_id) join public.companies co on co.id = o.company_id join public.mkt_mail_set s on s.company_id = o.company_id and s.identity is not null
   where o.kind = 'mkt' and o.status = 'queued' and public.mkt_mail_open(o.company_id)), '[]');
end $$;
-- the result of one attempt: sent, refused for good (the address), or tried again up to 5 times. Finished rows leave the outbox.
create or replace function public.mkt_mail_done(p_id uuid, p_ok boolean, p_hard boolean default false) returns void language plpgsql security definer set search_path = public as $$
declare o public.mail_outbox; fin boolean;
begin
  select * into o from public.mail_outbox where id = p_id and kind = 'mkt' for update;
  if o.id is null then return; end if;
  fin := coalesce(p_ok, false) or coalesce(p_hard, false) or o.attempts + 1 >= 5;
  if fin then
    update public.mkt_mail_rcpts set status = case when p_ok then 'sent' else 'failed' end, sent_at = case when p_ok then now() end, hard = not coalesce(p_ok, false) and coalesce(p_hard, false) where id = o.ref_id;
    delete from public.mail_outbox where id = o.id;
  else update public.mail_outbox set attempts = attempts + 1 where id = o.id; end if;
  perform public.mkt_mail_close(o.company_id);
end $$;
-- the provider refuses more messages for now: the rest wait for tomorrow morning, no attempt is counted
create or replace function public.mkt_mail_hold(p_company uuid) returns void language sql security definer set search_path = public as $$
  update public.mkt_mail_set set paused_until = ((public.riyadh_today() + 1)::timestamp + interval '8 hours') at time zone 'Asia/Riyadh' where company_id = p_company
$$;

/* ============================ 4. public relations register ============================ */
create table if not exists public.pr_releases (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  title text not null check (length(btrim(title)) between 3 and 200),
  body text not null default '' check (length(body) <= 20000),
  contact text check (length(contact) <= 300),                       -- the name and phone or e-mail for journalists
  planned_on date,
  status text not null default 'draft' check (status in ('draft','review','approved','published')),
  campaign_id uuid references public.marketing_campaigns(id) on delete set null,
  written_by uuid default auth.uid(), approved_by uuid, approved_at timestamptz, back_note text check (length(back_note) <= 500),
  published_on date, url text check (url is null or (url ~ '^https?://' and length(url) <= 500)),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (company_id, no), check (status <> 'published' or published_on is not null)
);
create index if not exists pr_releases_campaign on public.pr_releases(campaign_id);
create table if not exists public.pr_contacts (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 120), outlet text check (length(outlet) <= 120), role text check (length(role) <= 80), beat text check (length(beat) <= 120),
  email text check (email is null or (email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' and length(email) <= 200)), phone text check (length(phone) <= 30), note text check (length(note) <= 500),
  active boolean not null default true, created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index if not exists pr_contacts_co on public.pr_contacts(company_id, name);
create table if not exists public.pr_coverage (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  outlet text not null check (length(btrim(outlet)) between 2 and 120), title text not null check (length(btrim(title)) between 2 and 300),
  covered_on date not null default public.riyadh_today(), url text check (url is null or (url ~ '^https?://' and length(url) <= 1000)),
  tone text not null default 'neutral' check (tone in ('positive','neutral','negative')),
  release_id uuid references public.pr_releases(id) on delete set null, contact_id uuid references public.pr_contacts(id) on delete set null,
  note text check (length(note) <= 1000), created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index if not exists pr_coverage_co on public.pr_coverage(company_id, covered_on desc);
create index if not exists pr_coverage_release on public.pr_coverage(release_id);
create index if not exists pr_coverage_contact on public.pr_coverage(contact_id);
create table if not exists public.pr_followups (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  contact_id uuid not null references public.pr_contacts(id) on delete cascade, release_id uuid references public.pr_releases(id) on delete set null,
  due_on date not null, what text not null check (length(btrim(what)) between 2 and 300), owner_id uuid default auth.uid(),
  done_at timestamptz, result text check (length(result) <= 500), created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index if not exists pr_followups_due on public.pr_followups(company_id, due_on) where done_at is null;
create index if not exists pr_followups_contact on public.pr_followups(contact_id);
create index if not exists pr_followups_release on public.pr_followups(release_id);
create table if not exists public.pr_files (   -- a coverage's clipping or a release's attachment
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  coverage_id uuid references public.pr_coverage(id) on delete cascade, release_id uuid references public.pr_releases(id) on delete cascade,
  file_name text not null check (length(file_name) between 1 and 200), mime text not null, size int not null default 0,
  data text check (data is null or length(data) <= 7500000), path text,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  check (num_nonnulls(coverage_id, release_id) = 1)
);
create index if not exists pr_files_cov on public.pr_files(coverage_id);
create index if not exists pr_files_rel on public.pr_files(release_id);
create index if not exists pr_files_co on public.pr_files(company_id);
create unique index if not exists pr_files_path on public.pr_files(path) where path is not null;
create index if not exists pr_files_to_move on public.pr_files(id) where data is not null;

-- every link points inside the same company; a person named is one of its members
create or replace function public.pr_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare j jsonb := to_jsonb(new);
begin
  if tg_op = 'UPDATE' and new.company_id is distinct from old.company_id then raise exception 'لا تتغير منشأة السجل'; end if;
  if j->>'release_id' is not null and not exists(select 1 from public.pr_releases x where x.id = (j->>'release_id')::uuid and x.company_id = new.company_id) then raise exception 'البيان غير موجود'; end if;
  if j->>'contact_id' is not null and not exists(select 1 from public.pr_contacts x where x.id = (j->>'contact_id')::uuid and x.company_id = new.company_id) then raise exception 'جهة الاتصال غير موجودة'; end if;
  if j->>'coverage_id' is not null and not exists(select 1 from public.pr_coverage x where x.id = (j->>'coverage_id')::uuid and x.company_id = new.company_id) then raise exception 'التغطية غير موجودة'; end if;
  if j->>'owner_id' is not null and (tg_op = 'INSERT' or j->>'owner_id' is distinct from to_jsonb(old)->>'owner_id')
     and not exists(select 1 from public.members m where m.user_id = (j->>'owner_id')::uuid and m.company_id = new.company_id) then raise exception 'المسؤول ليس من المنشأة'; end if;
  return new;
end $$;
-- who approves a text: the owner or an administrator, or a colleague with the permission who did not write it
create or replace function public.mk5_approver(p_company uuid, p_writer uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.has_role(p_company, array['owner','admin']) or ((public.fin_can(p_company, 'sales') or public.fin_can(p_company, 'mkt')) and (select auth.uid()) is distinct from p_writer), false)
$$;
create or replace function public.pr_release_save(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare rid uuid := nullif(p->>'id', '')::uuid; r public.pr_releases; cp uuid := nullif(p->>'campaign', '')::uuid; ch boolean;
begin
  perform public.mk5_need(p_company);
  if cp is not null and not exists(select 1 from public.marketing_campaigns where id = cp and company_id = p_company) then raise exception 'الحملة غير موجودة'; end if;
  if rid is null then
    insert into public.pr_releases(company_id, no, title, body, contact, planned_on, campaign_id)
    values (p_company, public.next_doc_no(p_company, 'PRS'), btrim(coalesce(p->>'title', '')), coalesce(p->>'body', ''), nullif(btrim(coalesce(p->>'contact', '')), ''), nullif(p->>'planned_on', '')::date, cp) returning id into rid;
    return rid;
  end if;
  select * into r from public.pr_releases where id = rid and company_id = p_company for update;
  if r.id is null then raise exception 'البيان غير موجود'; end if;
  if r.status = 'published' then raise exception 'البيان منشور، ولا يتغير نصه'; end if;
  ch := (btrim(coalesce(p->>'title', '')), coalesce(p->>'body', ''), nullif(btrim(coalesce(p->>'contact', '')), '')) is distinct from (r.title, r.body, r.contact);
  update public.pr_releases set title = btrim(coalesce(p->>'title', '')), body = coalesce(p->>'body', ''), contact = nullif(btrim(coalesce(p->>'contact', '')), ''), planned_on = nullif(p->>'planned_on', '')::date, campaign_id = cp,
    status = case when ch then 'draft' else status end, approved_by = case when not ch then approved_by end, approved_at = case when not ch then approved_at end,   -- a changed text is approved again
    written_by = case when ch then (select auth.uid()) else written_by end, updated_at = now() where id = rid;
  return rid;
exception when check_violation then raise exception 'عنوان البيان من 3 إلى 200 حرف';
end $$;
create or replace function public.pr_release_move(p_id uuid, p_to text, p jsonb default '{}') returns void language plpgsql security definer set search_path = public as $$
declare r public.pr_releases;
begin
  select * into r from public.pr_releases where id = p_id for update;
  perform public.mk5_need(r.company_id);
  if p_to = 'review' and r.status = 'draft' then
    if length(btrim(r.body)) < 20 then raise exception 'اكتب نص البيان أولا'; end if;
    update public.pr_releases set status = 'review', back_note = null, updated_at = now() where id = r.id;
  elsif p_to = 'approved' and r.status = 'review' then
    if not public.mk5_approver(r.company_id, r.written_by) then raise exception 'يعتمد النص المالك أو الإدارة أو زميل غير كاتبه' using errcode = '42501'; end if;
    update public.pr_releases set status = 'approved', approved_by = (select auth.uid()), approved_at = now(), updated_at = now() where id = r.id;
  elsif p_to = 'draft' and r.status in ('review','approved') then
    update public.pr_releases set status = 'draft', approved_by = null, approved_at = null, back_note = nullif(left(btrim(coalesce(p->>'note', '')), 500), ''), updated_at = now() where id = r.id;
  elsif p_to = 'published' and r.status = 'approved' then
    update public.pr_releases set status = 'published', published_on = coalesce(nullif(p->>'on', '')::date, public.riyadh_today()), url = nullif(btrim(coalesce(p->>'url', '')), ''), updated_at = now() where id = r.id;
  else raise exception 'لا ينتقل البيان إلى هذه الحالة الآن'; end if;
exception when check_violation then raise exception 'الرابط يبدأ بـ https://';
end $$;
create or replace function public.pr_release_delete(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare r public.pr_releases;
begin
  select * into r from public.pr_releases where id = p_id;
  perform public.mk5_need(r.company_id);
  if r.status in ('approved','published') then raise exception 'لا يُحذف بيان معتمد أو منشور'; end if;
  delete from public.pr_releases where id = r.id;
end $$;

/* ============================ 5. content and social media calendar ============================ */
create table if not exists public.content_posts (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  title text not null check (length(btrim(title)) between 2 and 160),
  body text not null default '' check (length(body) <= 10000),
  channel text not null check (channel in ('x','instagram','linkedin','snapchat','tiktok','facebook','youtube','whatsapp','website','other')),
  planned_on date, planned_time time,
  owner_id uuid default auth.uid(),
  status text not null default 'idea' check (status in ('idea','draft','review','approved','published')),
  campaign_id uuid references public.marketing_campaigns(id) on delete set null,
  note text check (length(note) <= 1000), back_note text check (length(back_note) <= 500),
  written_by uuid default auth.uid(), approved_by uuid, approved_at timestamptz,
  published_at timestamptz, url text check (url is null or (url ~ '^https?://' and length(url) <= 1000)),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index if not exists content_posts_day on public.content_posts(company_id, planned_on);
create index if not exists content_posts_campaign on public.content_posts(campaign_id);
create or replace function public.content_save(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare i uuid := nullif(p->>'id', '')::uuid; r public.content_posts; cp uuid := nullif(p->>'campaign', '')::uuid; ow uuid := coalesce(nullif(p->>'owner', '')::uuid, (select auth.uid())); ch boolean;
begin
  perform public.mk5_need(p_company);
  if cp is not null and not exists(select 1 from public.marketing_campaigns where id = cp and company_id = p_company) then raise exception 'الحملة غير موجودة'; end if;
  if i is null then
    if not exists(select 1 from public.members where company_id = p_company and user_id = ow) then raise exception 'المسؤول ليس من المنشأة'; end if;
    insert into public.content_posts(company_id, title, body, channel, planned_on, planned_time, owner_id, campaign_id, note, status)
    values (p_company, btrim(coalesce(p->>'title', '')), coalesce(p->>'body', ''), p->>'channel', nullif(p->>'on', '')::date, nullif(p->>'time', '')::time, ow, cp, nullif(btrim(coalesce(p->>'note', '')), ''),
            case when btrim(coalesce(p->>'body', '')) = '' then 'idea' else 'draft' end) returning id into i;
    return i;
  end if;
  select * into r from public.content_posts where id = i and company_id = p_company for update;
  if r.id is null then raise exception 'المنشور غير موجود'; end if;
  if r.status = 'published' then raise exception 'المنشور نُشر، ولا يتغير'; end if;
  if ow is distinct from r.owner_id and not exists(select 1 from public.members where company_id = p_company and user_id = ow) then raise exception 'المسؤول ليس من المنشأة'; end if;
  ch := (btrim(coalesce(p->>'title', '')), coalesce(p->>'body', ''), p->>'channel') is distinct from (r.title, r.body, r.channel);
  update public.content_posts set title = btrim(coalesce(p->>'title', '')), body = coalesce(p->>'body', ''), channel = p->>'channel', planned_on = nullif(p->>'on', '')::date, planned_time = nullif(p->>'time', '')::time,
    owner_id = ow, campaign_id = cp, note = nullif(btrim(coalesce(p->>'note', '')), ''),
    status = case when not ch then status when btrim(coalesce(p->>'body', '')) = '' then 'idea' else 'draft' end,   -- a changed text is approved again
    approved_by = case when not ch then approved_by end, approved_at = case when not ch then approved_at end, written_by = case when ch then (select auth.uid()) else written_by end, updated_at = now() where id = i;
  return i;
exception when check_violation or not_null_violation then raise exception 'أدخل عنوانا من حرفين على الأقل واختر القناة';
end $$;
create or replace function public.content_move(p_id uuid, p_to text, p jsonb default '{}') returns void language plpgsql security definer set search_path = public as $$
declare r public.content_posts;
begin
  select * into r from public.content_posts where id = p_id for update;
  perform public.mk5_need(r.company_id);
  if p_to = 'review' and r.status in ('idea','draft') then
    if length(btrim(r.body)) < 2 then raise exception 'اكتب نص المنشور أولا'; end if;
    update public.content_posts set status = 'review', back_note = null, updated_at = now() where id = r.id;
  elsif p_to = 'approved' and r.status = 'review' then
    if not public.mk5_approver(r.company_id, r.written_by) then raise exception 'يعتمد النص المالك أو الإدارة أو زميل غير كاتبه' using errcode = '42501'; end if;
    update public.content_posts set status = 'approved', approved_by = (select auth.uid()), approved_at = now(), updated_at = now() where id = r.id;
  elsif p_to = 'draft' and r.status in ('review','approved') then
    update public.content_posts set status = 'draft', approved_by = null, approved_at = null, back_note = nullif(left(btrim(coalesce(p->>'note', '')), 500), ''), updated_at = now() where id = r.id;
  elsif p_to = 'published' and r.status = 'approved' then
    update public.content_posts set status = 'published', published_at = now(), url = nullif(btrim(coalesce(p->>'url', '')), ''), updated_at = now() where id = r.id;
  else raise exception 'لا ينتقل المنشور إلى هذه الحالة الآن'; end if;
exception when check_violation then raise exception 'الرابط يبدأ بـ https://';
end $$;
create or replace function public.content_delete(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare r public.content_posts;
begin
  select * into r from public.content_posts where id = p_id;
  perform public.mk5_need(r.company_id);
  if r.status = 'published' then raise exception 'المنشور نُشر، ويبقى في السجل'; end if;
  delete from public.content_posts where id = r.id;
end $$;
-- the bell: texts waiting for my approval, my media follow-ups due
create or replace function public.mk5_todo(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not coalesce(public.fin_can(p_company, 'sales') or public.fin_can(p_company, 'mkt'), false) or not coalesce(public.module_on(p_company, 'sales'), false) then return jsonb_build_object('posts', 0, 'releases', 0, 'follow', 0); end if;
  return jsonb_build_object('posts', (select count(*) from public.content_posts x where x.company_id = p_company and x.status = 'review' and public.mk5_approver(p_company, x.written_by)),
    'releases', (select count(*) from public.pr_releases x where x.company_id = p_company and x.status = 'review' and public.mk5_approver(p_company, x.written_by)),
    'follow', (select count(*) from public.pr_followups x where x.company_id = p_company and x.done_at is null and x.due_on <= public.riyadh_today() and x.owner_id = (select auth.uid())));
end $$;

/* ============================ 6. attachments, rules, the change log, the read-only guard, grants ============================ */
-- the list of file tables grows by one, whatever else it holds
do $$
declare a text[] := public.file_tables();
begin
  if not 'pr_files' = any(a) then
    execute format('create or replace function public.file_tables() returns text[] language sql immutable as %L', 'select ' || quote_literal((a || 'pr_files'::text)::text) || '::text[]');
  end if;
end $$;
select public.g55_patch('public.company_files_bytes(uuid)', array['union all select company_id, size from public.calib_records', 'union all select company_id, size from public.calib_records union all select company_id, size from public.pr_files']);
do $$
declare t text; w text; r text; mk text := 'company_id in (select public.perm_cos(''sales'')) or company_id in (select public.perm_cos(''mkt''))';
  py text := 'company_id in (select public.role_cos(array[''owner'',''admin'',''hr'',''finance''])) or company_id in (select public.perm_cos(''hr_pay''))';
begin
  foreach t in array array['pr_files'] loop
    execute format('drop trigger if exists aa_file_size on public.%I', t); execute format('create trigger aa_file_size before insert or update of data, size, path on public.%I for each row execute function public.file_size_guard()', t);
    execute format('drop trigger if exists ab_file_type on public.%I', t); execute format('create trigger ab_file_type before insert or update of file_name, mime, data on public.%I for each row execute function public.file_type_guard(''file_name'', ''mime'', ''data'')', t);
    execute format('drop trigger if exists files_quota on public.%I', t); execute format('create trigger files_quota before insert or update of data on public.%I for each row execute function public.files_quota_guard()', t);
    execute format('drop trigger if exists zz_file_path_guard on public.%I', t); execute format('create trigger zz_file_path_guard before insert or update of path on public.%I for each row execute function public.file_path_guard()', t);
    execute format('drop trigger if exists file_trash on public.%I', t); execute format('create trigger file_trash after delete on public.%I for each row when (old.path is not null) execute function public.file_trash_add()', t);
  end loop;
  foreach t in array array['pr_contacts','pr_coverage','pr_followups','pr_files'] loop
    execute format('drop trigger if exists pr_guard on public.%I', t); execute format('create trigger pr_guard before insert or update on public.%I for each row execute function public.pr_guard()', t); end loop;
  -- table, who reads ('' = functions only), what the app writes itself
  for t, r, w in values ('pay_surveys', py, ''), ('pay_survey_rows', py, ''), ('mkt_mail_set', '', ''), ('mkt_mail_rcpts', '', ''), ('mkt_mailings', mk, ''), ('mkt_mail_templates', mk, 'insert, update, delete'),
      ('pr_releases', mk, ''), ('content_posts', mk, ''), ('pr_contacts', mk, 'insert, update, delete'), ('pr_coverage', mk, 'insert, update, delete'), ('pr_followups', mk, 'insert, update, delete'), ('pr_files', mk, 'insert, delete') loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    if r <> '' then
      execute format('drop policy if exists %I on public.%I', t || '_r', t);
      execute format('create policy %I on public.%I for select to authenticated using (%s)', t || '_r', t, r); execute format('grant select on public.%I to authenticated', t); end if;
    if w <> '' then
      execute format('drop policy if exists %I on public.%I', t || '_w', t);
      execute format('create policy %I on public.%I for all to authenticated using (%s) with check (%s)', t || '_w', t, r, r); execute format('grant %s on public.%I to authenticated', w, t); end if;
    execute format('drop policy if exists module_lock on public.%I', t);
    if r <> '' then execute format('create policy module_lock on public.%I as restrictive for all to authenticated using (company_id in (select public.module_cos(%L))) with check (company_id in (select public.module_cos(%L)))', t, case when r = py then 'hr' else 'sales' end, case when r = py then 'hr' else 'sales' end); end if;
    execute format('drop trigger if exists a0_ro_guard on public.%I', t);
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
    if t not in ('mkt_mail_rcpts','pay_survey_rows','pr_files') then
      execute format('drop trigger if exists %I on public.%I', 'audit_' || t, t);
      execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_trigger()', 'audit_' || t, t); end if;
  end loop;
end $$;
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('job_share','pay_survey_save','pay_survey_map','pay_survey_delete','pay_market',
      'mkt_mail_count','mkt_mail_set_save','mkt_mailing_save','mkt_mailing_test','mkt_mailing_schedule','mkt_mailing_cancel','mkt_mail_home','pr_release_save','pr_release_move','pr_release_delete',
      'content_save','content_move','content_delete','mk5_todo') loop
    execute format('revoke all on function %s from public, anon', f); execute format('grant execute on function %s to authenticated', f); end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('pay_survey_need','pay_survey_row_guard','mkt_key','mk5_need','mk5_mailer','mkt_mail_ok','mkt_mail_aud',
      'mkt_mail_ready_x','mkt_mail_open','mkt_mail_left','mkt_mail_waiting','mkt_mail_close','mkt_mail_due','mkt_mail_done','mkt_mail_hold','pr_guard','mk5_approver') loop
    execute format('revoke all on function %s from public, anon, authenticated', f); end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'unsub_view' loop
    execute format('revoke all on function %s from public', f); execute format('grant execute on function %s to anon, authenticated', f); end loop;
end $$;
drop function public.g55_patch(regprocedure, text[]);
notify pgrst, 'reload schema';
