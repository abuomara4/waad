-- 0417: Waad's own papers (the owner, 2 January 2027): receipt and payment vouchers, a certificate of thanks and the cover of the service agreement.
-- They belong to Waad, not to the subscribers: only the team member with the finance right makes them, and only the platform owner signs them.
create table if not exists public.platform_docs (
  id uuid primary key default gen_random_uuid(), no text not null unique, kind text not null check (kind in ('receipt', 'payment', 'thanks', 'agreement')), party text not null check (length(party) between 1 and 200), doc_on date not null,
  amount numeric(14,2) check (amount is null or amount > 0), data jsonb not null default '{}'::jsonb check (jsonb_typeof(data) = 'object' and length(data::text) <= 8000), seller jsonb not null, sign jsonb,
  payment_id uuid references public.platform_payments(id) on delete set null, void_reason text check (length(void_reason) <= 300), voided_at timestamptz, created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  check (kind not in ('receipt', 'payment') or amount is not null));
alter table public.platform_docs enable row level security;
revoke all on public.platform_docs from anon, authenticated;
create unique index if not exists platform_docs_one_receipt on public.platform_docs(payment_id) where payment_id is not null and voided_at is null;
drop trigger if exists a0_view_guard on public.platform_docs; create trigger a0_view_guard before insert or update or delete on public.platform_docs for each row execute function public.view_guard();
drop trigger if exists z9_platform_act on public.platform_docs; create trigger z9_platform_act after insert or update or delete on public.platform_docs for each row execute function public.platform_act();

create or replace function public.platform_doc_save(p jsonb) returns text language plpgsql security definer set search_path = public as $$
declare k text := p->>'kind'; pre text; yr text := to_char(public.riyadh_today(), 'YYYY'); n int; v_no text; nm text := nullif(btrim(p->>'party'), ''); am numeric := nullif(p->>'amount', '')::numeric; dd date := coalesce(nullif(p->>'doc_on', '')::date, public.riyadh_today());
  pay public.platform_payments; o public.platform_offer; sg jsonb;
begin
  perform public.platform_guard(); perform public.platform_need('billing');
  pre := case k when 'receipt' then 'RV' when 'payment' then 'PV' when 'thanks' then 'TC' when 'agreement' then 'AG' end;
  if pre is null then raise exception 'اختر نوع المستند'; end if;
  if nm is null then raise exception 'اكتب الاسم في المستند'; end if;
  if length(nm) > 200 then raise exception 'الاسم طويل'; end if;
  if k in ('receipt', 'payment') and (am is null or am <= 0 or am > 100000000) then raise exception 'اكتب المبلغ'; end if;
  if k in ('receipt', 'payment') and dd > public.riyadh_today() then raise exception 'تاريخ السند لا يكون في المستقبل'; end if;
  if p ? 'data' and (jsonb_typeof(p->'data') <> 'object' or length((p->'data')::text) > 8000) then raise exception 'نص المستند طويل'; end if;
  if nullif(p->>'payment', '') is not null then
    select * into pay from public.platform_payments where id = (p->>'payment')::uuid;
    if pay.id is null or k <> 'receipt' then raise exception 'الدفعة غير موجودة'; end if;
    if am <> pay.amount then raise exception 'مبلغ السند يساوي مبلغ الدفعة'; end if;
    if exists(select 1 from public.platform_docs where payment_id = pay.id and voided_at is null) then raise exception 'لهذه الدفعة سند قبض سابق: افتحه من القائمة أو ألغه أولا'; end if;
  end if;
  if coalesce((p->>'signed')::boolean, false) then
    if not public.platform_is_super() then raise exception 'الختم والتوقيع يضعهما مالك منصة وعد' using errcode = '42501'; end if;
    select * into o from public.platform_offer where id;
    if o.sign_img is null and o.stamp_img is null then raise exception 'ارفع صورة التوقيع أو الختم أولا'; end if;
    sg := jsonb_build_object('sign_img', o.sign_img, 'stamp_img', o.stamp_img, 'name', o.sign_name, 'title', o.sign_title);
  end if;
  perform pg_advisory_xact_lock(hashtext('waad_doc'));
  select coalesce(max(substr(no, 9)::int), 0) + 1 into n from public.platform_docs where no like pre || '-' || yr || '-%';
  v_no := pre || '-' || yr || '-' || public.pad_no(n, 4);
  insert into public.platform_docs(no, kind, party, doc_on, amount, data, seller, sign, payment_id)
  values (v_no, k, nm, dd, case when k in ('receipt', 'payment') then round(am, 2) end, coalesce(p->'data', '{}'::jsonb), public.inv_snapshot(null, null)->'seller', sg, pay.id);
  return v_no;
end $$;
create or replace function public.platform_docs_list() returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.platform_guard(); perform public.platform_need('billing');
  return coalesce((select jsonb_agg(jsonb_build_object('no', d.no, 'kind', d.kind, 'party', d.party, 'on', d.doc_on, 'amount', d.amount, 'void', d.void_reason, 'payment', d.payment_id, 'at', d.created_at) order by d.created_at desc)
    from (select * from public.platform_docs order by created_at desc limit 500) d), '[]'::jsonb);
end $$;
create or replace function public.platform_doc_get(p_no text) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare d public.platform_docs;
begin
  perform public.platform_guard(); perform public.platform_need('billing');
  select * into d from public.platform_docs where no = p_no;
  if d.id is null then raise exception 'المستند غير موجود'; end if;
  return jsonb_build_object('no', d.no, 'kind', d.kind, 'party', d.party, 'on', d.doc_on, 'amount', d.amount, 'data', d.data, 'seller', d.seller, 'sign', d.sign, 'void', d.void_reason);
end $$;
-- a paper given to somebody is cancelled with its reason and keeps its number: it is never deleted
create or replace function public.platform_doc_void(p_no text, p_reason text) returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.platform_guard(); perform public.platform_need('billing');
  if nullif(btrim(p_reason), '') is null then raise exception 'اكتب سبب الإلغاء'; end if;
  update public.platform_docs set void_reason = left(btrim(p_reason), 300), voided_at = now() where no = p_no and voided_at is null;
  if not found then raise exception 'المستند غير موجود'; end if;
end $$;
do $$ declare f regprocedure; begin
  for f in select oid::regprocedure from pg_proc where pronamespace = 'public'::regnamespace and proname in ('platform_doc_save', 'platform_docs_list', 'platform_doc_get', 'platform_doc_void') loop
    execute format('revoke all on function %s from public, anon', f); execute format('grant execute on function %s to authenticated', f); end loop; end $$;
notify pgrst, 'reload schema';
