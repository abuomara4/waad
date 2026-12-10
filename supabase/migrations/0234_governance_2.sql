-- 0234: governance, second stage (owner's request 2026-12-10, after comparing with Diligent Boards and SAP GRC):
-- * board portal: a body member linked to a Waad login (gov_members.user_id) sees his bodies' meetings, their documents and the
--   resolutions, votes electronically (open or circular resolutions without a meeting), and files his annual disclosure;
-- * electronic voting: the secretariat opens a vote with a closing time, members vote once (for / against / abstain), closing
--   tallies the votes into the resolution; secretaries and observers do not vote;
-- * annual conflict-of-interest disclosures per member;
-- * policies (0035) gain an owner, a version that rises when the text changes (acknowledgements reset as before), a review date,
--   and acknowledgement rates per policy;
-- * the governance alerts add open votes, missing disclosures, policies due for review, risks due for review and overdue audit
--   findings (the risk register and internal audit already exist, 0207).
-- Waad states no legal quorum or voting rule: the company's own articles decide.

alter table public.gov_members add column if not exists user_id uuid;
create index if not exists gov_members_user on public.gov_members(user_id);
alter table public.gov_resolutions alter column meeting_id drop not null;
alter table public.gov_resolutions add column if not exists body_id uuid references public.gov_bodies(id) on delete cascade;
alter table public.gov_resolutions add column if not exists circular boolean not null default false;
alter table public.gov_resolutions add column if not exists vote_status text check (vote_status is null or vote_status in ('open','closed'));
alter table public.gov_resolutions add column if not exists vote_ends timestamptz;
create index if not exists gov_resolutions_body on public.gov_resolutions(body_id);
update public.gov_resolutions r set body_id = m.body_id from public.gov_meetings m where m.id = r.meeting_id and r.body_id is null;

create table if not exists public.gov_docs (
  id uuid primary key default gen_random_uuid(),
  meeting_id uuid not null references public.gov_meetings(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  title text not null check (length(btrim(title)) between 2 and 200),
  file_name text, mime text, data text check (data is null or length(data) <= 7000000),
  created_at timestamptz not null default now()
);
create table if not exists public.gov_votes (
  id uuid primary key default gen_random_uuid(),
  resolution_id uuid not null references public.gov_resolutions(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  member_id uuid not null references public.gov_members(id) on delete cascade,
  vote text not null check (vote in ('for','against','abstain')),
  note text check (length(note) <= 500),
  at timestamptz not null default now(),
  unique (resolution_id, member_id)
);
create table if not exists public.gov_disclosures (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  member_id uuid not null references public.gov_members(id) on delete cascade,
  year int not null check (year between 2000 and 2100),
  has_conflict boolean not null,
  details text check (length(details) <= 4000),
  related_parties text check (length(related_parties) <= 4000),
  signed_name text not null, signed_at timestamptz not null default now(),
  unique (member_id, year)
);
alter table public.policies add column if not exists version int not null default 1;
alter table public.policies add column if not exists owner_name text check (owner_name is null or length(owner_name) <= 150);
alter table public.policies add column if not exists review_due date;
alter table public.policies add column if not exists approved_by_name text;
alter table public.policies add column if not exists approved_at timestamptz;
create index if not exists gov_docs_meeting on public.gov_docs(meeting_id);
create index if not exists gov_docs_co on public.gov_docs(company_id);
create index if not exists gov_votes_res on public.gov_votes(resolution_id);
create index if not exists gov_votes_member on public.gov_votes(member_id);
create index if not exists gov_votes_co on public.gov_votes(company_id);
create index if not exists gov_disclosures_co on public.gov_disclosures(company_id, year);
create index if not exists gov_disclosures_member on public.gov_disclosures(member_id);

-- the bodies the signed-in user sits on (checked once per query)
create or replace function public.my_gov_bodies() returns setof uuid
language sql stable security definer set search_path = public as $$
  select m.body_id from public.gov_members m where m.user_id = (select auth.uid()) and (m.until is null or m.until >= public.riyadh_today())
$$;
revoke all on function public.my_gov_bodies() from public, anon;
grant execute on function public.my_gov_bodies() to authenticated;

alter table public.gov_docs enable row level security;
alter table public.gov_votes enable row level security;
alter table public.gov_disclosures enable row level security;
create policy gov_docs_team on public.gov_docs for all using (company_id in (select public.gov_cos())) with check (company_id in (select public.gov_cos()));
create policy gov_docs_member on public.gov_docs for select using (meeting_id in (select g.id from public.gov_meetings g where g.body_id in (select public.my_gov_bodies())));
create policy gov_votes_team on public.gov_votes for select using (company_id in (select public.gov_cos()));
create policy gov_votes_member on public.gov_votes for select using (resolution_id in (select r.id from public.gov_resolutions r where r.body_id in (select public.my_gov_bodies())));
create policy gov_disclosures_team on public.gov_disclosures for select using (company_id in (select public.gov_cos()));
create policy gov_disclosures_mine on public.gov_disclosures for select using (member_id in (select m.id from public.gov_members m where m.user_id = (select auth.uid())));
-- members read their bodies, meetings and resolutions (the portal)
create policy gov_bodies_member on public.gov_bodies for select using (id in (select public.my_gov_bodies()));
create policy gov_meetings_member on public.gov_meetings for select using (body_id in (select public.my_gov_bodies()));
create policy gov_resolutions_member on public.gov_resolutions for select using (body_id in (select public.my_gov_bodies()));
create policy gov_members_member on public.gov_members for select using (body_id in (select public.my_gov_bodies()));
grant select, insert, update, delete on public.gov_docs to authenticated;
grant select on public.gov_votes, public.gov_disclosures to authenticated;

-- a resolution belongs to a meeting or (circular) to a body of the same company; its body is kept for the portal
create or replace function public.gov_resolutions_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.meeting_id is not null then
    select m.body_id into new.body_id from public.gov_meetings m where m.id = new.meeting_id and m.company_id = new.company_id;
    if new.body_id is null then raise exception 'الاجتماع ليس في منشأتك'; end if;
  elsif new.body_id is null or not exists(select 1 from public.gov_bodies b where b.id = new.body_id and b.company_id = new.company_id) then
    raise exception 'القرار يحتاج اجتماعا أو مجلسا من منشأتك';
  else new.circular := true;
  end if;
  if new.owner_emp is not null and not exists(select 1 from public.employees e where e.id = new.owner_emp and e.company_id = new.company_id) then raise exception 'الموظف ليس في منشأتك'; end if;
  if tg_op = 'INSERT' and (new.no is null or btrim(new.no) = '') then new.no := public.next_doc_no(new.company_id, 'RS'); end if;
  if new.status = 'done' and new.done_on is null then new.done_on := public.riyadh_today(); end if;
  return new;
end $$;
create or replace function public.gov_members_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not exists(select 1 from public.gov_bodies b where b.id = new.body_id and b.company_id = new.company_id) then raise exception 'المجلس أو اللجنة ليس في منشأتك'; end if;
  if new.employee_id is not null and not exists(select 1 from public.employees e where e.id = new.employee_id and e.company_id = new.company_id) then raise exception 'الموظف ليس في منشأتك'; end if;
  if new.user_id is not null and not exists(select 1 from public.members m where m.user_id = new.user_id and m.company_id = new.company_id) then raise exception 'المستخدم ليس في منشأتك'; end if;
  return new;
end $$;
create or replace function public.gov_docs_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not exists(select 1 from public.gov_meetings m where m.id = new.meeting_id and m.company_id = new.company_id) then raise exception 'الاجتماع ليس في منشأتك'; end if;
  return new;
end $$;
drop trigger if exists gov_docs_guard on public.gov_docs;
create trigger gov_docs_guard before insert or update on public.gov_docs for each row execute function public.gov_docs_guard();
-- a policy's version rises when its text changes
create or replace function public.policy_version() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.body is distinct from old.body then new.version := old.version + 1; new.approved_by_name := null; new.approved_at := null; end if;
  return new;
end $$;
drop trigger if exists policy_version on public.policies;
create trigger policy_version before update on public.policies for each row execute function public.policy_version();

-- voting
create or replace function public.gov_vote_open(p_res uuid, p_ends timestamptz) returns void
language plpgsql security definer set search_path = public as $$
declare r public.gov_resolutions;
begin
  select * into r from public.gov_resolutions where id = p_res;
  if not found or r.company_id not in (select public.gov_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.vote_status = 'closed' then raise exception 'أُغلق التصويت على هذا القرار'; end if;
  if p_ends is null or p_ends <= now() then raise exception 'حدد موعد إغلاق التصويت بعد الآن'; end if;
  update public.gov_resolutions set vote_status = 'open', vote_ends = p_ends where id = p_res;
end $$;
create or replace function public.gov_vote_cast(p_res uuid, p_vote text, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare r public.gov_resolutions; m public.gov_members;
begin
  select * into r from public.gov_resolutions where id = p_res;
  if not found or r.vote_status is distinct from 'open' or r.vote_ends < now() then raise exception 'التصويت غير مفتوح'; end if;
  select * into m from public.gov_members where body_id = r.body_id and user_id = (select auth.uid()) and (until is null or until >= public.riyadh_today()) limit 1;
  if not found then raise exception 'لست عضوا في هذا المجلس أو اللجنة' using errcode = '42501'; end if;
  if m.role in ('secretary','observer') then raise exception 'أمين السر والمراقب لا يصوتان'; end if;
  if p_vote not in ('for','against','abstain') then raise exception 'اختر: موافق أو معارض أو ممتنع'; end if;
  insert into public.gov_votes(resolution_id, company_id, member_id, vote, note) values (p_res, r.company_id, m.id, p_vote, nullif(btrim(coalesce(p_note, '')), ''))
  on conflict (resolution_id, member_id) do update set vote = excluded.vote, note = excluded.note, at = now();
end $$;
create or replace function public.gov_vote_close(p_res uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r public.gov_resolutions; f int; a int; b int; eligible int;
begin
  select * into r from public.gov_resolutions where id = p_res for update;
  if not found or r.company_id not in (select public.gov_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.vote_status is distinct from 'open' then raise exception 'التصويت غير مفتوح'; end if;
  select count(*) filter (where vote = 'for'), count(*) filter (where vote = 'against'), count(*) filter (where vote = 'abstain') into f, a, b from public.gov_votes where resolution_id = p_res;
  select count(*) into eligible from public.gov_members where body_id = r.body_id and role not in ('secretary','observer') and (until is null or until >= public.riyadh_today());
  update public.gov_resolutions set vote_status = 'closed', votes_for = f, votes_against = a, votes_abstain = b where id = p_res;
  return jsonb_build_object('for', f, 'against', a, 'abstain', b, 'eligible', eligible, 'not_voted', greatest(eligible - f - a - b, 0));
end $$;

-- annual disclosure by the member himself
create or replace function public.gov_disclose(p_member uuid, p_year int, p_conflict boolean, p_details text, p_related text) returns void
language plpgsql security definer set search_path = public as $$
declare m public.gov_members;
begin
  select * into m from public.gov_members where id = p_member and user_id = (select auth.uid());
  if not found then raise exception 'الإفصاح يقدمه العضو نفسه' using errcode = '42501'; end if;
  if p_conflict and length(btrim(coalesce(p_details, ''))) < 5 then raise exception 'اذكر تفاصيل التعارض'; end if;
  insert into public.gov_disclosures(company_id, member_id, year, has_conflict, details, related_parties, signed_name)
  values (m.company_id, m.id, p_year, p_conflict, nullif(btrim(coalesce(p_details, '')), ''), nullif(btrim(coalesce(p_related, '')), ''), m.name)
  on conflict (member_id, year) do update set has_conflict = excluded.has_conflict, details = excluded.details, related_parties = excluded.related_parties, signed_at = now();
end $$;

-- policies: owner and review date set by HR or the governance team; acknowledgement rates
create or replace function public.policy_meta_set(p_policy uuid, p_owner text, p_review date, p_approve boolean default false) returns void
language plpgsql security definer set search_path = public as $$
declare c uuid;
begin
  select company_id into c from public.policies where id = p_policy;
  if c is null or not (public.has_role(c, array['owner','admin','hr']) or c in (select public.gov_cos())) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.policies set owner_name = nullif(btrim(coalesce(p_owner, '')), ''), review_due = p_review,
         approved_by_name = case when p_approve then public.signer_name(c) else approved_by_name end, approved_at = case when p_approve then now() else approved_at end where id = p_policy;
end $$;
create or replace function public.policy_ack_stats(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare n int;
begin
  if not (public.has_role(p_company, array['owner','admin','hr']) or p_company in (select public.gov_cos())) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select count(*) into n from public.employees where company_id = p_company and (end_date is null or end_date >= public.riyadh_today());
  return coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'title', p.title, 'version', p.version, 'owner', p.owner_name, 'review_due', p.review_due, 'active', p.active,
      'approved_by', p.approved_by_name, 'employees', n,
      'acked', (select count(*) from public.policy_acks a join public.employees e on e.id = a.employee_id where a.policy_id = p.id and (e.end_date is null or e.end_date >= public.riyadh_today()))) order by p.title)
    from public.policies p where p.company_id = p_company), '[]');
end $$;

-- the governance alerts, now with voting, disclosures, policies, risks and audit findings
create or replace function public.gov_alerts(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today(); y int := extract(year from public.riyadh_today())::int;
begin
  if p_company not in (select public.gov_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object(
    'meetings', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'no', m.no, 'body', b.name, 'at', m.at, 'place', m.place) order by m.at)
        from public.gov_meetings m join public.gov_bodies b on b.id = m.body_id
       where m.company_id = p_company and m.status = 'planned' and m.at >= now() - interval '1 day' and m.at < now() + interval '30 days'), '[]'),
    'minutes_missing', (select count(*) from public.gov_meetings where company_id = p_company and status = 'held' and coalesce(btrim(minutes), '') = ''),
    'open', (select count(*) from public.gov_resolutions where company_id = p_company and status in ('open','in_progress')),
    'overdue', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'no', r.no, 'text', left(r.text, 120), 'owner', r.owner_name, 'due', r.due) order by r.due)
        from public.gov_resolutions r where r.company_id = p_company and r.status in ('open','in_progress') and r.due < td), '[]'),
    'due_soon', (select count(*) from public.gov_resolutions where company_id = p_company and status in ('open','in_progress') and due between td and td + 14),
    'terms_ending', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name, 'term_to', b.term_to))
        from public.gov_bodies b where b.company_id = p_company and b.active and b.term_to between td - 30 and td + 90), '[]'),
    'votes_open', (select count(*) from public.gov_resolutions where company_id = p_company and vote_status = 'open'),
    'disclosures_missing', (select count(*) from public.gov_members m join public.gov_bodies b on b.id = m.body_id
       where m.company_id = p_company and b.active and (m.until is null or m.until >= td) and m.role not in ('secretary','observer')
         and not exists(select 1 from public.gov_disclosures d where d.member_id = m.id and d.year = y)),
    'policies_review', (select count(*) from public.policies where company_id = p_company and active and review_due <= td + 30),
    'risks_review', (select count(*) from public.risks where company_id = p_company and status = 'open' and review_on <= td),
    'findings_overdue', (select count(*) from public.audit_findings where company_id = p_company and status <> 'closed' and due < td));
end $$;

revoke all on function public.gov_vote_open(uuid, timestamptz), public.gov_vote_cast(uuid, text, text), public.gov_vote_close(uuid), public.gov_disclose(uuid, int, boolean, text, text),
  public.policy_meta_set(uuid, text, date, boolean), public.policy_ack_stats(uuid) from public, anon;
grant execute on function public.gov_vote_open(uuid, timestamptz), public.gov_vote_cast(uuid, text, text), public.gov_vote_close(uuid), public.gov_disclose(uuid, int, boolean, text, text),
  public.policy_meta_set(uuid, text, date, boolean), public.policy_ack_stats(uuid) to authenticated;
revoke all on function public.gov_docs_guard(), public.policy_version() from public, anon, authenticated;
notify pgrst, 'reload schema';
