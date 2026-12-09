-- 0222: document numbers past 9,999 (found by the load test 2026-12-09). lpad() CUTS a longer string: lpad('10000', 4, '0') = '1000',
-- so a company's 10,000th journal entry (or invoice, bill, receipt…) was numbered like its 1,000th and refused as a duplicate —
-- a large company would stop posting. Numbers keep four digits up to 9,999 and simply grow after it (AJ-9999, AJ-10000).
create or replace function public.pad_no(n bigint, w int) returns text
language sql immutable set search_path = public as $$
  select case when length(n::text) >= w then n::text else lpad(n::text, w, '0') end
$$;
revoke all on function public.pad_no(bigint, int) from public, anon, authenticated;   -- used inside the numbering functions only

create or replace function public.next_doc_no(p_company uuid, p_kind text) returns text
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  insert into public.doc_sequences(company_id, kind, last_no) values (p_company, p_kind, 1)
  on conflict (company_id, kind) do update set last_no = doc_sequences.last_no + 1
  returning last_no into n;
  return p_kind || '-' || public.pad_no(n, 4);
end $$;

-- forms (F-YYYY-NNNN) and Waad's own invoices (W-YYYY-NNNN): the same fix
CREATE OR REPLACE FUNCTION public.form_issue(p_company uuid, p_template text, p_title text, p_subject text, p_lang text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare y text := to_char((now() at time zone 'Asia/Riyadh')::date, 'YYYY'); n int; v text;
begin
  if not public.forms_can(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform pg_advisory_xact_lock(hashtext('form_issue:' || p_company::text));
  select count(*) + 1 into n from public.form_issues where company_id = p_company and no like 'F-' || y || '-%';
  v := 'F-' || y || '-' || public.pad_no(n, 4);
  insert into public.form_issues(company_id, no, template, title, subject_name, lang)
  values (p_company, v, left(coalesce(p_template, 'custom'), 120), left(coalesce(nullif(trim(p_title), ''), '—'), 160), left(nullif(trim(p_subject), ''), 200), case when p_lang = 'en' then 'en' else 'ar' end);
  return v;
end $function$;

CREATE OR REPLACE FUNCTION public.platform_payments_number()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare y text := to_char(coalesce(new.paid_on, current_date), 'YYYY'); n int;
begin
  if new.inv_no is null then
    perform pg_advisory_xact_lock(hashtext('waad_inv_' || y));
    select coalesce(max(substr(inv_no, 8)::int), 0) + 1 into n from public.platform_payments where inv_no like 'W-' || y || '-%';
    new.inv_no := 'W-' || y || '-' || public.pad_no(n, 4);
  end if;
  return new;
end $function$;
notify pgrst, 'reload schema';
