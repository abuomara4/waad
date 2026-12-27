-- 0384: the owner of a group lets people look into a subsidiary. The story first, with real records; 50_view_probe.sql then tries every table and
-- every function as such a person.
\set ON_ERROR_STOP 1
\set QUIET 1
reset role;
insert into auth.users(id, email) select md5('d84' || k)::uuid, k || '@d84.test' from unnest(array['own','cfo','hrm','buy','out','adm','emp','two']) k;
create function pg_temp.as84(k text) returns void language sql as $$ select set_config('request.jwt.claim.sub', md5('d84' || k)::uuid::text, false), set_config('request.jwt.claims', '{}', false) $$;
create function pg_temp.u84(k text) returns uuid language sql immutable as $$ select md5('d84' || k)::uuid $$;
select pg_temp.as84('own') \g /dev/null
select public.create_company('الأم 384', '300000000038413', '1010038401') as p84 \gset
update public.company_subscriptions set status = 'active', plan = 'enterprise', max_employees = 500, sub_ends = public.riyadh_today() + 300, modules = array['hr','finance','sales','purch','stock','proj'] where company_id = :'p84';
select public.group_create(:'p84', 'مجموعة 384') as g84 \gset
select public.group_company_create(:'g84', 'الفرعية أ 384', '300000000038423', '1010038402', true) as a84 \gset
select public.group_company_create(:'g84', 'الفرعية ب 384', '300000000038433', '1010038403', true) as b84 \gset
update public.company_subscriptions set status = 'active', plan = 'enterprise', max_employees = 500, sub_ends = public.riyadh_today() + 300, modules = array['hr','finance','sales','purch','stock','proj'] where company_id in (:'a84', :'b84');
insert into public.employees(company_id, emp_no, full_name, national_id, is_saudi, hire_date, basic, housing) values (:'p84', 'C1', 'فهد المالي', '1000003841', true, '2022-01-01', 20000, 5000), (:'p84', 'H1', 'نورة الموارد', '1000003842', true, '2022-01-01', 15000, 4000) ;
insert into public.members(company_id, user_id, role, employee_id) select :'p84', pg_temp.u84('cfo'), 'finance', id from public.employees where company_id = :'p84' and emp_no = 'C1';
insert into public.members(company_id, user_id, role, employee_id) select :'p84', pg_temp.u84('hrm'), 'hr', id from public.employees where company_id = :'p84' and emp_no = 'H1';
insert into public.members(company_id, user_id, role) values (:'p84', pg_temp.u84('buy'), 'accountant'), (:'a84', pg_temp.u84('adm'), 'admin'), (:'b84', pg_temp.u84('two'), 'employee');
insert into public.employees(company_id, emp_no, full_name, national_id, is_saudi, hire_date, basic, housing, iban) values (:'a84', 'S1', 'سالم الفرعي', '1000003843', true, '2023-01-01', 9000, 2000, 'SA0380000000608010167519') returning id as e84 \gset
insert into public.members(company_id, user_id, role, employee_id) values (:'a84', pg_temp.u84('emp'), 'employee', :'e84');
insert into public.requests(company_id, employee_id, kind, sub, from_date, to_date, days, route, step, status) values (:'a84', :'e84', 'leave', 'annual', public.riyadh_today() + 10, public.riyadh_today() + 12, 3, '{p}', 0, 'pending') returning id as r84 \gset
insert into public.warehouses(company_id, code, name) values (:'a84', 'W84', 'مستودع الفرعية');
insert into public.payroll_runs(company_id, year, month, status) values (:'a84', 2026, 1, 'draft') returning id as pr84 \gset
insert into public.payroll_lines(run_id, employee_id, basic, housing, transport, gross, net) values (:'pr84', :'e84', 9000, 2000, 0, 11000, 11000);
select pg_temp.as84('out') \g /dev/null
select public.create_company('غريبة 384', '300000000038443', '1010038404') as x84 \gset

