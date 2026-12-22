-- 0318: the last «زائدة» item with data (2026-12-22): the commercial register and licence expiry dates are kept in ONE place,
-- «مستندات المنشأة» (company_documents). The other registers read and link to it instead of keeping their own copy:
--  · the company's own legal entity (legal_entities.is_self): its cr_issued_on / cr_expires_on stay as they were (never deleted) but
--    are no longer written (le_self_cr) or shown; the legal calendar shows the CR document instead. Other entities (subsidiaries,
--    sister companies) keep their own dates.
--  · the legal team's periodic obligations (legal_obligations) and the compliance requirements (grc_obligations) get company_doc_id:
--    a linked row takes its date from the document (on link and whenever the document's expiry changes) and is not alerted again,
--    neither in legal_alerts / legal_calendar nor in grc_dashboard / grc_bell: one alert per document (the bell's coExpiring).
--  · the existing copies move in: the own entity's CR dates, and open obligations / active requirements whose title names the
--    commercial register, the municipal licence, the chamber of commerce or civil defence, become (or link to) the company's
--    document of that type when it has none yet. Inserted only; nothing is deleted.
-- cdoc_brief lets the legal and compliance teams pick the document to link (no files, branch scope kept).

-- ================= 1. the link =================
alter table public.legal_obligations add column if not exists company_doc_id uuid references public.company_documents(id) on delete set null;
alter table public.grc_obligations add column if not exists company_doc_id uuid references public.company_documents(id) on delete set null;
create index if not exists legal_obligations_company_doc_id_fk on public.legal_obligations(company_doc_id);
create index if not exists grc_obligations_company_doc_id_fk on public.grc_obligations(company_doc_id);
-- a linked row: the document is of the same company, and the row's date is the document's
create or replace function public.lob_cdoc_link() returns trigger language plpgsql security definer set search_path = public as $$
declare x date;
begin
  if new.company_doc_id is null then return new; end if;
  select d.expiry_date into x from public.company_documents d where d.id = new.company_doc_id and d.company_id = new.company_id;
  if not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if x is not null then new.due_on := x; end if;
  return new;
end $$;
create or replace function public.gob_cdoc_link() returns trigger language plpgsql security definer set search_path = public as $$
declare x date;
begin
  if new.company_doc_id is null then return new; end if;
  select d.expiry_date into x from public.company_documents d where d.id = new.company_doc_id and d.company_id = new.company_id;
  if not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if x is not null then new.next_due := x; end if;
  return new;
end $$;
drop trigger if exists lob_cdoc_link on public.legal_obligations;
create trigger lob_cdoc_link before insert or update on public.legal_obligations for each row execute function public.lob_cdoc_link();
drop trigger if exists gob_cdoc_link on public.grc_obligations;
create trigger gob_cdoc_link before insert or update on public.grc_obligations for each row execute function public.gob_cdoc_link();
-- the document renewed: the linked open obligations and active requirements follow its new date
create or replace function public.cdoc_sync_links() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.expiry_date is not null and new.expiry_date is distinct from old.expiry_date then
    update public.legal_obligations set due_on = new.expiry_date where company_doc_id = new.id and status = 'open';
    update public.grc_obligations set next_due = new.expiry_date where company_doc_id = new.id and active;
  end if;
  return null;
end $$;
drop trigger if exists cdoc_sync_links on public.company_documents;
create trigger cdoc_sync_links after update of expiry_date on public.company_documents for each row execute function public.cdoc_sync_links();
-- the company's own entity: its CR dates are no longer written there; an entity that becomes the company itself brings its dates
-- to «مستندات المنشأة» when the company has no CR document yet
create or replace function public.le_self_cr() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not new.is_self then return new; end if;
  if (tg_op = 'INSERT' or not old.is_self) and new.cr_expires_on is not null
     and not exists(select 1 from public.company_documents d where d.company_id = new.company_id and d.doc_type = 'cr' and d.branch_id is null) then
    insert into public.company_documents(company_id, doc_type, doc_no, issue_date, expiry_date)
    values (new.company_id, 'cr', left(new.cr_no, 60), case when new.cr_issued_on <= new.cr_expires_on then new.cr_issued_on end, new.cr_expires_on);
  end if;
  if tg_op = 'UPDATE' and old.is_self then new.cr_issued_on := old.cr_issued_on; new.cr_expires_on := old.cr_expires_on; end if;
  return new;
end $$;
drop trigger if exists le_self_cr on public.legal_entities;
create trigger le_self_cr before insert or update on public.legal_entities for each row execute function public.le_self_cr();

-- ================= 2. the existing copies move in (insert only) =================
insert into public.company_documents(company_id, doc_type, doc_no, issue_date, expiry_date)
select distinct on (e.company_id) e.company_id, 'cr', left(e.cr_no, 60), case when e.cr_issued_on <= e.cr_expires_on then e.cr_issued_on end, e.cr_expires_on
  from public.legal_entities e
 where e.is_self and e.cr_expires_on is not null
   and not exists(select 1 from public.company_documents d where d.company_id = e.company_id and d.doc_type = 'cr' and d.branch_id is null)
 order by e.company_id, e.cr_expires_on desc;
do $$ declare o record; k text; d uuid;
begin
  for o in select ob.id, ob.company_id, ob.title, ob.ref_no, ob.due_on from public.legal_obligations ob where ob.status = 'open' and ob.company_doc_id is null order by ob.due_on loop
    k := case when o.title ~ '\u0633\u062C\u0644\s*(\u0627\u0644)?\u062A\u062C\u0627\u0631' then 'cr' when o.title ~ '\u063A\u0631\u0641[\u0629\u0647]\s*(\u0627\u0644)?\u062A\u062C\u0627\u0631' then 'chamber' when o.title ~ '\u062F\u0641\u0627\u0639\s*(\u0627\u0644)?\u0645\u062F\u0646\u064A' then 'civil_defense' when o.title ~ '\u0631\u062E\u0635.*\u0628\u0644\u062F\u064A|\u0628\u0644\u062F\u064A.*\u0631\u062E\u0635' then 'municipal' end;
    continue when k is null;
    d := null;
    select x.id into d from public.company_documents x where x.company_id = o.company_id and x.doc_type = k and x.branch_id is null order by x.expiry_date desc nulls last limit 1;
    if d is null then insert into public.company_documents(company_id, doc_type, doc_no, expiry_date) values (o.company_id, k, left(o.ref_no, 60), o.due_on) returning id into d; end if;
    update public.legal_obligations set company_doc_id = d where id = o.id;
  end loop;
  for o in select ob.id, ob.company_id, ob.title, ob.next_due from public.grc_obligations ob where ob.active and ob.company_doc_id is null order by ob.next_due loop
    k := case when o.title ~ '\u0633\u062C\u0644\s*(\u0627\u0644)?\u062A\u062C\u0627\u0631' then 'cr' when o.title ~ '\u063A\u0631\u0641[\u0629\u0647]\s*(\u0627\u0644)?\u062A\u062C\u0627\u0631' then 'chamber' when o.title ~ '\u062F\u0641\u0627\u0639\s*(\u0627\u0644)?\u0645\u062F\u0646\u064A' then 'civil_defense' when o.title ~ '\u0631\u062E\u0635.*\u0628\u0644\u062F\u064A|\u0628\u0644\u062F\u064A.*\u0631\u062E\u0635' then 'municipal' end;
    continue when k is null;
    d := null;
    select x.id into d from public.company_documents x where x.company_id = o.company_id and x.doc_type = k and x.branch_id is null order by x.expiry_date desc nulls last limit 1;
    if d is null then insert into public.company_documents(company_id, doc_type, expiry_date) values (o.company_id, k, o.next_due) returning id into d; end if;
    update public.grc_obligations set company_doc_id = d where id = o.id;
  end loop;
end $$;

-- the company's documents to link to, for the legal and compliance teams too (no files; branch documents within the caller's scope)
create or replace function public.cdoc_brief(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if p_company not in (select public.legal_cos() union select public.grc_cos('compliance') union select public.role_cos(array['owner','admin','hr','finance']) union select public.perm_cos('hr_cdocs')) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'doc_type', d.doc_type, 'title', d.title, 'doc_no', d.doc_no, 'issue_date', d.issue_date, 'expiry_date', d.expiry_date, 'branch_id', d.branch_id) order by d.doc_type, d.expiry_date desc nulls last)
    from public.company_documents d where d.company_id = p_company and (d.branch_id is null or p_company in (select public.unscoped_cos()) or public.branch_ok(d.company_id, d.branch_id))), '[]');
