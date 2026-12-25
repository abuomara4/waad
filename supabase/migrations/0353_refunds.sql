-- 0353: money returned to a customer. The payment and its invoice stay as they are; the refund is a credit note of its own with its own number
-- (CN-YYYY-0001), tied to that invoice, never more than what is left of it. It lowers the revenue of the day it was paid back, the customer sees
-- and prints it beside the invoices, and the team may set the day the subscription ends in the same step. Terms: a refund follows a material
-- failure by Waad, pro rata to the months left; the form suggests that share, the team decides.
create table if not exists public.platform_refunds (
  id uuid primary key default gen_random_uuid(), payment_id uuid references public.platform_payments(id) on delete restrict, for_company uuid, company_name text,
  note_no text unique, amount numeric not null check (amount > 0), paid_on date not null, method text not null check (method in ('transfer','card','cash','other')),
  reason text not null check (length(btrim(reason)) between 3 and 300), created_by uuid default auth.uid(), created_at timestamptz not null default now());
create index if not exists platform_refunds_payment_id_fk on public.platform_refunds(payment_id);
create index if not exists platform_refunds_company on public.platform_refunds(for_company);
alter table public.platform_refunds enable row level security;
revoke all on public.platform_refunds from anon, authenticated;

create or replace function public.platform_refund_add(p_payment uuid, p_amount numeric, p_on date, p_method text, p_reason text, p_end date default null) returns text
language plpgsql security definer set search_path = public as $$
declare p public.platform_payments; done numeric; y text; n int; no text; d date := coalesce(p_on, public.riyadh_today()); s public.company_subscriptions;
begin
  perform public.platform_need('billing'); perform public.platform_guard();
  select * into p from public.platform_payments where id = p_payment for update;
  if not found then raise exception 'الدفعة غير موجودة'; end if;
  if coalesce(p_amount, 0) <= 0 then raise exception 'اكتب المبلغ'; end if;
  if d < p.paid_on or d > public.riyadh_today() then raise exception 'تاريخ الرد بين تاريخ الدفعة واليوم'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب الرد'; end if;
  select coalesce(sum(amount), 0) into done from public.platform_refunds where payment_id = p_payment;
  if round(p_amount, 2) > p.amount - done then raise exception 'المتبقي القابل للرد من هذه الدفعة %', p.amount - done; end if;
  if p_end is not null then
    perform public.platform_need('subs');
    select * into s from public.company_subscriptions where company_id = p.company_id for update;
    if s.sub_of is not null then raise exception 'اشتراك هذه المنشأة ضمن اشتراك المجموعة: عدّله من المنشأة التي تدفع'; end if;
    if p_end < public.riyadh_today() - 1 then raise exception 'تاريخ إنهاء الاشتراك اليوم أو بعده'; end if;
    if s.sub_ends is not null and p_end > s.sub_ends and s.bill_mode is distinct from 'instalments' then raise exception 'تاريخ الإنهاء بعد نهاية الاشتراك الحالية'; end if;
  end if;
  y := to_char(d, 'YYYY');
  insert into public.platform_inv_seq(yr, last) values ('CN' || y, 1) on conflict (yr) do update set last = platform_inv_seq.last + 1 returning last into n;
  no := 'CN-' || y || '-' || public.pad_no(n, 4);
  insert into public.platform_refunds(payment_id, for_company, company_name, note_no, amount, paid_on, method, reason)
  values (p_payment, p.company_id, coalesce((select name from public.companies where id = p.company_id), p.company_name), no, round(p_amount, 2), d, coalesce(p_method, 'transfer'), btrim(p_reason));
  if p_end is not null then   -- the contract ends that day; its schedule stays as a record, and what is unpaid in it is no longer asked for
    update public.company_subscriptions set sub_ends = p_end, bill_mode = case when bill_mode = 'instalments' then 'year' else bill_mode end, contract_end = case when contract_end is not null then least(contract_end, p_end) end, updated_at = now() where company_id = p.company_id;
  end if;
  return no;
end $$;

