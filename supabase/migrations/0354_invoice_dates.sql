-- 0354: Waad's own subscription invoice states when the contract was made, the period the payment covers and how it was paid
-- (E-Commerce Law, Implementing Regulations Art. 8: confirmation and date of the contract, when the service is given, the method of payment).
alter table public.platform_payments add column if not exists period_from date;
alter table public.platform_payments add column if not exists period_to date;
create or replace function public.g54_patch(p_fn regprocedure, p_pairs text[]) returns void language plpgsql set search_path = public as $$
declare src text := pg_get_functiondef(p_fn); i int := 1;
begin
  while i < array_length(p_pairs, 1) loop
    if position(p_pairs[i] in src) = 0 then raise exception '0354: text not found in %: %', p_fn, left(p_pairs[i], 80); end if;
    src := replace(src, p_pairs[i], p_pairs[i + 1]); i := i + 2;
  end loop;
  execute src;
end $$;
revoke all on function public.g54_patch(regprocedure, text[]) from public, anon, authenticated;
do $b$ begin
  perform public.g54_patch('public.platform_add_payment(uuid, numeric, date, text, uuid, integer, text, text)'::regprocedure, array[
    $q$    perform public.inst_pay(p_company, pay, p_amount, v_on, true);$q$, $q$    perform public.inst_pay(p_company, pay, p_amount, v_on, true);
    update public.platform_payments set period_from = (select min(due_on) from public.sub_instalments where payment_id = pay),
      period_to = (select sub_ends - case when sub_ends < contract_end then 1 else 0 end from public.company_subscriptions where company_id = p_company) where id = pay;$q$,
    $q$    update public.company_subscriptions set status = 'active', sub_ends = v_from + v_days,$q$, $q$    update public.platform_payments set period_from = v_from + 1, period_to = v_from + v_days where id = pay;
    update public.company_subscriptions set status = 'active', sub_ends = v_from + v_days,$q$]);
  perform public.g54_patch('public.card_pay_confirm(uuid, text, text, bigint, text, text)'::regprocedure, array[
    $q$  update public.company_subscriptions set status = 'active', sub_ends = v_from + c.days,$q$, $q$  update public.platform_payments set period_from = v_from + 1, period_to = v_from + c.days where id = pay;
  update public.company_subscriptions set status = 'active', sub_ends = v_from + c.days,$q$]);
  perform public.g54_patch('public.waad_invoice(uuid)'::regprocedure, array[
    $q$'method', p.method,$q$, $q$'method', p.method, 'period_from', p.period_from, 'period_to', p.period_to,
    'contract_on', (select coalesce(k.signed_on, k.starts_on) from public.platform_contracts k where k.company_id = p.company_id and k.kind = 'subscription' and k.starts_on <= coalesce(p.period_from, p.paid_on) order by k.starts_on desc limit 1),$q$]);
end $b$;
drop function public.g54_patch(regprocedure, text[]);