end $$;


-- ================= 3. the registers read the document: no second calendar entry, no second alert =================
-- legal_calendar: the company's own entity no longer adds its CR date (the document does); a linked obligation is shown by its document;
-- legal_alerts: a linked obligation alerts once, as its document (bell: coExpiring); legal_obligation_done: the next occurrence keeps the link;
-- grc_dashboard / grc_bell: a linked requirement is counted by its document, not again here
-- the live definitions are patched (0307 already rewrote them: the read-only team, the legal wall views), never copied from older files
create or replace function public.z8_patch(p_fn regprocedure, p_pairs text[]) returns void language plpgsql set search_path = public as $$
declare src text := pg_get_functiondef(p_fn); i int := 1;
begin
  while i < array_length(p_pairs, 1) loop
    if position(p_pairs[i] in src) = 0 then raise exception '0318: text not found in %: %', p_fn, left(p_pairs[i], 80); end if;
    src := replace(src, p_pairs[i], p_pairs[i + 1]); i := i + 2;
  end loop;
  execute src;
end $$;
revoke all on function public.z8_patch(regprocedure, text[]) from public, anon, authenticated;
select public.z8_patch('public.legal_calendar(uuid, date, date)', array[
  'from public.legal_obligations o where o.company_id = p_company and o.status = ''open'' and o.due_on <= p_to', 'from public.legal_obligations o where o.company_id = p_company and o.status = ''open'' and o.company_doc_id is null and o.due_on <= p_to',
  'from public.legal_entities e where e.company_id = p_company and e.status = ''active'' and e.cr_expires_on between p_from and p_to', 'from public.legal_entities e where e.company_id = p_company and e.status = ''active'' and not e.is_self and e.cr_expires_on between p_from and p_to']);