create or replace function public.platform_refunds_of(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.platform_need('billing'); perform public.platform_guard();
  return coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'payment', r.payment_id, 'no', r.note_no, 'amount', r.amount, 'paid_on', r.paid_on, 'method', r.method, 'reason', r.reason) order by r.paid_on desc, r.created_at desc)
    from public.platform_refunds r where r.for_company = p_company), '[]'::jsonb);
end $$;

create or replace function public.g53_patch(p_fn regprocedure, p_pairs text[]) returns void language plpgsql set search_path = public as $$
declare src text := pg_get_functiondef(p_fn); i int := 1;
begin
  while i < array_length(p_pairs, 1) loop
    if position(p_pairs[i] in src) = 0 then raise exception '0353: text not found in %: %', p_fn, left(p_pairs[i], 80); end if;
    src := replace(src, p_pairs[i], p_pairs[i + 1]); i := i + 2;
  end loop;
  execute src;
end $$;
revoke all on function public.g53_patch(regprocedure, text[]) from public, anon, authenticated;
do $b$ begin
  perform public.g53_patch('public.platform_delete_payment(uuid)'::regprocedure, array[
    $q$  insert into public.platform_payments_void$q$, $q$  if exists(select 1 from public.platform_refunds where payment_id = p_id) then raise exception 'رُدّ جزء من هذه الدفعة للعميل، فلا تُحذف'; end if;   -- 0353
  insert into public.platform_payments_void$q$]);
  -- the revenue list and the customer's invoices carry the refund as a negative line
  perform public.g53_patch('public.platform_payments_list(date, date)'::regprocedure, array[
    $q$   where p.paid_on between coalesce(p_from, '2000-01-01') and coalesce(p_to, '2999-12-31') order by p.paid_on desc, p.created_at desc;$q$,
    $q$   where p.paid_on between coalesce(p_from, '2000-01-01') and coalesce(p_to, '2999-12-31')
   union all
   select r.id, r.for_company, coalesce(c.name, r.company_name), -r.amount, r.paid_on, r.method, null::text, null::int, r.reason, r.note_no from public.platform_refunds r left join public.companies c on c.id = r.for_company
    where r.paid_on between coalesce(p_from, '2000-01-01') and coalesce(p_to, '2999-12-31')
   order by 5 desc, 10 desc;$q$]);
  perform public.g53_patch('public.my_waad_invoices(uuid)'::regprocedure, array[
    $q$    where p.company_id = p_company order by p.paid_on desc, p.created_at desc;$q$,
    $q$    where p.company_id = p_company
    union all select r.id, r.note_no, r.paid_on, -r.amount, null::text, null::int from public.platform_refunds r where r.for_company = p_company
    order by 3 desc, 2 desc;$q$]);
end $b$;
drop function public.g53_patch(regprocedure, text[]);

-- the credit note, in the shape waad_invoice() gives
create or replace function public.waad_credit_note(p_refund uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare r public.platform_refunds; v jsonb; rate numeric; net numeric;
begin
  select * into r from public.platform_refunds where id = p_refund;
  if not found then raise exception 'الإشعار غير موجود'; end if;
  if not coalesce(public.is_platform_admin() or public.has_role(r.for_company, array['owner','admin']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  v := public.waad_invoice(r.payment_id); rate := (v->>'rate')::numeric; net := round(r.amount / (1 + rate / 100), 2);
  return v || jsonb_build_object('id', r.id, 'no', r.note_no, 'date', r.paid_on, 'at', r.created_at, 'method', r.method, 'days', null, 'note', r.reason, 'credit', true, 'ref', v->>'no', 'ref_date', v->>'date',
    'total', r.amount, 'net', net, 'vat', r.amount - net);
end $$;
revoke all on function public.platform_refund_add(uuid, numeric, date, text, text, date), public.platform_refunds_of(uuid), public.waad_credit_note(uuid) from public, anon, authenticated;
grant execute on function public.platform_refund_add(uuid, numeric, date, text, text, date), public.platform_refunds_of(uuid), public.waad_credit_note(uuid) to authenticated;
