-- 0237: «everything digital» (owner's request 2026-12-10), closing the limits left by 0232–0235:
-- 1. inter-company matching by rule: each sales invoice to a sister is matched with the sister's purchase bill carrying its number
--    (supplier_ref), within the group's tolerance, translated to the presentation currency; differences can be marked reviewed;
-- 2. IT service level in working hours (company work days, day start/end, holidays) when the company switches it on;
-- 3. contracts signed electronically by both sides: our signatory signs inside Waad, the other party signs through a private link
--    (name, title, ID/CR number, drawn signature); each signature keeps the SHA-256 of the exact contract text, the time, the IP
--    address and the browser, and a changed text cannot be signed; both signatures → the contract is signed;
-- 4. board documents move to the private file store (up to 15 MB each, like every attachment);
-- 5. external board members without a Waad login use a private link (view, vote, disclose, evaluate); the secretariat issues and
--    revokes it; 6. annual board evaluation; 7. related-party register with the activity found in the books, and an interested
--    member cannot vote on the resolution approving his transaction.

/* ---------- 1. inter-company matching ---------- */
alter table public.company_groups add column if not exists ic_tolerance numeric(14,2) not null default 1 check (ic_tolerance >= 0);
create table if not exists public.group_ic_reviews (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.company_groups(id) on delete cascade,
  seller_id uuid not null references public.companies(id) on delete cascade,
  buyer_id uuid not null references public.companies(id) on delete cascade,
  doc_no text not null,
  note text not null check (length(btrim(note)) between 3 and 500),
  reviewed_by_name text, at timestamptz not null default now(),
  unique (group_id, seller_id, buyer_id, doc_no)
);
create index if not exists group_ic_reviews_seller on public.group_ic_reviews(seller_id);
create index if not exists group_ic_reviews_buyer on public.group_ic_reviews(buyer_id);
alter table public.group_ic_reviews enable row level security;
create policy group_ic_reviews_all on public.group_ic_reviews for all using (group_id in (select public.my_group_ids())) with check (group_id in (select public.my_group_ids()));
grant select, insert, update, delete on public.group_ic_reviews to authenticated;

create or replace function public.group_ic_match(p_group uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare fx jsonb; tol numeric;
begin
  perform public.group_need(p_group);
  fx := public.group_fx_map(p_group, p_to, 'closing');
  select ic_tolerance into tol from public.company_groups where id = p_group;
  return coalesce((select jsonb_agg(x order by x->>'status' desc, x->>'date') from (
    -- every sales invoice to a sister, with the sister's bill carrying its number
    select jsonb_build_object('seller', s.company_id, 'buyer', p.group_company_id, 'doc', s.no, 'date', s.date,
             'invoice', round(s.total * coalesce((fx->>s.company_id::text)::numeric, 1), 2), 'bill_no', b.no,
             'bill', round(b.total * coalesce((fx->>b.company_id::text)::numeric, 1), 2),
             'status', case when rv.id is not null then 'reviewed' when b.id is null then 'missing'
                            when abs(s.total * coalesce((fx->>s.company_id::text)::numeric, 1) - b.total * coalesce((fx->>b.company_id::text)::numeric, 1)) <= tol then 'matched' else 'amount' end,
             'note', rv.note) x
      from public.sales_invoices s
      join public.companies sc on sc.id = s.company_id and sc.group_id = p_group
      join public.parties p on p.id = s.party_id and p.group_company_id is not null
      join public.companies bc on bc.id = p.group_company_id and bc.group_id = p_group
      left join lateral (select bb.* from public.purchase_bills bb join public.parties bp on bp.id = bb.party_id and bp.group_company_id = s.company_id
                          where bb.company_id = p.group_company_id and bb.status = 'posted' and upper(btrim(coalesce(bb.supplier_ref, ''))) = upper(btrim(s.no)) limit 1) b on true
      left join public.group_ic_reviews rv on rv.group_id = p_group and rv.seller_id = s.company_id and rv.buyer_id = p.group_company_id and rv.doc_no = s.no
     where s.status = 'posted' and s.doc_type = 'invoice' and s.date between p_from and p_to
       and coalesce(public.group_pct_at(p_group, s.company_id, s.date), 1) > 0 and coalesce(public.group_pct_at(p_group, p.group_company_id, s.date), 1) > 0
    union all
    -- bills from a sister whose number matches no invoice of that sister
    select jsonb_build_object('seller', bp.group_company_id, 'buyer', b.company_id, 'doc', coalesce(b.supplier_ref, ''), 'date', b.date, 'invoice', null, 'bill_no', b.no,
             'bill', round(b.total * coalesce((fx->>b.company_id::text)::numeric, 1), 2), 'status', case when rv.id is not null then 'reviewed' else 'orphan' end, 'note', rv.note)
      from public.purchase_bills b
      join public.companies bc on bc.id = b.company_id and bc.group_id = p_group
      join public.parties bp on bp.id = b.party_id and bp.group_company_id is not null
      join public.companies sc on sc.id = bp.group_company_id and sc.group_id = p_group
      left join public.group_ic_reviews rv on rv.group_id = p_group and rv.seller_id = bp.group_company_id and rv.buyer_id = b.company_id and rv.doc_no = coalesce(b.supplier_ref, b.no)
     where b.status = 'posted' and b.date between p_from and p_to
       and not exists(select 1 from public.sales_invoices s where s.company_id = bp.group_company_id and upper(btrim(s.no)) = upper(btrim(coalesce(b.supplier_ref, ''))))
       and coalesce(public.group_pct_at(p_group, b.company_id, b.date), 1) > 0 and coalesce(public.group_pct_at(p_group, bp.group_company_id, b.date), 1) > 0) z), '[]');
end $$;
create or replace function public.group_ic_settings(p_group uuid, p_tolerance numeric) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.group_need(p_group);
  if p_tolerance is null or p_tolerance < 0 then raise exception 'حد الفرق المقبول صفر أو أكثر'; end if;
  update public.company_groups set ic_tolerance = round(p_tolerance, 2) where id = p_group;
end $$;

/* ---------- 2. IT working hours ---------- */
alter table public.it_settings add column if not exists use_hours boolean not null default false;
alter table public.it_settings add column if not exists day_start time not null default '08:00';
alter table public.it_settings add column if not exists day_end time not null default '17:00';
alter table public.it_settings add column if not exists work_days int[] not null default '{0,1,2,3,4}';
alter table public.it_settings drop constraint if exists it_settings_hours_check;
alter table public.it_settings add constraint it_settings_hours_check check (day_end > day_start and array_length(work_days, 1) between 1 and 7);
-- add working hours to a moment (Riyadh time, the company's work days, its public holidays)
create or replace function public.it_add_work(p_company uuid, p_start timestamptz, p_hours numeric) returns timestamptz
language plpgsql stable security definer set search_path = public as $$
declare st public.it_settings; t timestamp := p_start at time zone 'Asia/Riyadh'; d date; ws timestamp; we timestamp; secs numeric := p_hours * 3600; av numeric; n int := 0;
begin
  select * into st from public.it_settings where company_id = p_company;
  if not found or not st.use_hours then return p_start + make_interval(secs => p_hours * 3600); end if;
  loop
    n := n + 1; exit when n > 800;
    d := t::date;
    if extract(dow from d)::int = any(st.work_days) and not exists(select 1 from public.holidays h where h.company_id = p_company and h.day = d) then
      ws := d + st.day_start; we := d + st.day_end;
      if t < ws then t := ws; end if;
      if t < we then
        av := extract(epoch from we - t);
        if av >= secs then return (t + make_interval(secs => secs)) at time zone 'Asia/Riyadh'; end if;
        secs := secs - av;
      end if;
    end if;
    t := (d + 1)::timestamp;
  end loop;
  return p_start + make_interval(secs => p_hours * 3600);
end $$;
-- the target of a ticket in working time: under a day → the same hours; whole days → working days
create or replace function public.it_due_trg() returns trigger language plpgsql security definer set search_path = public as $$
declare st public.it_settings; dur interval; h numeric; daily numeric;
begin
  select * into st from public.it_settings where company_id = new.company_id;
  if not found or not st.use_hours then return new; end if;
  if tg_op = 'UPDATE' and not (old.status = 'pending_approval' and new.status = 'open') then return new; end if;
  dur := case when tg_op = 'INSERT' then new.due_at - now() else old.due_at - old.created_at end;
  daily := extract(epoch from st.day_end - st.day_start) / 3600;
  h := case when dur < interval '20 hours' then extract(epoch from dur) / 3600 else round(extract(epoch from dur) / 86400) * daily end;
  new.due_at := public.it_add_work(new.company_id, now(), greatest(h, 0.25));
  return new;
end $$;
drop trigger if exists it_due_trg on public.it_tickets;
create trigger it_due_trg before insert or update of status on public.it_tickets for each row execute function public.it_due_trg();

/* ---------- 3. contracts signed electronically by both sides ---------- */
create table if not exists public.agreement_signatures (
  id uuid primary key default gen_random_uuid(),
  agreement_id uuid not null references public.agreements(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  side text not null check (side in ('us','them')),
  token text unique check (token is null or token ~ '^[0-9a-f]{64}$'),
  signer_name text check (length(signer_name) <= 150),
  signer_title text check (length(signer_title) <= 150),
  signer_id_no text check (length(signer_id_no) <= 40),
  signer_email text check (length(signer_email) <= 200),
  signature text check (signature is null or (signature like 'data:image/png;base64,%' and length(signature) <= 300000)),
  text_hash text,
  status text not null default 'pending' check (status in ('pending','signed','cancelled')),
  signed_at timestamptz, ip text, user_agent text check (length(user_agent) <= 400),
  signed_by uuid, expires_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists agreement_signatures_ag on public.agreement_signatures(agreement_id);
create index if not exists agreement_signatures_co on public.agreement_signatures(company_id);
alter table public.agreement_signatures enable row level security;
create policy agreement_signatures_read on public.agreement_signatures for select using (agreement_id in (select a.id from public.agreements a));
grant select on public.agreement_signatures to authenticated;
-- the exact text that is signed (title, parties, dates, value, clauses in order)
create or replace function public.agreement_text(p_agreement uuid) returns text
language sql stable security definer set search_path = public as $$
  select concat_ws(E'\n', a.title, 'رقم العقد: ' || a.no, 'المنشأة: ' || c.name, 'الطرف الآخر: ' || coalesce(p.name, ''),
           'من ' || a.start_date || coalesce(' إلى ' || a.end_date, ''), 'القيمة قبل الضريبة: ' || a.value,
           (select string_agg(x.sort || '. ' || x.title || E'\n' || x.body, E'\n' order by x.sort, x.title) from public.agreement_clauses x where x.agreement_id = a.id))
    from public.agreements a join public.companies c on c.id = a.company_id left join public.parties p on p.id = a.party_id where a.id = p_agreement
$$;
create or replace function public.agreement_hash(p_agreement uuid) returns text language sql stable security definer set search_path = public as $$
  select encode(sha256(convert_to(public.agreement_text(p_agreement), 'UTF8')), 'hex')
$$;
create or replace function public.agreement_sign_finish(p_agreement uuid) returns void language plpgsql security definer set search_path = public as $$
declare us public.agreement_signatures; th public.agreement_signatures;
begin
  select * into us from public.agreement_signatures where agreement_id = p_agreement and side = 'us' and status = 'signed' order by signed_at desc limit 1;
  select * into th from public.agreement_signatures where agreement_id = p_agreement and side = 'them' and status = 'signed' order by signed_at desc limit 1;
  if us.id is not null and th.id is not null then
    update public.agreements set lifecycle = 'signed', signed_on = public.riyadh_today(), our_signatory = us.signer_name, their_signatory = th.signer_name,
           status = case when status = 'draft' then 'active' else status end where id = p_agreement;
  end if;
end $$;
-- send for signature: a private link for the other party (valid 30 days)
create or replace function public.agreement_sign_send(p_agreement uuid, p_name text, p_email text default null) returns text
language plpgsql security definer set search_path = public as $$
declare a public.agreements; t text := encode(gen_random_bytes(32), 'hex');
begin
  select * into a from public.agreements where id = p_agreement;
  if not found or not public.fin_can(a.company_id, case when a.direction = 'sale' then 'sales' else 'purch' end) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if a.lifecycle <> 'approved' then raise exception 'يُرسل العقد للتوقيع بعد اعتماده قانونيا'; end if;
  update public.agreement_signatures set status = 'cancelled' where agreement_id = a.id and side = 'them' and status = 'pending';
  insert into public.agreement_signatures(agreement_id, company_id, side, token, signer_name, signer_email, text_hash, expires_at)
  values (a.id, a.company_id, 'them', t, nullif(btrim(coalesce(p_name, '')), ''), nullif(btrim(coalesce(p_email, '')), ''), public.agreement_hash(a.id), now() + interval '30 days');
  return t;
end $$;
-- our authorised signatory signs inside Waad
create or replace function public.agreement_sign_ours(p_agreement uuid, p_name text, p_title text, p_signature text) returns void
language plpgsql security definer set search_path = public as $$
declare a public.agreements; h text; hd jsonb := coalesce(nullif(current_setting('request.headers', true), '')::jsonb, '{}');
begin
  select * into a from public.agreements where id = p_agreement;
  if not found or not public.fin_can(a.company_id, case when a.direction = 'sale' then 'sales' else 'purch' end) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if a.lifecycle <> 'approved' then raise exception 'يُوقّع العقد بعد اعتماده قانونيا'; end if;
  if length(btrim(coalesce(p_name, ''))) < 3 then raise exception 'اكتب اسم الموقّع'; end if;
  if p_signature is null or p_signature not like 'data:image/png;base64,%' or length(p_signature) < 200 then raise exception 'ارسم توقيعك أولا'; end if;
  h := public.agreement_hash(a.id);
  update public.agreement_signatures set status = 'cancelled' where agreement_id = a.id and side = 'us' and status = 'pending';
  insert into public.agreement_signatures(agreement_id, company_id, side, signer_name, signer_title, signature, text_hash, status, signed_at, ip, user_agent, signed_by)
  values (a.id, a.company_id, 'us', btrim(p_name), nullif(btrim(coalesce(p_title, '')), ''), p_signature, h, 'signed', now(),
          coalesce(hd->>'cf-connecting-ip', split_part(hd->>'x-forwarded-for', ',', 1)), left(hd->>'user-agent', 400), (select auth.uid()));
  perform public.agreement_sign_finish(a.id);
end $$;
-- the other party: no login, the private link only
create or replace function public.agreement_sign_view(p_token text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.agreement_signatures; c public.companies;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then return null; end if;
  select * into s from public.agreement_signatures where token = p_token and side = 'them'; if not found or s.status = 'cancelled' then return null; end if;
  select * into c from public.companies where id = s.company_id;
  return jsonb_build_object('company', c.name, 'logo', c.logo, 'text', public.agreement_text(s.agreement_id), 'hash', s.text_hash, 'name', s.signer_name,
    'signed', s.status = 'signed', 'signed_at', s.signed_at, 'expired', s.expires_at < now(), 'changed', s.status = 'pending' and s.text_hash <> public.agreement_hash(s.agreement_id));
end $$;
create or replace function public.agreement_sign_submit(p_token text, p_name text, p_title text, p_id_no text, p_signature text, p_agree boolean) returns void
language plpgsql security definer set search_path = public as $$
declare s public.agreement_signatures; hd jsonb := coalesce(nullif(current_setting('request.headers', true), '')::jsonb, '{}');
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then raise exception 'رابط غير صحيح'; end if;
  select * into s from public.agreement_signatures where token = p_token and side = 'them' for update;
  if not found or s.status = 'cancelled' then raise exception 'رابط غير صحيح'; end if;
  if s.status = 'signed' then raise exception 'وُقّع هذا العقد من قبل'; end if;
  if s.expires_at < now() then raise exception 'انتهت صلاحية الرابط، اطلب رابطا جديدا'; end if;
  if s.text_hash <> public.agreement_hash(s.agreement_id) then raise exception 'تغيّر نص العقد بعد إرساله، اطلب رابطا جديدا'; end if;
  if not coalesce(p_agree, false) then raise exception 'وافق على نص العقد أولا'; end if;
  if length(btrim(coalesce(p_name, ''))) < 3 then raise exception 'اكتب اسم الموقّع'; end if;
  if length(btrim(coalesce(p_id_no, ''))) < 5 then raise exception 'اكتب رقم الهوية أو السجل التجاري'; end if;
  if p_signature is null or p_signature not like 'data:image/png;base64,%' or length(p_signature) < 200 then raise exception 'ارسم توقيعك أولا'; end if;
  update public.agreement_signatures set status = 'signed', signer_name = btrim(p_name), signer_title = nullif(btrim(coalesce(p_title, '')), ''), signer_id_no = btrim(p_id_no),
         signature = p_signature, signed_at = now(), ip = coalesce(hd->>'cf-connecting-ip', split_part(hd->>'x-forwarded-for', ',', 1)), user_agent = left(hd->>'user-agent', 400)
   where id = s.id;
  perform public.agreement_sign_finish(s.agreement_id);
end $$;

/* ---------- 4. board documents in the file store ---------- */
alter table public.gov_docs add column if not exists size int;
alter table public.gov_docs add column if not exists path text;
alter table public.gov_docs drop constraint if exists gov_docs_data_check;
alter table public.gov_docs add constraint gov_docs_data_check check (data is null or length(data) <= 21000000);
create or replace function public.file_tables() returns text[] language sql immutable as $$
  select array['agreement_files','archive_docs','candidate_files','company_document_files','contract_files','custody_files','document_files',
               'project_docs','purchase_bill_files','request_attachments','supplier_inbox_files','travel_files','vehicle_files','mail_applications','gov_docs']
$$;
create unique index if not exists gov_docs_path on public.gov_docs(path) where path is not null;
create index if not exists gov_docs_to_move on public.gov_docs(id) where data is not null;
drop trigger if exists file_trash on public.gov_docs;
create trigger file_trash after delete on public.gov_docs for each row when (old.path is not null) execute function public.file_trash_add();
create or replace function public.gov_docs_size() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.data is not null then new.size := floor(length(new.data) * 3 / 4); end if;
  return new;
end $$;
drop trigger if exists aa_gov_docs_size on public.gov_docs;   -- before the allowance check (triggers fire in name order)
create trigger aa_gov_docs_size before insert on public.gov_docs for each row execute function public.gov_docs_size();
create or replace function public.company_files_bytes(p_company uuid) returns bigint language sql stable security definer set search_path = public as $$
  select coalesce(sum(size), 0)::bigint from (select company_id, size from public.request_attachments union all select company_id, size from public.travel_files union all select company_id, size from public.candidate_files union all select company_id, size from public.contract_files union all select company_id, size from public.document_files union all select company_id, size from public.custody_files union all select company_id, size from public.company_document_files union all select company_id, size from public.vehicle_files union all select company_id, size from public.purchase_bill_files union all select company_id, size from public.supplier_inbox_files union all select company_id, size from public.agreement_files union all select company_id, size from public.archive_docs union all select company_id, size from public.project_docs
    union all select company_id, size from public.gov_docs
    union all select company_id, size from public.mail_applications where data is not null or path is not null) f where f.company_id = p_company
$$;
drop trigger if exists files_quota on public.gov_docs;
create trigger files_quota before insert on public.gov_docs for each row execute function public.files_quota_guard();
revoke all on function public.gov_docs_size() from public, anon, authenticated;

/* ---------- 5. external members: a private link instead of a login ---------- */
-- the link itself lives in a table nobody reads directly (a member must never see another member's link)
alter table public.gov_members add column if not exists portal_at timestamptz;
create table if not exists public.gov_member_links (
  member_id uuid primary key references public.gov_members(id) on delete cascade,
  token text not null unique check (token ~ '^[0-9a-f]{64}$'),
  created_at timestamptz not null default now()
);
alter table public.gov_member_links enable row level security;
revoke all on public.gov_member_links from public, anon, authenticated;
-- issue (or show the current) link, or revoke it
create or replace function public.gov_member_link(p_member uuid, p_on boolean) returns text
language plpgsql security definer set search_path = public as $$
declare m public.gov_members; t text;
begin
  select * into m from public.gov_members where id = p_member;
  if not found or m.company_id not in (select public.gov_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not p_on then
    delete from public.gov_member_links where member_id = p_member;
    update public.gov_members set portal_at = null where id = p_member;
    return null;
  end if;
  select token into t from public.gov_member_links where member_id = p_member;
  if t is null then
    t := encode(gen_random_bytes(32), 'hex');
    insert into public.gov_member_links(member_id, token) values (p_member, t);
    update public.gov_members set portal_at = now() where id = p_member;
  end if;
  return t;
end $$;
create or replace function public.gov_member_by_token(p_token text) returns public.gov_members
language plpgsql stable security definer set search_path = public as $$
declare m public.gov_members;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then raise exception 'رابط غير صحيح'; end if;
  select g.* into m from public.gov_member_links l join public.gov_members g on g.id = l.member_id
   where l.token = p_token and (g.until is null or g.until >= public.riyadh_today());
  if not found then raise exception 'رابط غير صحيح أو انتهت العضوية'; end if;
  return m;
end $$;

/* ---------- 6. board evaluation ---------- */
create table if not exists public.gov_evaluations (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  body_id uuid not null references public.gov_bodies(id) on delete cascade,
  year int not null check (year between 2000 and 2100),
  questions jsonb not null check (jsonb_typeof(questions) = 'array' and jsonb_array_length(questions) between 1 and 30),
  status text not null default 'open' check (status in ('open','closed')),
  created_at timestamptz not null default now(),
  unique (body_id, year)
);
create table if not exists public.gov_eval_answers (
  id uuid primary key default gen_random_uuid(),
  evaluation_id uuid not null references public.gov_evaluations(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  member_id uuid not null references public.gov_members(id) on delete cascade,
  scores jsonb not null check (jsonb_typeof(scores) = 'array'),
  comment text check (length(comment) <= 2000),
  at timestamptz not null default now(),
  unique (evaluation_id, member_id)
);
create index if not exists gov_evaluations_co on public.gov_evaluations(company_id);
create index if not exists gov_evaluations_body on public.gov_evaluations(body_id);
create index if not exists gov_eval_answers_ev on public.gov_eval_answers(evaluation_id);
create index if not exists gov_eval_answers_member on public.gov_eval_answers(member_id);
create index if not exists gov_eval_answers_co on public.gov_eval_answers(company_id);
alter table public.gov_evaluations enable row level security;
alter table public.gov_eval_answers enable row level security;
create policy gov_evaluations_team on public.gov_evaluations for all using (company_id in (select public.gov_cos())) with check (company_id in (select public.gov_cos()));
create policy gov_evaluations_member on public.gov_evaluations for select using (body_id in (select public.my_gov_bodies()));
create policy gov_eval_answers_team on public.gov_eval_answers for select using (company_id in (select public.gov_cos()));
create policy gov_eval_answers_mine on public.gov_eval_answers for select using (member_id in (select m.id from public.gov_members m where m.user_id = (select auth.uid())));
grant select, insert, update, delete on public.gov_evaluations to authenticated;
grant select on public.gov_eval_answers to authenticated;
create or replace function public.gov_eval_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not exists(select 1 from public.gov_bodies b where b.id = new.body_id and b.company_id = new.company_id) then raise exception 'المجلس أو اللجنة ليس في منشأتك'; end if;
  return new;
end $$;
drop trigger if exists gov_eval_guard on public.gov_evaluations;
create trigger gov_eval_guard before insert or update on public.gov_evaluations for each row execute function public.gov_eval_guard();

/* ---------- 7. related-party register ---------- */
alter table public.parties add column if not exists related_party boolean not null default false;
alter table public.parties add column if not exists related_relation text check (related_relation is null or length(related_relation) <= 200);
create table if not exists public.gov_rpt (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  party_id uuid references public.parties(id) on delete set null,
  party_name text not null check (length(btrim(party_name)) between 2 and 200),
  relation text check (length(relation) <= 200),
  nature text not null check (length(btrim(nature)) between 2 and 500),
  amount numeric(16,2) check (amount is null or amount >= 0),
  date date not null default current_date,
  member_id uuid references public.gov_members(id) on delete set null,
  approval text not null default 'pending' check (approval in ('pending','board','assembly','rejected')),
  resolution_id uuid references public.gov_resolutions(id) on delete set null,
  note text check (length(note) <= 1000),
  created_at timestamptz not null default now()
);
create index if not exists gov_rpt_co on public.gov_rpt(company_id, date);
create index if not exists gov_rpt_party on public.gov_rpt(party_id);
create index if not exists gov_rpt_member on public.gov_rpt(member_id);
create index if not exists gov_rpt_res on public.gov_rpt(resolution_id);
alter table public.gov_rpt enable row level security;
create policy gov_rpt_all on public.gov_rpt for all using (company_id in (select public.gov_cos())) with check (company_id in (select public.gov_cos()));
grant select, insert, update, delete on public.gov_rpt to authenticated;
create or replace function public.gov_rpt_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.party_id is not null and not exists(select 1 from public.parties p where p.id = new.party_id and p.company_id = new.company_id) then raise exception 'الطرف ليس في منشأتك'; end if;
  if new.member_id is not null and not exists(select 1 from public.gov_members m where m.id = new.member_id and m.company_id = new.company_id) then raise exception 'العضو ليس في منشأتك'; end if;
  if new.resolution_id is not null and not exists(select 1 from public.gov_resolutions r where r.id = new.resolution_id and r.company_id = new.company_id) then raise exception 'القرار ليس في منشأتك'; end if;
  return new;
end $$;
drop trigger if exists gov_rpt_guard on public.gov_rpt;
create trigger gov_rpt_guard before insert or update on public.gov_rpt for each row execute function public.gov_rpt_guard();
-- what the books show with each related party in a period, against what the register approved
create or replace function public.gov_rpt_activity(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if p_company not in (select public.gov_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('party_id', p.id, 'name', p.name, 'relation', p.related_relation,
      'sales', coalesce((select sum(s.total) from public.sales_invoices s where s.company_id = p_company and s.party_id = p.id and s.status = 'posted' and s.date between p_from and p_to), 0),
      'purchases', coalesce((select sum(b.total) from public.purchase_bills b where b.company_id = p_company and b.party_id = p.id and b.status = 'posted' and b.date between p_from and p_to), 0),
      'approved', coalesce((select sum(r.amount) from public.gov_rpt r where r.company_id = p_company and r.party_id = p.id and r.approval in ('board','assembly') and r.date between p_from and p_to), 0),
      'pending', (select count(*) from public.gov_rpt r where r.company_id = p_company and r.party_id = p.id and r.approval = 'pending')) order by p.name)
    from public.parties p where p.company_id = p_company and p.related_party), '[]');
end $$;

-- the secretariat marks a customer or supplier as a related party
create or replace function public.gov_party_related(p_party uuid, p_on boolean, p_relation text) returns void
language plpgsql security definer set search_path = public as $$
declare c uuid;
begin
  select company_id into c from public.parties where id = p_party;
  if c is null or c not in (select public.gov_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.parties set related_party = coalesce(p_on, false), related_relation = case when p_on then nullif(btrim(coalesce(p_relation, '')), '') end where id = p_party;
end $$;
revoke all on function public.gov_party_related(uuid, boolean, text) from public, anon;
grant execute on function public.gov_party_related(uuid, boolean, text) to authenticated;

/* ---------- voting, disclosure and evaluation for both portals (login or private link) ---------- */
create or replace function public.gov_vote_member(p_member uuid, p_res uuid, p_vote text, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare r public.gov_resolutions; m public.gov_members;
begin
  select * into r from public.gov_resolutions where id = p_res;
  if not found or r.vote_status is distinct from 'open' or r.vote_ends < now() then raise exception 'التصويت غير مفتوح'; end if;
  select * into m from public.gov_members where id = p_member and body_id = r.body_id and (until is null or until >= public.riyadh_today());
  if not found then raise exception 'لست عضوا في هذا المجلس أو اللجنة' using errcode = '42501'; end if;
  if m.role in ('secretary','observer') then raise exception 'أمين السر والمراقب لا يصوتان'; end if;
  if exists(select 1 from public.gov_rpt x where x.resolution_id = p_res and x.member_id = m.id) then raise exception 'العضو صاحب المصلحة في التعامل لا يصوت على قراره'; end if;
  if p_vote not in ('for','against','abstain') then raise exception 'اختر: موافق أو معارض أو ممتنع'; end if;
  insert into public.gov_votes(resolution_id, company_id, member_id, vote, note) values (p_res, r.company_id, m.id, p_vote, nullif(btrim(coalesce(p_note, '')), ''))
  on conflict (resolution_id, member_id) do update set vote = excluded.vote, note = excluded.note, at = now();
end $$;
create or replace function public.gov_vote_cast(p_res uuid, p_vote text, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare mid uuid;
begin
  select m.id into mid from public.gov_members m join public.gov_resolutions r on r.body_id = m.body_id
   where r.id = p_res and m.user_id = (select auth.uid()) and (m.until is null or m.until >= public.riyadh_today()) limit 1;
  if mid is null then raise exception 'لست عضوا في هذا المجلس أو اللجنة' using errcode = '42501'; end if;
  perform public.gov_vote_member(mid, p_res, p_vote, p_note);
end $$;
create or replace function public.gov_disclose_member(p_member uuid, p_year int, p_conflict boolean, p_details text, p_related text) returns void
language plpgsql security definer set search_path = public as $$
declare m public.gov_members;
begin
  select * into m from public.gov_members where id = p_member;
  if p_conflict and length(btrim(coalesce(p_details, ''))) < 5 then raise exception 'اذكر تفاصيل التعارض'; end if;
  insert into public.gov_disclosures(company_id, member_id, year, has_conflict, details, related_parties, signed_name)
  values (m.company_id, m.id, p_year, p_conflict, nullif(btrim(coalesce(p_details, '')), ''), nullif(btrim(coalesce(p_related, '')), ''), m.name)
  on conflict (member_id, year) do update set has_conflict = excluded.has_conflict, details = excluded.details, related_parties = excluded.related_parties, signed_at = now();
end $$;
create or replace function public.gov_disclose(p_member uuid, p_year int, p_conflict boolean, p_details text, p_related text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not exists(select 1 from public.gov_members where id = p_member and user_id = (select auth.uid())) then raise exception 'الإفصاح يقدمه العضو نفسه' using errcode = '42501'; end if;
  perform public.gov_disclose_member(p_member, p_year, p_conflict, p_details, p_related);
end $$;
create or replace function public.gov_eval_member(p_member uuid, p_eval uuid, p_scores jsonb, p_comment text) returns void
language plpgsql security definer set search_path = public as $$
declare ev public.gov_evaluations; m public.gov_members; s jsonb;
begin
  select * into ev from public.gov_evaluations where id = p_eval;
  if not found or ev.status <> 'open' then raise exception 'التقييم غير مفتوح'; end if;
  select * into m from public.gov_members where id = p_member and body_id = ev.body_id;
  if not found then raise exception 'لست عضوا في هذا المجلس أو اللجنة' using errcode = '42501'; end if;
  if jsonb_typeof(p_scores) <> 'array' or jsonb_array_length(p_scores) <> jsonb_array_length(ev.questions) then raise exception 'أجب عن كل الأسئلة'; end if;
  for s in select * from jsonb_array_elements(p_scores) loop
    if jsonb_typeof(s) <> 'number' or (s::text)::int not between 1 and 5 then raise exception 'كل إجابة من 1 إلى 5'; end if;
  end loop;
  insert into public.gov_eval_answers(evaluation_id, company_id, member_id, scores, comment) values (ev.id, ev.company_id, m.id, p_scores, nullif(btrim(coalesce(p_comment, '')), ''))
  on conflict (evaluation_id, member_id) do update set scores = excluded.scores, comment = excluded.comment, at = now();
end $$;
create or replace function public.gov_eval_answer(p_eval uuid, p_scores jsonb, p_comment text) returns void
language plpgsql security definer set search_path = public as $$
declare mid uuid;
begin
  select m.id into mid from public.gov_members m join public.gov_evaluations e on e.body_id = m.body_id where e.id = p_eval and m.user_id = (select auth.uid()) limit 1;
  if mid is null then raise exception 'لست عضوا في هذا المجلس أو اللجنة' using errcode = '42501'; end if;
  perform public.gov_eval_member(mid, p_eval, p_scores, p_comment);
end $$;
create or replace function public.gov_eval_results(p_eval uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare ev public.gov_evaluations;
begin
  select * into ev from public.gov_evaluations where id = p_eval;
  if not found or ev.company_id not in (select public.gov_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('answers', (select count(*) from public.gov_eval_answers where evaluation_id = ev.id),
    'members', (select count(*) from public.gov_members where body_id = ev.body_id and role not in ('secretary','observer') and (until is null or until >= public.riyadh_today())),
    'questions', (select jsonb_agg(jsonb_build_object('q', q.v, 'avg', (select round(avg((a.scores->>(q.i - 1)::int)::numeric), 2) from public.gov_eval_answers a where a.evaluation_id = ev.id)) order by q.i)
                    from jsonb_array_elements_text(ev.questions) with ordinality as q(v, i)),
    'comments', coalesce((select jsonb_agg(a.comment) from public.gov_eval_answers a where a.evaluation_id = ev.id and a.comment is not null), '[]'));
end $$;

/* ---------- the private-link portal (no login) ---------- */
create or replace function public.gov_portal_view(p_token text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m public.gov_members; y int := extract(year from public.riyadh_today())::int;
begin
  m := public.gov_member_by_token(p_token);
  return jsonb_build_object('member', m.name, 'role', m.role, 'id', m.id,
    'company', (select name from public.companies where id = m.company_id), 'body', (select name from public.gov_bodies where id = m.body_id),
    'meetings', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'at', g.at, 'status', g.status, 'place', g.place, 'agenda', g.agenda, 'minutes', g.minutes,
        'docs', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'title', d.title)) from public.gov_docs d where d.meeting_id = g.id), '[]')) order by g.at desc)
      from (select * from public.gov_meetings where body_id = m.body_id order by at desc limit 20) g), '[]'),
    'votes', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'no', r.no, 'text', r.text, 'ends', r.vote_ends,
        'mine', (select v.vote from public.gov_votes v where v.resolution_id = r.id and v.member_id = m.id)) order by r.vote_ends)
      from public.gov_resolutions r where r.body_id = m.body_id and r.vote_status = 'open' and r.vote_ends > now()), '[]'),
    'disclosed', exists(select 1 from public.gov_disclosures d where d.member_id = m.id and d.year = y), 'year', y,
    'evaluations', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'year', e.year, 'questions', e.questions,
        'done', exists(select 1 from public.gov_eval_answers a where a.evaluation_id = e.id and a.member_id = m.id)))
      from public.gov_evaluations e where e.body_id = m.body_id and e.status = 'open'), '[]'));