-- ---------- before: nobody of the parent sees the subsidiary ----------
set role authenticated; select pg_temp.as84('cfo') \g /dev/null
select t.ok((select count(*) = 1 from public.my_companies()) and not public.is_member(:'a84') and (select count(*) = 0 from public.employees where company_id = :'a84'), 'delegate (0384): before it, the subsidiary is closed to the parent''s finance manager');
select t.err($$select public.group_view_open('$$ || :'a84' || $$')$$, '42501', 'delegate (0384): and cannot be opened');
-- ---------- who may give it ----------
select t.err(format('select public.group_delegate_add(%L, %L, array[%L]::uuid[], array[%L], null, %L)', :'g84', pg_temp.u84('cfo'), :'a84', 'all', 'لنفسي'), '42501', 'delegate (0384): nobody gives it to himself');
select t.err(format('select public.group_delegates_list(%L)', :'g84'), '42501', 'delegate (0384): the list is the group owner''s'); select t.err(format('select public.group_delegate_people(%L)', :'g84'), '42501', 'delegate (0384): and the people too');
select pg_temp.as84('out') \g /dev/null
select t.err(format('select public.group_delegate_add(%L, %L, array[%L]::uuid[], array[%L], null, %L)', :'g84', pg_temp.u84('out'), :'a84', 'all', 'غريب'), '42501', 'delegate (0384): an outsider is refused');
select t.err('select public.group_delegate_add(null, null, null, null, null, null)', '42501', 'delegate (0384): nothing chosen, refused');
select t.err('select * from public.group_delegates', 'permission denied', 'delegate (0384): the table is read through its functions'); select t.err('select * from public.group_view_opens', 'permission denied', 'delegate (0384): so are the visits');
select pg_temp.as84('own') \g /dev/null
select t.ok((select count(*) = 6 and bool_and(x->>'user_id' <> pg_temp.u84('own')::text) from jsonb_array_elements(public.group_delegate_people(:'g84')) x), 'delegate (0384): the owner picks among the accounts of his group', public.group_delegate_people(:'g84')::text);
select t.err(format('select public.group_delegate_add(%L, %L, array[%L]::uuid[], array[%L], null, %L)', :'g84', pg_temp.u84('out'), :'a84', 'all', 'من خارج المجموعة'), 'ليس مستخدما فعالا', 'delegate (0384): not somebody outside the group');
select t.err(format('select public.group_delegate_add(%L, %L, array[%L]::uuid[], array[%L], null, %L)', :'g84', pg_temp.u84('cfo'), :'x84', 'all', 'منشأة غريبة'), '42501', 'delegate (0384): not into a company outside the group');
select t.err(format('select public.group_delegate_add(%L, %L, array[%L]::uuid[], array[%L], null, %L)', :'g84', pg_temp.u84('cfo'), :'p84', 'all', 'منشأته'), 'مستخدم في', 'delegate (0384): not into a company where he has an account');
select t.err(format('select public.group_delegate_add(%L, %L, array[%L]::uuid[], array[%L], null, %L)', :'g84', pg_temp.u84('own'), :'a84', 'all', 'لنفسي'), 'مالك المجموعة', 'delegate (0384): the owner needs none');
select t.err(format('select public.group_delegate_add(%L, %L, array[%L]::uuid[], array[%L], null, %L)', :'g84', pg_temp.u84('cfo'), :'a84', 'owner', 'نطاق غريب'), 'اختر ما يطلع', 'delegate (0384): a made-up scope is refused');
select t.err(format('select public.group_delegate_add(%L, %L, array[%L]::uuid[], array[%L], %L, %L)', :'g84', pg_temp.u84('cfo'), :'a84', 'all', '2020-01-01', 'قديم'), 'تاريخ الانتهاء', 'delegate (0384): nor a date that passed');
select t.err(format('select public.group_delegate_add(%L, %L, array[%L]::uuid[], array[%L], null, %L)', :'g84', pg_temp.u84('cfo'), :'a84', 'all', ' '), 'سبب التفويض', 'delegate (0384): a reason is asked');
-- several people for one company, several companies for one person
select t.ok(public.group_delegate_add(:'g84', pg_temp.u84('cfo'), array[:'a84', :'b84']::uuid[], array['finance'], null, 'متابعة مالية') = 2 and public.group_delegate_add(:'g84', pg_temp.u84('hrm'), array[:'a84']::uuid[], array['hr'], public.riyadh_today() + 30, 'متابعة الموارد') = 1
  and public.group_delegate_add(:'g84', pg_temp.u84('buy'), array[:'a84']::uuid[], array['purch','stock'], null, 'متابعة المشتريات') = 1, 'delegate (0384): several people, several companies');

