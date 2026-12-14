-- Withdrawing a delegated «prepare payroll» (hr_pay_prep) now also withdraws the «view payroll» (hr_pay) that came with it, and
-- «correct attendance» (hr_att_edit) the «view attendance» (hr_att) (owner 2026-12-14: «اسحبها معه»). Before, the view stayed, so a
-- former delegate kept seeing every salary until HR noticed it. Both withdrawals are logged.
create or replace function public.dept_delegate_set(p_company uuid, p_user uuid, p_perm text, p_allowed boolean) returns void
language plpgsql security definer set search_path = public as $$
declare nm text := public.signer_name(p_company); view_perm text := case p_perm when 'hr_att_edit' then 'hr_att' when 'hr_pay_prep' then 'hr_pay' end;
begin
  if not public.delegate_ok(p_company, p_user) then raise exception 'لا يمكنك تفويض هذا الشخص: التفويض لموظفي قسمك فقط' using errcode = '42501'; end if;
  if not (p_perm = any(public.delegable_perms(p_company))) then raise exception 'لا يمكنك تفويض صلاحية ليست من قسمك' using errcode = '42501'; end if;
  if p_allowed then
    insert into public.dept_delegations(company_id, user_id, perm, granted_by, granted_by_name) values (p_company, p_user, p_perm, (select auth.uid()), nm)
      on conflict (company_id, user_id, perm) do nothing;
    if found then insert into public.dept_delegation_log(company_id, user_id, perm, action, by_user, by_name) values (p_company, p_user, p_perm, 'grant', (select auth.uid()), nm); end if;
    if view_perm is not null then
      insert into public.dept_delegations(company_id, user_id, perm, granted_by, granted_by_name) values (p_company, p_user, view_perm, (select auth.uid()), nm)
        on conflict (company_id, user_id, perm) do nothing;
    end if;
  else
    delete from public.dept_delegations where company_id = p_company and user_id = p_user and perm = p_perm;
    if found then insert into public.dept_delegation_log(company_id, user_id, perm, action, by_user, by_name) values (p_company, p_user, p_perm, 'revoke', (select auth.uid()), nm); end if;
    if view_perm is not null then
      delete from public.dept_delegations where company_id = p_company and user_id = p_user and perm = view_perm;
      if found then insert into public.dept_delegation_log(company_id, user_id, perm, action, by_user, by_name) values (p_company, p_user, view_perm, 'revoke', (select auth.uid()), nm); end if;
    end if;
  end if;
end $$;
revoke all on function public.dept_delegate_set(uuid, uuid, text, boolean) from public, anon;
grant execute on function public.dept_delegate_set(uuid, uuid, text, boolean) to authenticated;

-- delegates whose «prepare payroll» / «correct attendance» was already withdrawn lose the view that stayed behind
delete from public.dept_delegations v
 where v.perm in ('hr_pay', 'hr_att')
   and exists (select 1 from public.dept_delegation_log l where l.company_id = v.company_id and l.user_id = v.user_id and l.action = 'revoke'
                and l.perm = case v.perm when 'hr_pay' then 'hr_pay_prep' else 'hr_att_edit' end and l.at >= v.granted_at)
   and not exists (select 1 from public.dept_delegations p where p.company_id = v.company_id and p.user_id = v.user_id
                   and p.perm = case v.perm when 'hr_pay' then 'hr_pay_prep' else 'hr_att_edit' end);