end $$;
create or replace function public.gov_portal_vote(p_token text, p_res uuid, p_vote text) returns void
language plpgsql security definer set search_path = public as $$
begin perform public.gov_vote_member((public.gov_member_by_token(p_token)).id, p_res, p_vote, null); end $$;
create or replace function public.gov_portal_disclose(p_token text, p_conflict boolean, p_details text, p_related text) returns void
language plpgsql security definer set search_path = public as $$
begin perform public.gov_disclose_member((public.gov_member_by_token(p_token)).id, extract(year from public.riyadh_today())::int, p_conflict, p_details, p_related); end $$;
create or replace function public.gov_portal_eval(p_token text, p_eval uuid, p_scores jsonb, p_comment text) returns void
language plpgsql security definer set search_path = public as $$
begin perform public.gov_eval_member((public.gov_member_by_token(p_token)).id, p_eval, p_scores, p_comment); end $$;
-- for the files function: may this link open this document? (service role only)
create or replace function public.gov_portal_doc_ok(p_token text, p_doc uuid) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare m public.gov_members;
begin
  begin m := public.gov_member_by_token(p_token); exception when others then return false; end;
  return exists(select 1 from public.gov_docs d join public.gov_meetings g on g.id = d.meeting_id where d.id = p_doc and g.body_id = m.body_id);