-- ---------- the finance manager looks ----------
select pg_temp.as84('cfo') \g /dev/null
select t.ok((select count(*) = 3 from public.my_companies()) and (select (array_agg(company_id))[1] = :'p84' from public.my_companies()) and (select 'viewer' = any(roles) and role = 'finance' and employee_id is null from public.my_companies() where company_id = :'a84'), 'delegate (0384): both companies are in his list, after his own, marked view only');
select t.ok(not public.is_member(:'a84') and (select count(*) = 0 from public.employees where company_id = :'a84'), 'delegate (0384): nothing answers before the visit is noted');
select t.ok((select public.group_view_open(:'a84')->'scopes' = '["finance"]'), 'delegate (0384): he opens it');
select t.ok(public.is_member(:'a84') and public.has_role(:'a84', array['finance']) and public.fin_can(:'a84', 'reports') and public.fin_can(:'a84', 'payroll') and not public.has_role(:'a84', array['owner','admin','hr']) and not public.fin_can(:'a84', 'hr_disc'), 'delegate (0384): he sees what finance sees, no more');
select t.ok((select count(*) > 30 from public.accounts where company_id = :'a84') and (select count(*) = 1 from public.payroll_runs where company_id = :'a84') and (select count(*) >= 0 from public.trial_balance(:'a84', '2026-12-31', null)), 'delegate (0384): the accounts, the payroll and the trial balance answer');
select t.ok((public.app_start(:'a84')->'c'->>'company_id') = :'a84' and jsonb_typeof(public.app_start(:'a84')->'ctx') = 'array', 'delegate (0384): the app starts there');
select t.ok(not public.is_member(:'b84') and (select count(*) = 0 from public.accounts where company_id = :'b84'), 'delegate (0384): the other subsidiary waits for its own visit');
-- ---------- and changes nothing ----------
create function pg_temp.no84(q text, n text) returns void language sql as $$ select t.err(q, 'للاطلاع فقط', 'view only (0384): ' || n) $$;
select pg_temp.no84(format('insert into public.analytic_dims(company_id, slot, name) values (%L, %L, %L)', :'a84', '1', 'مركز'), 'nothing is added to a table directly');
update public.companies set name = 'اسم آخر' where id = :'a84';
select t.ok((select name = 'الفرعية أ 384' from public.companies where id = :'a84'), 'view only (0384): the company''s settings are not even his to try');
select pg_temp.no84(format('select public.post_manual_journal(%L, public.riyadh_today(), %L, %L::jsonb)', :'a84', 'قيد', '[{"a":"1120","d":10},{"a":"3100","c":10}]'), 'no journal is posted');
select pg_temp.no84(format('select public.payroll_approve(%L)', :'pr84'), 'no payroll is approved');
select pg_temp.no84(format('select public.account_rename(%L, %L, %L, %L)', :'a84', '1100', 'صندوق آخر', 'Cash'), 'no account is renamed');
-- ---------- HR ----------
select pg_temp.as84('hrm') \g /dev/null
select public.group_view_open(:'a84') \g /dev/null
select t.ok((select count(*) = 1 and max(basic) = 9000 from public.employees where company_id = :'a84') and (select count(*) = 1 from public.requests_fp where company_id = :'a84') and (select count(*) = 0 from public.accounts where company_id = :'a84'), 'delegate (0384): HR sees the staff and their requests, not the books');
select pg_temp.no84(format('insert into public.employees(company_id, emp_no, full_name, national_id, is_saudi, hire_date, basic) values (%L, %L, %L, %L, true, %L, 5000)', :'a84', 'N1', 'جديد', '1000003849', '2026-01-01'), 'no employee is added');
select pg_temp.no84(format('update public.employees set basic = 1 where id = %L', :'e84'), 'no pay is changed'); select pg_temp.no84(format('update public.employees_fp set basic = 1 where id = %L', :'e84'), 'nor through the masked view'); select pg_temp.no84(format('delete from public.employees where id = %L', :'e84'), 'no employee is deleted');
select pg_temp.no84(format('insert into public.employees_fp(company_id, emp_no, full_name, national_id, is_saudi, hire_date, basic) values (%L, %L, %L, %L, true, %L, 5000)', :'a84', 'N1', 'جديد', '1000003849', '2026-01-01'), 'nor added through the masked view');
select pg_temp.no84(format('select public.save_with_files(%L, %L::jsonb, %L::jsonb)', 'document', jsonb_build_object('company_id', :'a84', 'employee_id', :'e84', 'doc_type', 'iqama', 'doc_no', '2000000001', 'expiry_date', '2027-01-01'), '[{"file_name":"a.pdf","mime":"application/pdf","size":10,"data":"JVBERi0xLjQK"}]'), 'no document or file is uploaded');
select t.ok(not public.can_act(r, 'p') and :'r84'::uuid <> all(public.my_actionable_requests(:'a84')), 'view only (0384): a request does not wait for him') from public.requests r where r.id = :'r84';
select t.err(format('select public.decide_request(%L, true, null)', :'r84'), 'للاطلاع فقط|غير مصرح|42501', 'view only (0384): he does not decide a leave');
select t.err(format('select public.reset_staff_password(%L, %L, %L)', :'a84', :'e84', 'Abcd-1234567'), '42501', 'view only (0384): nor reset a password'); select t.err(format('select public.staff_login_prepare(%L, %L, %L)', :'a84', :'e84', 'employee'), '42501', 'view only (0384): nor open an account');
select t.err(format('insert into public.members(company_id, user_id, role) values (%L, %L, %L)', :'a84', pg_temp.u84('hrm'), 'hr'), 'للاطلاع فقط|row-level', 'view only (0384): nor make himself a member');
select t.ok((select count(*) = 0 from public.my_chat_ids()) or not exists(select 1 from public.chat_channels c where c.company_id = :'a84'), 'view only (0384): chat is not shown to him');
-- ---------- purchasing and stock only ----------
select pg_temp.as84('buy') \g /dev/null
select public.group_view_open(:'a84') \g /dev/null
select t.ok(public.fin_can(:'a84', 'purch') and public.fin_can(:'a84', 'stock') and not public.fin_can(:'a84', 'reports') and not public.fin_can(:'a84', 'sales') and (select count(*) = 0 from public.employees where company_id = :'a84') and (select count(*) > 0 from public.warehouses where company_id = :'a84'), 'delegate (0384): purchasing and stock alone, without the staff or the books');
select t.err(format('select * from public.staff_directory(%L)', :'a84'), '42501', 'delegate (0384): nor the staff list'); select t.err(format('select * from public.trial_balance(%L, public.riyadh_today(), null)', :'a84'), '42501', 'delegate (0384): nor the trial balance');
-- ---------- his own company, untouched ----------
select pg_temp.as84('cfo') \g /dev/null
insert into public.analytic_dims(company_id, slot, name) values (:'p84', 1, 'مركز الأم');
select t.ok((select count(*) = 1 from public.analytic_dims where company_id = :'p84'), 'delegate (0384): in his own company he works as before');
reset role;
-- the parent's invoice to its sister reaches her inbox (0310): written there by his own right, not by the look
select set_config('request.jwt.claim.sub', '', false) \g /dev/null
insert into public.sales_settings(company_id, ic_inbox) values (:'a84', true) on conflict (company_id) do update set ic_inbox = true;
insert into public.items(company_id, code, name, type) values (:'p84', 'SV', 'خدمة 384', 'service') returning id as i84 \gset
insert into public.parties(company_id, kind, name, group_company_id) values (:'p84', 'customer', 'الفرعية أ', :'a84') returning id as c84 \gset
select pg_temp.as84('cfo') \g /dev/null
set role authenticated;
select public.group_view_open(:'a84') \g /dev/null
select public.post_sales_invoice(:'p84', jsonb_build_object('party', :'c84', 'date', public.riyadh_today(), 'lines', jsonb_build_array(jsonb_build_object('item', :'i84', 'qty', 1, 'price', 1000, 'vat', 15)))) as inv84 \gset
reset role;
select t.ok((select count(*) = 1 from public.ic_docs where company_id = :'a84' and src_invoice = :'inv84'), 'delegate (0384): his company''s invoice still reaches the sister company''s inbox');
-- ---------- nobody else changes: approvers, recipients, limits ----------
select t.ok((select count(*) = 3 from public.members where company_id = :'a84') and not exists(select 1 from public.members where company_id = :'a84' and user_id in (pg_temp.u84('cfo'), pg_temp.u84('hrm'))), 'delegate (0384): no seat of the subsidiary is taken');
-- ---------- what the subsidiary sees ----------
set role authenticated; select pg_temp.as84('adm') \g /dev/null
select t.ok((select count(*) = 3 and bool_and(x->>'state' is null) and bool_or(x->>'name' = 'فهد المالي' and jsonb_array_length(x->'opens') = 1) from jsonb_array_elements(public.company_viewers(:'a84')) x), 'delegate (0384): its admin sees who may look, since when, and the visits', public.company_viewers(:'a84')::text);
select t.err(format('select public.group_delegate_end(%L)', (select x->>'id' from jsonb_array_elements(public.company_viewers(:'a84')) x limit 1)), '42501', 'delegate (0384): and does not end it');
select pg_temp.as84('emp') \g /dev/null
select t.err(format('select public.company_viewers(%L)', :'a84'), '42501', 'delegate (0384): an employee does not see that list');
select pg_temp.as84('cfo') \g /dev/null
select t.err(format('select public.company_viewers(%L)', :'a84'), '42501', 'delegate (0384): nor the delegate');
-- ---------- the subsidiary's security rules hold for him there, not at home ----------
reset role; select set_config('request.jwt.claim.sub', '', false) \g /dev/null
update public.companies set mfa_required = true where id = :'a84'; set role authenticated;
select pg_temp.as84('cfo') \g /dev/null
select t.ok(not public.is_member(:'a84') and public.is_member(:'p84'), 'delegate (0384): two-step verification asked by the subsidiary closes it alone'); select t.err(format('select public.group_view_open(%L)', :'a84'), 'بخطوتين', 'delegate (0384): and says so');
select set_config('request.jwt.claims', '{"aal":"aal2"}', false) \g /dev/null
select t.ok(public.is_member(:'a84'), 'delegate (0384): with it the subsidiary opens'); select set_config('request.jwt.claims', '{}', false) \g /dev/null
reset role; select set_config('request.jwt.claim.sub', '', false) \g /dev/null
update public.companies set mfa_required = false, allowed_domains = '{else.test}' where id = :'a84'; set role authenticated;
select pg_temp.as84('cfo') \g /dev/null
select t.ok(not public.is_member(:'a84') and public.is_member(:'p84'), 'delegate (0384): so does its list of e-mail domains'); reset role; select set_config('request.jwt.claim.sub', '', false) \g /dev/null
update public.companies set allowed_domains = '{}' where id = :'a84';
-- field privacy of the subsidiary
insert into public.field_privacy(company_id, matrix) values (:'a84', '{"iban":{"hr":"mask","finance":"mask"},"pay":{"finance":"mask"}}'); set role authenticated;
select pg_temp.as84('hrm') \g /dev/null
select t.ok((select count(*) = 0 from public.employees where company_id = :'a84') and (select count(*) = 1 and max(iban) like '%•%' from public.employees_fp where company_id = :'a84'), 'delegate (0384): what the subsidiary hides from its HR is hidden from him', (select max(iban) from public.employees_fp where company_id = :'a84'));
reset role; select set_config('request.jwt.claim.sub', '', false) \g /dev/null
delete from public.field_privacy where company_id = :'a84';
-- ---------- the ends ----------
update public.group_view_opens set last_at = now() - interval '25 hours' where company_id = :'a84'; select pg_temp.as84('hrm') \g /dev/null
set role authenticated;
select t.ok(not public.is_member(:'a84') and public.group_view_open(:'a84') is not null, 'delegate (0384): a day later the visit is noted again') ; select t.ok(public.is_member(:'a84'), 'delegate (0384): then it answers');
reset role; update public.group_delegates set until = public.riyadh_today() - 1 where user_id = pg_temp.u84('hrm'); set role authenticated;
select t.ok(not public.is_member(:'a84') and (select count(*) = 1 from public.my_companies()), 'delegate (0384): on its date it ends by itself'); select t.err(format('select public.group_view_open(%L)', :'a84'), 'انتهى تفويضك', 'delegate (0384): and says so');
select pg_temp.as84('own') \g /dev/null
select public.group_delegate_end((select (x->>'id')::uuid from jsonb_array_elements(public.group_delegates_list(:'g84')) x where x->>'name' = 'فهد المالي' and x->>'company_id' = :'a84')) \g /dev/null
select pg_temp.as84('cfo') \g /dev/null
select t.ok(not public.is_member(:'a84') and (select count(*) = 2 from public.my_companies()), 'delegate (0384): the owner ends it at once');
reset role; select public.group_delegates_settle() \g /dev/null
select t.ok((select end_reason = 'date' from public.group_delegates where user_id = pg_temp.u84('hrm')), 'delegate (0384): the passed date is written down');
-- the person leaves the group, and coming back does not bring it back
update public.employees set end_date = public.riyadh_today() - 1, end_reason = 'resign' where company_id = :'p84' and emp_no = 'C1'; set role authenticated;
select t.ok((select count(*) = 0 from public.my_companies()), 'delegate (0384): no account left in the group, no look'); reset role; select public.group_delegates_settle() \g /dev/null
update public.employees set end_date = null, end_reason = null where company_id = :'p84' and emp_no = 'C1'; set role authenticated;
select t.ok((select count(*) = 1 from public.my_companies()), 'delegate (0384): coming back does not bring it back'); reset role;
-- the subsidiary leaves the group
select pg_temp.as84('own') \g /dev/null
set role authenticated;
select public.group_delegate_add(:'g84', pg_temp.u84('cfo'), array[:'b84']::uuid[], array['all'], null, 'كل الإدارات') \g /dev/null
select public.group_company_remove(:'b84') \g /dev/null
select t.ok((select count(*) = 1 from jsonb_array_elements(public.group_delegates_list(:'g84')) x where x->>'company_id' = :'b84' and x->>'state' = 'company'), 'delegate (0384): it ends when the subsidiary leaves the group'); reset role;
-- membership there replaces it
select pg_temp.as84('own') \g /dev/null
insert into public.members(company_id, user_id, role) values (:'a84', pg_temp.u84('buy'), 'accountant'); select public.group_delegates_settle() \g /dev/null
select t.ok((select end_reason = 'member' from public.group_delegates where user_id = pg_temp.u84('buy')), 'delegate (0384): an account in the subsidiary takes its place');
select t.ok((select count(*) >= 6 from public.audit_log where company_id = :'a84' and entity = 'group_delegates'), 'delegate (0384): every change is in the subsidiary''s log');
select t.ok(not exists(select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname ~ '^view_' and p.proname not in ('view_cos') or p.proname in ('group_delegates_settle', 'group_delegate_need')) and p.prorettype <> 'trigger'::regtype
   and p.proname in ('view_state','view_sec','view_rows','view_on','view_roles','view_perm','view_mark','view_has','view_can','view_in','view_no_staff','view_seat','view_direct','view_stop','view_open_tables','view_name','view_json','group_delegates_settle','group_delegate_need') and (has_function_privilege('authenticated', p.oid, 'execute') or has_function_privilege('anon', p.oid, 'execute'))), 'delegate (0384): helpers are closed');
select set_config('request.jwt.claim.sub', '', false), set_config('request.jwt.claims', '{}', false) \g /dev/null
select format('%s passed, %s failed', count(*) filter (where ok), count(*) filter (where not ok)) as summary from t.results \gset
\warn :summary
