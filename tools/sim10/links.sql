-- The only wanted crossings between companies: a view-only delegate in each of the two groups, an accounting office that audits one company, a law firm that got one request.
do $$
declare a uuid; g uuid; fa uuid; fl uuid; e uuid; r uuid; y int := extract(year from public.riyadh_today())::int; pw text := (select encrypted_password from auth.users where id = md5('s10platform')::uuid);
begin
  select s.id, c.group_id into a, g from s10.co s join public.companies c on c.id = s.id where s.k = 'c802';
  perform s10.as_(s10.u('c802', 1)); perform public.group_delegate_add(g, s10.u('c802', 4), array[(select id from s10.co where k = 'g802')], array['finance'], null, 'متابعة مالية الشركة التابعة');
  select c.group_id into g from s10.co s join public.companies c on c.id = s.id where s.k = 'c309';
  perform s10.as_(s10.u('c309', 1)); perform public.group_delegate_add(g, s10.u('c309', 3), array[(select id from s10.co where k = 'g309')], array['hr'], null, 'متابعة موظفي الشركة التابعة');
  perform s10.as_(md5('s10platform')::uuid);
  fa := public.platform_law_firm_save(jsonb_build_object('kind', 'acct', 'name', 'مكتب تدقيقان للمحاسبة', 'license_no', 'AC-S10', 'email', 'office@acct.test', 'offers', '["books","audit"]'::jsonb));
  fl := public.platform_law_firm_save(jsonb_build_object('name', 'مكتب مرافعانا للمحاماة', 'license_no', 'LW-S10', 'email', 'office@law.test'));
  insert into auth.users(id, email, encrypted_password) values (md5('s10acct')::uuid, 'boss@acct.test', pw), (md5('s10law')::uuid, 'boss@law.test', pw);
  insert into public.law_firm_users(user_id, firm_id, username, name, role) values (md5('s10acct')::uuid, fa, 'boss', 'مدير تدقيقان', 'manager'), (md5('s10law')::uuid, fl, 'boss', 'مدير مرافعانا', 'manager');
  perform s10.as_(s10.u('c100', 1));
  e := public.acct_engage((select id from s10.co where k = 'c100'), jsonb_build_object('role', 'audit', 'firm', fa, 'fy_from', y, 'fy_to', y, 'contact_name', 'المدير المالي', 'appointed_by', 'partners', 'appointed_on', least(make_date(y, 1, 5), public.riyadh_today()), 'ends_on', public.riyadh_today() + 90), true);
  if (select status from public.acct_engagements where id = e) = 'owner_wait' then perform public.acct_approve(e, true, true); end if;
  perform s10.as_(md5('s10acct')::uuid); perform public.acct_decide(e, true, '{"independent":true,"no_role":true,"no_shares":true,"no_work":true,"secrecy":true}');
  perform s10.as_(s10.u('c400', 1)); r := public.law_request_open((select id from s10.co where k = 'c400'), fl, 'فصل موظف', 'نحتاج رأيا في إنهاء عقد موظف نخلانيا', 'المالك', '0551112222', 'owner@c400.test', null, false, true);
end $$;