end $$;

revoke all on function public.group_ic_match(uuid, date, date), public.group_ic_settings(uuid, numeric), public.agreement_sign_send(uuid, text, text),
  public.agreement_sign_ours(uuid, text, text, text), public.gov_member_link(uuid, boolean), public.gov_eval_answer(uuid, jsonb, text), public.gov_eval_results(uuid),
  public.gov_rpt_activity(uuid, date, date), public.gov_vote_cast(uuid, text, text), public.gov_disclose(uuid, int, boolean, text, text), public.agreement_hash(uuid) from public, anon;
grant execute on function public.group_ic_match(uuid, date, date), public.group_ic_settings(uuid, numeric), public.agreement_sign_send(uuid, text, text),
  public.agreement_sign_ours(uuid, text, text, text), public.gov_member_link(uuid, boolean), public.gov_eval_answer(uuid, jsonb, text), public.gov_eval_results(uuid),
  public.gov_rpt_activity(uuid, date, date), public.gov_vote_cast(uuid, text, text), public.gov_disclose(uuid, int, boolean, text, text), public.agreement_hash(uuid) to authenticated;
-- the private links: anon may call only these
revoke all on function public.agreement_sign_view(text), public.agreement_sign_submit(text, text, text, text, text, boolean), public.gov_portal_view(text),
  public.gov_portal_vote(text, uuid, text), public.gov_portal_disclose(text, boolean, text, text), public.gov_portal_eval(text, uuid, jsonb, text) from public;
grant execute on function public.agreement_sign_view(text), public.agreement_sign_submit(text, text, text, text, text, boolean), public.gov_portal_view(text),
  public.gov_portal_vote(text, uuid, text), public.gov_portal_disclose(text, boolean, text, text), public.gov_portal_eval(text, uuid, jsonb, text) to anon, authenticated;
revoke all on function public.it_add_work(uuid, timestamptz, numeric), public.it_due_trg(), public.agreement_text(uuid), public.agreement_sign_finish(uuid),
  public.gov_member_by_token(text), public.gov_eval_guard(), public.gov_rpt_guard(), public.gov_vote_member(uuid, uuid, text, text),
  public.gov_disclose_member(uuid, int, boolean, text, text), public.gov_eval_member(uuid, uuid, jsonb, text) from public, anon, authenticated;
revoke all on function public.gov_portal_doc_ok(text, uuid) from public, anon, authenticated;
grant execute on function public.gov_portal_doc_ok(text, uuid) to service_role;
notify pgrst, 'reload schema';