select public.z8_patch('public.legal_alerts(uuid)', array[
  'from public.legal_obligations o where o.company_id = p_company and o.status = ''open'' and o.due_on - td', 'from public.legal_obligations o where o.company_id = p_company and o.status = ''open'' and o.company_doc_id is null and o.due_on - td']);
select public.z8_patch('public.legal_obligation_done(uuid, text, date)', array[
  'ref_no, owner_user, owner_name, due_on, every_months, remind_days, notes)', 'ref_no, owner_user, owner_name, due_on, every_months, remind_days, notes, company_doc_id)',
  'o.every_months, o.remind_days, o.notes)', 'o.every_months, o.remind_days, o.notes, o.company_doc_id)']);
select public.z8_patch('public.grc_dashboard(uuid)', array[
  'from public.grc_obligations where company_id = p_company and active and next_due <= td + 14)', 'from public.grc_obligations where company_id = p_company and active and company_doc_id is null and next_due <= td + 14)']);
select public.z8_patch('public.grc_bell(uuid)', array[
  'from public.grc_obligations where company_id = p_company and active and next_due <= td + 14)', 'from public.grc_obligations where company_id = p_company and active and company_doc_id is null and next_due <= td + 14)']);
drop function public.z8_patch(regprocedure, text[]);

revoke all on function public.lob_cdoc_link(), public.gob_cdoc_link(), public.cdoc_sync_links(), public.le_self_cr() from public, anon, authenticated;
revoke all on function public.cdoc_brief(uuid) from public, anon;
grant execute on function public.cdoc_brief(uuid) to authenticated;
notify pgrst, 'reload schema';
