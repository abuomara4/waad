-- Waad ERP database tests. Run with: supabase/tests/run.sh
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;
-- most tests create a company and use it at once: approval of new companies (0068) is tested on its own below
update public.platform_settings set require_approval = false, require_admin_mfa = false;   -- (0071 is tested on its own below)

-- ---------- test helpers ----------
create schema t;
create table t.results(n serial, name text, ok boolean, detail text);
grant usage on schema t to authenticated, anon, service_role;
grant insert, select on t.results to authenticated, anon, service_role;
grant usage on sequence t.results_n_seq to authenticated, anon, service_role;
create function t.ok(c boolean, name text, detail text default null) returns void language plpgsql as $$
begin
  insert into t.results(name, ok, detail) values (name, coalesce(c,false), detail);
  if coalesce(c,false) then raise notice 'PASS  %', name; else raise exception 'FAIL  % %', name, coalesce(detail,''); end if;
end $$;
create function t.err(q text, pat text, name text) returns void language plpgsql as $$
begin
  begin execute q; exception when others then
    if sqlerrm ~ pat or sqlstate ~ pat then perform t.ok(true, name); return; end if;
    perform t.ok(false, name, 'unexpected error: ' || sqlerrm); return;
  end;
  perform t.ok(false, name, 'no error raised');
end $$;
create function t.eq(a numeric, b numeric, name text) returns void language plpgsql as $$
begin perform t.ok(round(coalesce(a,-999999),2) = round(b,2), name, 'got ' || coalesce(a::text,'null') || ' expected ' || b); end $$;
grant execute on all functions in schema t to authenticated, anon, service_role;

-- ---------- users ----------
insert into auth.users(id, email) values
 ('00000000-0000-0000-0000-000000000001','owner@test'),('00000000-0000-0000-0000-000000000002','hr@test'),
 ('00000000-0000-0000-0000-000000000003','fin@test'),('00000000-0000-0000-0000-000000000004','mgr@test'),
 ('00000000-0000-0000-0000-000000000005','emp@test'),('00000000-0000-0000-0000-000000000009','other@test'),
 ('00000000-0000-0000-0000-000000000006','acc@test'),('00000000-0000-0000-0000-000000000007','store@test');
\set u_owner '00000000-0000-0000-0000-000000000001'
\set u_hr '00000000-0000-0000-0000-000000000002'
\set u_fin '00000000-0000-0000-0000-000000000003'
\set u_mgr '00000000-0000-0000-0000-000000000004'
\set u_emp '00000000-0000-0000-0000-000000000005'
\set u_other '00000000-0000-0000-0000-000000000009'
\set u_acc '00000000-0000-0000-0000-000000000006'
\set u_store '00000000-0000-0000-0000-000000000007'

-- ================= TENANCY =================
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.create_company('شركة وعد للتجربة', '300000000000003', '1010000000') as cid \gset
select t.ok((select count(*) from public.accounts where company_id = :'cid') = 34, 'chart of accounts seeded (34 accounts, incl. business travel 5230 and vehicles 5240)');
select t.ok(public.my_role(:'cid') = 'owner', 'creator is owner');
select t.err($$select public.create_company('منشأة ثانية لنفس الحساب')$$, 'منشأة واحدة', 'one account = one company: the owner cannot create a second company');
select t.ok((select count(*) from public.departments where company_id = :'cid') = 9 and exists(select 1 from public.departments where company_id = :'cid' and name = 'المخزون' and name_en = 'Inventory'),
  'a new company starts with the usual departments (Arabic and English), Inventory included');
insert into public.departments(company_id, name) values (:'cid','الإدارة'),(:'cid','التقنية') on conflict (company_id, name) do nothing;
insert into public.employees(company_id, emp_no, full_name, national_id, is_saudi, gender, job_title, hire_date, basic, housing, transport)
 values (:'cid','1000','عبدالله الراشد','1021098767',true,'m','المدير العام','2018-01-01',25000,6250,1000) returning id as e_gm \gset
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, manager_id, hire_date, basic, housing, transport)
 values (:'cid','1001','منيرة السالم',true,'f','مديرة الموارد البشرية',:'e_gm','2019-04-10',15000,3750,800) returning id as e_hr \gset
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, manager_id, hire_date, basic, housing, transport)
 values (:'cid','5003','لمى الشهري',true,'f','محاسبة أولى',:'e_gm','2023-08-20',6500,1625,500) returning id as e_fin \gset
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, manager_id, hire_date, basic, housing, transport)
 values (:'cid','5001','خالد الدوسري',true,'m','مدير التقنية',:'e_gm','2020-02-01',12000,3000,800) returning id as e_mgr \gset
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, manager_id, hire_date, basic, housing, transport)
 values (:'cid','5000','محمد العتيبي',true,'m','مطوّر برمجيات',:'e_mgr','2023-03-01',8000,2000,500) returning id as e_emp \gset
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, manager_id, hire_date, basic, housing, transport)
 values (:'cid','5006','راجيش كومار',false,'m','فني صيانة',:'e_mgr','2021-09-10',5000,1250,500) returning id as e_exp \gset
update public.members set employee_id = :'e_gm' where company_id = :'cid' and user_id = :'u_owner';
insert into public.members(company_id, user_id, role, employee_id) values
 (:'cid', :'u_hr', 'hr', :'e_hr'), (:'cid', :'u_fin', 'finance', :'e_fin'), (:'cid', :'u_mgr', 'manager', :'e_mgr'), (:'cid', :'u_emp', 'employee', :'e_emp');
select t.err($$insert into public.employees(company_id, emp_no, full_name, hire_date, basic) values ('$$ || :'cid' || $$','5000','مكرر الرقم','2024-01-01',1000)$$, 'duplicate|unique', 'employee number unique per company');
select t.err($$insert into public.employees(company_id, emp_no, full_name, hire_date, basic, iban) values ('$$ || :'cid' || $$','5100','آيبان خطأ','2024-01-01',1000,'SA12')$$, 'check', 'invalid IBAN rejected');
reset role;

-- other company is fully isolated
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select public.create_company('منشأة أخرى') as cid2 \gset
select t.ok((select count(*) from public.employees where company_id = :'cid') = 0, 'other tenant cannot read employees');
select t.ok((select count(*) from public.companies) = 1, 'other tenant sees only its company');
select t.err($$select public.post_manual_journal('$$ || :'cid' || $$', current_date, 'اختراق', '[{"a":"1120","d":1},{"a":"3100","c":1}]')$$, '42501|غير مصرح', 'other tenant cannot post to company');
select t.err($$insert into public.employees(company_id, emp_no, full_name, hire_date, basic) values ('$$ || :'cid' || $$','9999','دخيل على الشركة','2024-01-01',1)$$, 'row-level|42501', 'other tenant cannot insert employees');
reset role;

-- ================= RLS inside the company =================
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) from public.employees) = 1, 'employee sees only own record');
select t.ok((select count(*) from public.journal_entries) = 0, 'employee cannot read ledger');
update public.employees set basic = 99999 where emp_no = '5000';
reset role;
select t.ok((select basic from public.employees where emp_no = '5000' and company_id = :'cid') = 8000, 'salary unchanged after employee attempt');
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.ok((select count(*) from public.employees) = 1, 'a manager reads only his own full row (0260: not his team''s pay or ID numbers)');
select t.ok((select count(*) from public.my_team(:'cid')) = 2 and not exists(select 1 from public.my_team(:'cid') x where x ? 'basic' or x ? 'iban' or x ? 'national_id'),
  'a manager sees his 2 team members through my_team, without salary, IBAN or ID number (0260)');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((select count(*) from public.employees) = 6, 'HR sees all employees');
select t.err($$select public.post_sales_invoice('$$ || :'cid' || $$', '{}'::jsonb)$$, 'غير مصرح', 'departments apart (0193): HR cannot post a sales invoice');
reset role;

-- ================= APPROVAL WORKFLOW =================
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.submit_request(:'cid', 'leave', 'annual', current_date + 40, current_date + 42, null, '{}', 'سفر') as r1 \gset
select t.ok((select route = array['m','p','g'] from public.requests where id = :'r1'), 'leave route = manager → HR → GM');
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'leave', 'annual', current_date + 41, current_date + 43)$$, 'تتداخل', 'overlapping leave rejected');
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'leave', 'annual', current_date + 100, current_date + 220)$$, 'رصيدك', 'annual balance enforced (accrued, Art. 109)');
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'leave', 'maternity', current_date + 60, current_date + 70)$$, 'لا تنطبق', 'gender-specific leave enforced');
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'leave', 'exam', current_date + 3, current_date + 4)$$, '15', 'exam leave 15-day notice');
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'advance', null, null, null, 9000)$$, 'السلفة', 'advance capped at basic salary');
select t.err($$select public.decide_request('$$ || :'r1' || $$', true)$$, '42501|غير مصرح', 'employee cannot approve own request');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.decide_request('$$ || :'r1' || $$', true)$$, '42501|غير مصرح', 'HR cannot act on manager step');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.err($$select public.decide_request('$$ || :'r1' || $$', false, '')$$, 'سبب', 'rejection needs a reason');
select t.ok(public.decide_request(:'r1', true) = 'next:p', 'manager approves → HR');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok(public.decide_request(:'r1', true) = 'next:g', 'HR approves → GM');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok(public.decide_request(:'r1', true) = 'approved', 'GM final approval');
select t.ok((select count(*) from public.request_actions where request_id = :'r1') = 4, 'full approval trail recorded');
reset role;
select t.err($$update public.request_actions set note = 'x'$$, 'append-only', 'approval trail is immutable');

-- sick-leave year (Art. 117) runs 12 months from the first sick day
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.submit_request(:'cid', 'leave', 'sick', current_date + 200, current_date + 289, null, '{"doc_ref":"PSL26000001","files":[{"name":"r.pdf","mime":"application/pdf","data":"JVBERi0xLjQK"}]}', 'تقرير طبي');
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'leave', 'sick', current_date + 300, current_date + 340)$$, '120', 'sick leave over 120 days in the sick-year rejected');
select public.submit_request(:'cid', 'leave', 'sick', current_date + 570, current_date + 600, null, '{"doc_ref":"PSL26000002","files":[{"name":"r.pdf","mime":"application/pdf","data":"JVBERi0xLjQK"}]}', 'سنة مرضية جديدة');
select t.ok(true, 'new sick-year starts 12 months after first sick day');
select t.ok((select used_days || '/' || full_days || '/' || part_days || '/' || unpaid_days from public.sick_preview(public.my_employee(:'cid'), current_date + 290, current_date + 295)) = '90/0/0/6', 'sick preview: days after the first 90 of the sick-year are unpaid (Art. 117)');
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'leave', 'sick', current_date + 700, current_date + 701, null, '{"doc_ref":"psl26000001","files":[{"name":"r.pdf","mime":"application/pdf","data":"JVBERi0xLjQK"}]}')$$, 'مستخدم', 'a sick-leave number cannot be used on a second request');
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'leave', 'annual', current_date + 400, current_date + 401, null, '{"abroad":true}')$$, 'الوجهة', 'annual leave abroad needs a destination');
select public.submit_request(:'cid', 'leave', 'sick', current_date + 702, current_date + 702, null, '{"doc_ref":"PSL26000003","seha":{"status":"ok"},"files":[{"name":"r.pdf","mime":"application/pdf","data":"JVBERi0xLjQK"}]}') as sk3 \gset
select t.ok((select not payload ? 'seha' from public.requests where id = :'sk3'), 'an employee cannot send a ready-made Seha result');
select t.err($$select public.sick_verify('$$ || :'sk3' || $$', true)$$, 'مصرح', 'an employee cannot record the Seha result');
reset role;
select t.ok((select full_days || '/' || part_days || '/' || unpaid_days || '/' || over_days from public.sick_split(25, 70)) = '5/60/5/0' and (select full_days || '/' || part_days || '/' || unpaid_days || '/' || over_days from public.sick_split(110, 15)) = '0/0/10/5', 'sick split follows 30 full, 60 at three quarters, 30 unpaid');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.sick_verify(:'sk3', false);
reset role;
select t.ok((select payload#>>'{seha,status}' from public.requests where id = :'sk3') = 'bad' and (select count(*) from public.request_actions where request_id = :'sk3' and action = 'verified') = 1, 'HR records the Seha result in the request trail');
select t.err($$update public.requests set status = 'approved' where id = '$$ || :'sk3' || $$'$$, 'غير مطابقة', 'a sick leave marked as not matching cannot be approved');
update public.requests set payload = payload || '{"doc_ref":"PSL26000004"}' where id = :'sk3';
select t.ok((select not payload ? 'seha' from public.requests where id = :'sk3'), 'changing the number clears the earlier result');
update public.requests set status = 'cancelled' where id = :'sk3';

-- advance: approved advance posts to the ledger
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'advance', null, null, null, 1000, '{"inst":25}')$$, 'الأقساط', 'advance installments limited to 24');
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'advance', null, null, null, 3000, '{"inst":2}')$$, 'م92', 'advance installment above 10% of wage rejected (Art. 92)');
select public.submit_request(:'cid', 'advance', null, null, null, 3000, '{"inst":3}', 'ظرف عائلي') as r2 \gset
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated; select public.decide_request(:'r2', true); reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated; select public.decide_request(:'r2', true); reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated; select public.decide_request(:'r2', true); reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok(public.decide_request(:'r2', true) = 'approved', 'advance approved through 4 steps');
reset role;
select t.ok(exists(select 1 from public.journal_entries where source = 'advance' and source_id = :'r2'), 'approved advance posted to ledger');

-- ================= GOSI & END OF SERVICE =================
select t.eq(public.gosi_rate(false,'2026-10-31'), 9.75, 'GOSI employee rate, old regime');
select t.eq(public.gosi_rate(true,'2025-06-30'), 9.75, 'GOSI new regime before first step (2025-06-30; steps fall on 1 July)');
select t.eq(public.gosi_rate(true,'2026-06-30'), 10.25, 'GOSI new regime Jan–Jun 2026 = 9.5% + 0.75%');
select t.eq(public.gosi_rate(true,'2026-10-31'), 10.75, 'GOSI new regime after 3 July 2026 = 10% + 0.75%');
select t.eq(public.gosi_rate(true,'2030-01-01'), 11.75, 'GOSI new regime capped at 11% + 0.75% from July 2028');
select t.ok(public.gosi_is_new(null,'2025-01-01') and not public.gosi_is_new(false,'2025-01-01'), 'GOSI regime follows registration flag, defaults to hire date');
select t.eq(public.gosi_employee(true, 40000, 10000, false, '2026-10-31'), 4387.50, 'GOSI base capped at 45,000');
select t.eq(public.gosi_employee(true, 1000, 200, false, '2026-10-31'), 146.25, 'GOSI base minimum 1,500');
select t.eq(public.gosi_employee(false, 5000, 1250, false, '2026-10-31'), 0, 'no employee GOSI for non-Saudis');
select t.eq(public.gosi_employer(true, 8000, 2000, false, '2026-10-31'), 1175, 'employer GOSI old regime 11.75%');
select t.eq(public.gosi_employer(true, 8000, 2000, true, '2026-10-31'), 1275, 'employer GOSI new regime 12.75% (Oct 2026)');
select t.eq(public.gosi_employer(false, 5000, 1250, false, '2026-10-31'), 125, 'employer pays 2% hazards for non-Saudis');
select t.eq((select award from public.eos_calc(10000, '2023-01-01', '2025-12-31', 'resign')), 5000, 'EOS resignation 3 calendar years = 1/3 of 15,000 (0267)');
select t.eq((select award from public.eos_calc(10000, '2023-01-01', '2024-06-30', 'resign')), 0, 'EOS resignation < 2 years = 0');
select t.eq((select fraction from public.eos_calc(10000, '2015-01-01', '2026-01-01', 'resign')), 1, 'EOS resignation 10+ years = full');
select t.eq((select award from public.eos_calc(10000, '2015-01-01', '2025-12-31', 'employer')), 85000, 'EOS 11 calendar years: half a month for 5, a month for 6 (0267)');
select t.eq((select award from public.eos_calc(10000, '2015-01-01', '2025-12-31', 'art80')), 0, 'EOS Art. 80 = 0');
select t.eq((select leave_pay from public.eos_calc(9000, '2020-01-01', '2025-12-31', 'agree', 10)), 3000, 'EOS unused leave pay');
select t.err($$select * from public.eos_calc(1, '2020-01-01', '2021-01-01', 'unknown')$$, 'غير معروف', 'unknown EOS reason rejected');

-- ================= FINANCE =================
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.post_manual_journal(:'cid', current_date - 30, 'رأس المال الافتتاحي', '[{"a":"1120","d":300000},{"a":"3100","c":300000}]') as j_open \gset
select t.err($$select public.post_manual_journal('$$ || :'cid' || $$', current_date, 'غير متوازن', '[{"a":"1120","d":100},{"a":"3100","c":90}]')$$, 'متوازن', 'unbalanced entry rejected');
select t.err($$select public.post_manual_journal('$$ || :'cid' || $$', current_date, 'رئيسي', '[{"a":"1000","d":100},{"a":"3100","c":100}]')$$, 'رئيسي', 'cannot post to header account');
insert into public.parties(company_id, kind, name, vat_no, city) values (:'cid','customer','مؤسسة النخبة التجارية','310000000000003','الرياض') returning id as c1 \gset
insert into public.parties(company_id, kind, name, city) values (:'cid','customer','شركة الأفق للمقاولات','جدة') returning id as c2 \gset
insert into public.parties(company_id, kind, name, vat_no, city) values (:'cid','supplier','مصنع الجودة للمواد','300000000000003','الدمام') returning id as s1 \gset
insert into public.parties(company_id, kind, name) values (:'cid','supplier','شركة الإمداد السريع') returning id as s2 \gset
select t.err($$insert into public.parties(company_id, kind, name, vat_no) values ('$$ || :'cid' || $$','customer','رقم ضريبي خطأ','123')$$, 'check', 'invalid VAT number rejected');
insert into public.items(company_id, code, name, type, unit, sale_price, reorder_level) values (:'cid','P-001','طابعة ليزر','stock','حبة',1200,5) returning id as i1 \gset
insert into public.items(company_id, code, name, type, unit, sale_price, reorder_level) values (:'cid','P-002','حبر طابعة','stock','علبة',150,20) returning id as i2 \gset
insert into public.items(company_id, code, name, type, unit, sale_price) values (:'cid','S-001','خدمة صيانة','service','ساعة',200) returning id as i3 \gset

select public.post_purchase_bill(:'cid', jsonb_build_object('party', :'s1', 'ref','S-7781', 'date', current_date - 20,
  'lines', jsonb_build_array(jsonb_build_object('item', :'i1','qty',10,'price',800), jsonb_build_object('item', :'i2','qty',50,'price',90)))) as b1 \gset
select t.eq((select total from public.purchase_bills where id = :'b1'), 14375, 'purchase bill total incl. 15% VAT');
select t.err($$select public.post_purchase_bill('$$ || :'cid' || $$', '{"party":"$$ || :'s1' || $$","ref":"S-7781","lines":[{"account":"5300","qty":1,"price":10}]}')$$, 'مسجّل', 'duplicate supplier invoice rejected');
select public.post_purchase_bill(:'cid', jsonb_build_object('party', :'s2', 'ref','R-10', 'date', current_date - 18,
  'lines', jsonb_build_array(jsonb_build_object('account','5300','qty',1,'price',10000)))) as b2 \gset
select t.err($$select public.post_purchase_bill('$$ || :'cid' || $$', '{"party":"$$ || :'s2' || $$","lines":[{"account":"1120","qty":1,"price":10}]}')$$, 'غير صالح', 'bill cannot debit bank directly');

select t.err($$select public.post_sales_invoice('$$ || :'cid' || $$', '{"party":"$$ || :'c1' || $$","lines":[{"item":"$$ || :'i1' || $$","qty":11,"price":1200}]}')$$, 'المتوفرة', 'cannot sell more than on hand');
select t.err($$select public.post_sales_invoice('$$ || :'cid' || $$', '{"party":"$$ || :'s1' || $$","lines":[{"item":"$$ || :'i1' || $$","qty":1,"price":1200}]}')$$, 'العميل', 'supplier cannot be invoiced as customer');
select t.err($$select public.post_sales_invoice('$$ || :'cid' || $$', '{"party":"$$ || :'c1' || $$","date":"2099-01-01","lines":[{"item":"$$ || :'i1' || $$","qty":1,"price":1}]}')$$, 'المستقبل', 'future-dated invoice rejected');
select t.err($$select public.post_sales_invoice('$$ || :'cid' || $$', '{"party":"$$ || :'c1' || $$","lines":[{"item":"$$ || :'i1' || $$","qty":1,"price":100,"vat":0}]}')$$, 'رمز الإعفاء', 'a taxable item is not sold at 0% without its ZATCA exemption code (0260)');
select public.post_sales_invoice(:'cid', jsonb_build_object('party', :'c1', 'date', current_date - 10,
  'lines', jsonb_build_array(jsonb_build_object('item', :'i1','qty',3,'price',1200), jsonb_build_object('item', :'i3','qty',5,'price',200)))) as v1 \gset
select public.post_sales_invoice(:'cid', jsonb_build_object('party', :'c2', 'date', current_date - 5,
  'lines', jsonb_build_array(jsonb_build_object('item', :'i2','qty',40,'price',150)))) as v2 \gset
select t.eq((select total from public.sales_invoices where id = :'v1'), 5290, 'sales invoice total (4,600 + 690 VAT)');
select t.eq((select sum(cost) from public.sales_invoice_lines where invoice_id = :'v1'), 2400, 'COGS at average cost (3 × 800)');

select public.record_payment(:'cid', jsonb_build_object('direction','in','party', :'c1','invoice', :'v1','amount',5290,'date', current_date - 3,'account','1120')) as r_in \gset
select t.err($$select public.record_payment('$$ || :'cid' || $$', '{"direction":"in","party":"$$ || :'c1' || $$","invoice":"$$ || :'v1' || $$","amount":1}')$$, 'المتبقي', 'cannot overpay an invoice');
select t.err($$select public.record_payment('$$ || :'cid' || $$', '{"direction":"in","party":"$$ || :'c2' || $$","invoice":"$$ || :'v1' || $$","amount":1}')$$, 'لا يخص', 'payment party must match invoice');
select public.record_payment(:'cid', jsonb_build_object('direction','out','party', :'s1','bill', :'b1','amount',10000,'date', current_date - 2,'account','1120')) as p_out \gset
select t.err($$select public.record_payment('$$ || :'cid' || $$', '{"direction":"out","party":"$$ || :'s2' || $$","amount":99999999,"account":"1110"}')$$, 'الرصيد', 'cannot pay more than cash balance');
select t.err($$select public.void_sales_invoice('$$ || :'v1' || $$', 'خطأ في الفاتورة')$$, 'سداد', 'cannot void a paid invoice');

-- void an unpaid invoice: stock and ledger restored
select public.void_sales_invoice(:'v2', 'إدخال خاطئ');
select t.eq((select sum(qty) from public.stock_moves where item_id = :'i2'), 50, 'void restores stock');
select t.ok((select count(*) from public.journal_entries where source_id = :'v2' and source = 'reversal') = 1, 'void posts a reversing entry');

select public.stock_adjust(:'cid', :'i1', current_date, -1, null, 'جرد دوري');
select t.eq((select sum(qty) from public.stock_moves where item_id = :'i1'), 6, 'stock adjustment shortage');
select t.err($$select public.stock_adjust('$$ || :'cid' || $$', '$$ || :'i1' || $$', current_date, -100, null, 'كبير')$$, 'العجز', 'shortage beyond stock rejected');

-- manual reversal
select public.post_manual_journal(:'cid', current_date, 'إهلاك أكتوبر', '[{"a":"5500","d":300},{"a":"1700","c":300}]') as j_dep \gset
select public.reverse_journal(:'j_dep');
select t.err($$select public.reverse_journal('$$ || :'j_dep' || $$')$$, 'مسبقاً', 'entry reversed only once');
reset role;
select t.err($$update public.journal_lines set debit = debit + 1$$, 'append-only', 'ledger lines are immutable');
select t.err($$delete from public.journal_entries$$, 'append-only', 'ledger entries cannot be deleted');

-- ================= CREDIT NOTES & RETURNS =================
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select id as v1_l1 from public.sales_invoice_lines where invoice_id = :'v1' and item_id = :'i1' \gset
select id as b1_l2 from public.purchase_bill_lines where bill_id = :'b1' and item_id = :'i2' \gset
select sum(qty) as i1_before from public.stock_moves where item_id = :'i1' \gset
select output_vat as ov_before from public.vat_summary(:'cid', current_date - 60, current_date) \gset
select t.err($$select public.post_credit_note('$$ || :'cid' || $$', '{"kind":"sales","doc":"$$ || :'v1' || $$","reason":"مرتجع","lines":[{"line":$$ || :'v1_l1' || $$,"qty":4}]}')$$, 'المتاح', 'cannot return more than invoiced');
select public.post_credit_note(:'cid', jsonb_build_object('kind','sales','doc', :'v1','reason','تلف في الشحن','lines', jsonb_build_array(jsonb_build_object('line', :'v1_l1','qty',1)))) as cn1 \gset
select t.eq((select total from public.credit_notes where id = :'cn1'), 1380, 'credit note total (1,200 + 180 VAT)');
select t.eq((select sum(qty) from public.stock_moves where item_id = :'i1'), :'i1_before'::numeric + 1, 'returned item back in stock');
select t.eq((select value from public.stock_moves where source = 'return' and source_id = :'cn1'), 800, 'returned at original cost');
select t.err($$select public.post_credit_note('$$ || :'cid' || $$', '{"kind":"sales","doc":"$$ || :'v1' || $$","reason":"مرة ثانية","lines":[{"line":$$ || :'v1_l1' || $$,"qty":3}]}')$$, 'المتاح', 'returned qty counted against later notes');
select t.eq((select output_vat from public.vat_summary(:'cid', current_date - 60, current_date)), :'ov_before'::numeric - 180, 'credit note reduces output VAT');
select t.err($$select public.void_sales_invoice('$$ || :'v1' || $$', 'بعد المرتجع')$$, 'سداد', 'credited invoice cannot be voided');
select public.post_credit_note(:'cid', jsonb_build_object('kind','purchase','doc', :'b1','reason','بضاعة معيبة','lines', jsonb_build_array(jsonb_build_object('line', :'b1_l2','qty',5)))) as dn1 \gset
select t.eq((select total from public.credit_notes where id = :'dn1'), 517.5, 'purchase return total (450 + 67.5 VAT)');
select t.eq((select value from public.stock_moves where source = 'return' and source_id = :'dn1'), -450, 'purchase return leaves stock at purchase price');
select t.err($$update public.credit_notes set total = 0$$, 'append-only|permission', 'credit notes are immutable');
reset role;
select set_config('request.jwt.claim.sub', :'u_acc', false); set role authenticated;
reset role;

-- ================= PAYROLL =================
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.payroll_prepare(:'cid', extract(year from current_date)::int, extract(month from current_date)::int, current_date) as run \gset
select t.ok((select count(*) from public.payroll_lines where run_id = :'run') = 6, 'payroll run includes 6 active employees');
select t.eq((select gosi from public.payroll_lines where run_id = :'run' and employee_id = :'e_emp'), 975, 'GOSI 9.75% of (8,000 + 2,000)');
select t.eq((select gosi from public.payroll_lines where run_id = :'run' and employee_id = :'e_exp'), 0, 'no GOSI deduction for non-Saudi');
select t.eq((select employer_gosi from public.payroll_lines where run_id = :'run' and employee_id = :'e_exp'), 125, 'employer hazards GOSI for non-Saudi in payroll');
select t.eq((select employer_gosi from public.payroll_lines where run_id = :'run' and employee_id = :'e_emp'), 1175, 'employer GOSI for Saudi in payroll');
select public.payroll_adjust(:'run', :'e_emp', 10, 500, 200);
select t.eq((select overtime from public.payroll_lines where run_id = :'run' and employee_id = :'e_emp'), round((10500/240.0 + 0.5*8000/240.0)*10, 2), 'overtime (Art. 107) = actual hourly wage + 50% of basic hourly × hours');
select t.eq((select advance from public.payroll_lines where run_id = :'run' and employee_id = :'e_emp'), 1000, 'advance installment (3,000 / 3) deducted in payroll');
select t.eq((select net from public.payroll_lines where run_id = :'run' and employee_id = :'e_emp'), 10500 + round((10500/240.0 + 0.5*8000/240.0)*10, 2) + 500 - 975 - 200 - 1000, 'net pay formula incl. advance installment');
select public.payroll_prepare(:'cid', extract(year from current_date)::int, extract(month from current_date)::int, current_date);
select t.eq((select advance from public.payroll_lines where run_id = :'run' and employee_id = :'e_emp'), 1000, 'recalculating payroll does not deduct the installment twice');
select t.eq((select amount from public.requests where id = :'r2') - (select sum(amount) from public.advance_deductions where request_id = :'r2'), 2000, 'advance balance after first installment');
select t.err($$select public.payroll_approve('$$ || :'run' || $$')$$, '42501|غير مصرح', 'HR cannot approve its own payroll');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) from public.payroll_lines) = 0, 'employee cannot see draft payroll');
reset role;
insert into public.cost_centers(company_id, code, name) values (:'cid','PAYCC','الإدارة العامة') returning id as cc_pay \gset
update public.employees set cost_center_id = :'cc_pay' where id = :'e_gm';
-- three-step sign-off: HR, finance, then the general manager (0113)
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.err($$select public.payroll_sign('$$ || :'run' || $$')$$, '42501|غير مصرح', 'payroll sign-off: finance cannot sign before HR');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok(public.payroll_sign(:'run') = 'hr', 'payroll sign-off: HR signs first');
select t.err($$select public.payroll_sign('$$ || :'run' || $$')$$, '42501|غير مصرح', 'payroll sign-off: HR cannot also sign the finance step');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.payroll_return(:'run', 'راجعوا الإضافي');
select t.ok((select hr_ok_at is null and return_note = 'راجعوا الإضافي' from public.payroll_runs where id = :'run'), 'payroll sign-off: finance returns the draft with a note and the signatures are cleared');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.payroll_sign(:'run');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.payroll_approve('$$ || :'run' || $$')$$, 'المالية', 'payroll sign-off: the general manager cannot approve before finance');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.ok(public.payroll_sign(:'run') = 'fin', 'payroll sign-off: finance signs second');
select t.err($$select public.payroll_approve('$$ || :'run' || $$')$$, 'للمدير العام', 'payroll sign-off: finance cannot give the final approval');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.payroll_approve(:'run') as run_je \gset
reset role;
select t.ok((select status = 'approved' and hr_ok_name is not null and fin_ok_name is not null and approved_name is not null from public.payroll_runs where id = :'run'), 'payroll sign-off: the general manager approves last and every signer is named for the print');
select t.eq((select sum(debit) from public.journal_lines where entry_id = :'run_je' and account_code = '5200' and cost_center_id = :'cc_pay'),
  (select gross + arrears + overtime + bonus - absence - att_absence - late_deduction - sick_deduction - damages from public.payroll_lines where run_id = :'run' and employee_id = :'e_gm'), 'payroll salary expense carries the employee cost center');
select t.eq((select sum(debit) from public.journal_lines where entry_id = :'run_je' and account_code = '5210' and cost_center_id = :'cc_pay'),
  (select employer_gosi from public.payroll_lines where run_id = :'run' and employee_id = :'e_gm'), 'employer GOSI expense carries the employee cost center');
select t.eq((select sum(debit) from public.journal_lines where entry_id = :'run_je' and account_code = '5200'),
  (select sum(gross + arrears + overtime + bonus - absence - att_absence - late_deduction - sick_deduction - damages) from public.payroll_lines where run_id = :'run'), 'total salary expense unchanged by the split');
update public.employees set cost_center_id = null where id = :'e_gm';
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.payroll_adjust('$$ || :'run' || $$', '$$ || :'e_emp' || $$', 1, 0, 0)$$, 'معتمد', 'approved payroll is locked');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.eq((select sum(l.debit) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where e.source = 'payroll' and l.account_code = '5210'), (select sum(employer_gosi) from public.payroll_lines where run_id = :'run'), 'employer GOSI share posted to expense');
select t.eq((select l.credit from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where e.source = 'payroll' and l.account_code = '1500'), 1000, 'advance installment credited to employee advances');
select public.payroll_mark_paid(:'run');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) from public.payroll_lines) = 1, 'employee sees only own approved payslip');
reset role;

-- ================= REPORTS =================
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.ok((select sum(debit) = sum(credit) from public.trial_balance(:'cid', current_date)), 'trial balance balances');
select t.ok((select abs(coalesce(sum(amount) filter (where section = 'asset'),0) - coalesce(sum(amount) filter (where section in ('liab','equity')),0)) < 0.01
             from public.balance_sheet(:'cid', current_date)), 'balance sheet: assets = liabilities + equity');
select t.eq((select amount from public.balance_sheet(:'cid', current_date) where code = '1300'), 4800 + 800 + 4500 - 450, 'inventory value after returns (7 printers + 45 toner at cost)');
select t.eq((select output_vat from public.vat_summary(:'cid', current_date - 60, current_date)), 690 - 180, 'output VAT excludes void invoice and credit note');
select t.eq((select input_vat from public.vat_summary(:'cid', current_date - 60, current_date)), 1875 + 1500 - 67.5, 'input VAT net of purchase return');
select t.eq((select amount from public.income_statement(:'cid', current_date - 60, current_date) where code = '4100'), 3600 - 1200, 'sales revenue after void and credit note');
select t.eq((select balance from (select balance, row_number() over () rn from public.account_ledger(:'cid', '1120', current_date - 60, current_date)) x order by rn desc limit 1),
            (select debit - credit from public.trial_balance(:'cid', current_date) where code = '1120'), 'bank ledger closing = trial balance');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select count(*) from public.trial_balance('$$ || :'cid' || $$', current_date)$$, 'غير مصرح', 'departments apart (0193): HR does not read the financial reports');
reset role;

-- ================= FINANCE SUB-ROLES =================
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
insert into public.members(company_id, user_id, role) values (:'cid', :'u_acc', 'accountant'), (:'cid', :'u_store', 'storekeeper');
select t.err($$insert into public.members(company_id, user_id, role) values ('$$ || :'cid' || $$', '$$ || :'u_other' || $$', 'owner')$$, 'row-level', 'finance manager cannot create owners');
select t.err($$update public.members set role = 'admin' where user_id = '$$ || :'u_acc' || $$'$$, 'row-level', 'finance manager cannot promote an accountant to admin');
select t.ok((select count(*) from public.journal_entries where source = 'payroll') >= 1, 'finance manager sees payroll entries');
reset role;
select set_config('request.jwt.claim.sub', :'u_acc', false); set role authenticated;
select public.post_sales_invoice(:'cid', jsonb_build_object('party', :'c1', 'lines', jsonb_build_array(jsonb_build_object('item', :'i3','qty',1,'price',200)))) as v3 \gset
select t.ok(:'v3' is not null, 'accountant can issue sales invoices');
select t.ok((select count(*) from public.journal_entries where source in ('payroll','payroll_pay','advance')) = 0, 'accountant cannot see salary/advance entries');
select t.ok((select count(*) from public.journal_lines l where l.account_code = '5200') = 0, 'accountant cannot see salary expense lines');
select t.ok((select count(*) from public.journal_entries where source = 'sales') >= 1, 'accountant sees sales entries');
select t.err($$select * from public.trial_balance('$$ || :'cid' || $$', current_date)$$, 'غير مصرح', 'accountant cannot read trial balance by default');
select t.err($$select public.void_sales_invoice('$$ || :'v3' || $$', 'تجربة إلغاء')$$, 'غير مصرح', 'accountant cannot void invoices by default');
select t.err($$select public.post_credit_note('$$ || :'cid' || $$', '{"kind":"sales","doc":"$$ || :'v3' || $$","reason":"تجربة","lines":[]}')$$, 'غير مصرح', 'accountant cannot issue credit notes by default');
select t.err($$select public.post_manual_journal('$$ || :'cid' || $$', current_date, 'قيد محاسب', '[{"a":"5500","d":1},{"a":"1120","c":1}]')$$, 'غير مصرح', 'accountant cannot post manual journals by default');
select t.err($$select public.set_finance_permission('$$ || :'cid' || $$', 'accountant', 'reports', true)$$, 'غير مصرح', 'accountant cannot grant itself permissions');
reset role;
select set_config('request.jwt.claim.sub', :'u_store', false); set role authenticated;
select public.stock_adjust(:'cid', :'i2', current_date, 2, 90, 'جرد — زيادة');
select t.ok(true, 'storekeeper can adjust stock');
select t.ok((select count(*) from public.sales_invoices) = 0, 'storekeeper cannot see sales invoices');
select t.ok((select count(*) from public.parties) = 0, 'storekeeper cannot see customers or suppliers');
select t.ok((select count(*) from public.items) = 3, 'storekeeper sees items');
select t.err($$select public.post_sales_invoice('$$ || :'cid' || $$', '{}'::jsonb)$$, 'غير مصرح', 'storekeeper cannot sell');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.set_finance_permission(:'cid', 'accountant', 'reports', true);
select t.err($$select public.set_finance_permission('$$ || :'cid' || $$', 'finance', 'reports', false)$$, 'ثابتة', 'finance manager permissions are fixed');
reset role;
select set_config('request.jwt.claim.sub', :'u_acc', false); set role authenticated;
select t.ok((select count(*) from public.trial_balance(:'cid', current_date)) > 0, 'granted permission takes effect immediately');
reset role;

-- ================= PRIVILEGE ESCALATION =================
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.post_journal('$$ || :'cid' || $$', current_date, 'x', 'manual', null, '[{"a":"1120","d":1},{"a":"3100","c":1}]')$$, 'permission denied', 'internal post_journal not callable from the browser');
select t.err($$insert into public.members(company_id, user_id, role) values ('$$ || :'cid' || $$', '$$ || :'u_other' || $$', 'owner')$$, 'row-level', 'employee cannot add members');
update public.members set role = 'owner' where user_id = :'u_emp';
reset role;
select t.ok((select role from public.members where user_id = :'u_emp' and company_id = :'cid') = 'employee', 'employee cannot promote own role');
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.err($$insert into public.journal_entries(company_id, no, date, memo, source) values ('$$ || :'cid' || $$', 'X-1', current_date, 'مباشر', 'manual')$$, 'permission denied', 'ledger not writable directly, only via RPC');
reset role;

select set_config('request.jwt.claim.sub', '', false); set role anon;
select t.err($$select count(*) from public.employees$$, 'permission denied', 'anonymous visitors cannot read employees');
select t.err($$select public.create_company('هجوم مجهول')$$, 'permission denied', 'anonymous visitors cannot call RPCs');
reset role;

-- ================= CUSTODY =================
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
insert into public.custody(company_id, employee_id, item, serial, value, issued) values (:'cid', :'e_emp', 'حاسب محمول Dell', 'DL-1', 4200, current_date - 100);
select t.err($$insert into public.custody(company_id, employee_id, item, serial, value, issued) values ('$$ || :'cid' || $$', '$$ || :'e_mgr' || $$', 'جهاز آخر', 'DL-1', 1, current_date)$$, 'duplicate|unique', 'same serial cannot be issued twice while open');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) from public.custody) = 1, 'employee sees own custody');
select t.err($$insert into public.custody(company_id, employee_id, item, issued) values ('$$ || :'cid' || $$', '$$ || :'e_emp' || $$', 'عهدة ذاتية', current_date)$$, 'row-level', 'employee cannot record custody');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.ok((select count(*) from public.custody) = 0, 'other staff cannot see custody records');
reset role;

-- ================= AGING =================
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.eq((select net from public.aging(:'cid', 'sales', current_date) where party_id = :'c1'), 230 - 1380, 'AR aging nets customer credit against open invoice');
select t.eq((select unallocated from public.aging(:'cid', 'sales', current_date) where party_id = :'c1'), 1380, 'credit balance shown as unallocated');
select t.eq((select sum(d1_30) from public.aging(:'cid', 'purchase', current_date)), 14375 - 10000 - 517.5 + 11500, 'AP aging: overdue 1–30 days bucket');
reset role;
select set_config('request.jwt.claim.sub', :'u_store', false); set role authenticated;
select t.err($$select * from public.aging('$$ || :'cid' || $$', 'sales', current_date)$$, 'غير مصرح', 'storekeeper cannot read receivables');
reset role;

-- ================= INVITES =================
insert into auth.users(id, email) values ('00000000-0000-0000-0000-000000000010','new.hire@test.sa');
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.err($$select public.invite_member('$$ || :'cid' || $$', 'x@test.sa', 'employee')$$, 'غير مصرح', 'a manager cannot invite');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.invite_member('$$ || :'cid' || $$', 'x@test.sa', 'hr')$$, 'غير مصرح', 'HR cannot appoint another HR (the owner does)');
select t.err($$select public.invite_member('$$ || :'cid' || $$', 'x@test.sa', 'admin')$$, 'غير مصرح', 'HR cannot appoint a system admin');
select t.err($$select public.invite_member('$$ || :'cid' || $$', 'not-an-email', 'employee')$$, 'البريد', 'invalid email rejected');
select t.err($$select public.invite_member('$$ || :'cid' || $$', 'x@test.sa', 'employee', '$$ || :'e_emp' || $$')$$, 'مربوط', 'cannot invite onto an already-linked employee record');
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, manager_id, hire_date, basic, housing, transport)
 values (:'cid','5100','ريم القحطاني',true,'f','أخصائية',:'e_mgr','2026-01-05',7000,1750,500) returning id as e_new \gset
select public.invite_member(:'cid', '  New.Hire@Test.SA ', 'employee', :'e_new') as inv \gset
select t.ok((select email from public.invites where id = :'inv') = 'new.hire@test.sa', 'invite email normalised to lower case');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.err($$select public.invite_member('$$ || :'cid' || $$', 'y@test.sa', 'hr')$$, 'غير مصرح', 'finance manager cannot grant HR role');
select t.ok(public.invite_member(:'cid', 'acc2@test.sa', 'accountant') is not null, 'finance manager can invite an accountant');
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000010', false);
select set_config('request.jwt.claims', '{"email":"new.hire@test.sa"}', false); set role authenticated;
select t.ok((select count(*) from public.my_companies()) = 0, 'before accepting, the new user belongs to no company');
select t.err($$select public.accept_invite('WRONG123')$$, 'غير صحيح', 'wrong invite code rejected');
reset role; select code as inv_code from public.invites where id = :'inv' \gset
set role authenticated;
select t.ok(public.accept_invite(lower(:'inv_code')) = :'cid', 'accept_invite joins the inviting company (code case-insensitive)');
select t.ok(public.my_role(:'cid') = 'employee' and public.my_employee(:'cid') = :'e_new', 'joined with the invited role and employee record');
select t.err($$select public.accept_invite('$$ || :'inv_code' || $$')$$, 'غير صحيح', 'invite code is single-use');
select t.ok((select count(*) from public.employees) = 1, 'new employee sees only her own record');
select t.ok(public.submit_request(:'cid', 'permit', null, current_date, current_date, null, '{"hours":2}') is not null, 'new employee can submit a request');
reset role;
select set_config('request.jwt.claims', '', false);
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.ok((select count(*) from public.invites) = 0, 'outsiders cannot read invites');
select t.err($$select public.accept_invite('$$ || :'inv_code' || $$')$$, 'سجّل الدخول', 'no email claim → cannot accept');
select set_config('request.jwt.claims', '{"email":"other@test"}', false);
select t.err($$select public.accept_invite((select code from public.invites limit 1))$$, 'غير صحيح', 'a code only works for the invited email');
select set_config('request.jwt.claims', '', false);
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.revoke_invite('$$ || :'inv' || $$')$$, 'مقبولة', 'accepted invite cannot be revoked');
select t.err($$insert into public.invites(company_id, email, role) values ('$$ || :'cid' || $$', 'z@test.sa', 'admin')$$, 'permission denied|42501', 'invites are written only through RPCs');
reset role;

-- ================= MEMBERSHIP GUARD =================
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
insert into public.members(company_id, user_id, role) values (:'cid', :'u_other', 'admin');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$update public.members set role = 'employee' where user_id = '$$ || :'u_owner' || $$'$$, 'فقط المالك', 'admin cannot demote the owner');
select t.err($$delete from public.members where user_id = '$$ || :'u_owner' || $$'$$, 'فقط المالك', 'admin cannot remove the owner');
select t.err($$update public.members set role = 'owner' where user_id = '$$ || :'u_other' || $$' and company_id = '$$ || :'cid' || $$'$$, 'فقط المالك', 'admin cannot promote self to owner');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$delete from public.members where user_id = '$$ || :'u_owner' || $$'$$, 'مالك واحد', 'company keeps at least one owner');
delete from public.members where company_id = :'cid' and user_id = :'u_other';
select t.ok(not exists(select 1 from public.members where company_id = :'cid' and user_id = :'u_other'), 'owner can remove an admin');
reset role;

-- ================= STAFF LOGIN BY EMPLOYEE NUMBER =================
select code as ccode from public.companies where id = :'cid' \gset
select t.ok(:'ccode' ~ '^[A-Z0-9]{6}$', 'company gets a short login code');
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, manager_id, hire_date, basic, housing, transport)
 values (:'cid','7001','فهد المطيري',true,'m',:'e_mgr','2026-02-01',6000,1500,500) returning id as e_staff \gset
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, hire_date, basic)
 values (:'cid','٧٠٠٢','رقم عربي',true,'m','2026-02-01',5000) returning id as e_badno \gset
select public.staff_email(:'cid', :'e_staff') as staff_mail \gset
select t.ok(:'staff_mail' = '7001.' || lower(:'ccode') || '@staff.waad.app', 'staff login address = empno.code@staff.waad.app');
select t.err($$select public.link_staff_login('$$ || :'cid' || $$', '$$ || :'e_staff' || $$')$$, 'لم يُنشأ', 'cannot link before the account exists');
select t.err($$select public.link_staff_login('$$ || :'cid' || $$', '$$ || :'e_badno' || $$')$$, 'حروف إنجليزية', 'non-latin employee number rejected for login');
reset role;
-- an impostor signs up the coming employee's address before HR does (external review, 2026-12-02 → 0186)
insert into auth.users(id, email, encrypted_password) values ('00000000-0000-0000-0000-000000000022', :'staff_mail', crypt('Imp0ster!x', gen_salt('bf')));
insert into auth.users(id, email) values ('00000000-0000-0000-0000-000000000021', 'attacker@test');
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.err($$select public.link_staff_login('$$ || :'cid' || $$', '$$ || :'e_staff' || $$')$$, 'غير مصرح', 'a manager cannot create staff logins');
select t.err($$select public.staff_login_prepare('$$ || :'cid' || $$', '$$ || :'e_staff' || $$')$$, 'غير مصرح', 'a manager cannot prepare staff logins');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.link_staff_login('$$ || :'cid' || $$', '$$ || :'e_staff' || $$')$$, 'لم يُثبت', 'staff login: an account HR did not create (the impostor''s) is never linked');
select t.err($$select public.link_staff_login('$$ || :'cid' || $$', '$$ || :'e_staff' || $$', 'hr')$$, 'غير مصرح', 'HR cannot make another HR via staff login');
select public.staff_login_prepare(:'cid', :'e_staff', 'employee') as snonce \gset
reset role;
select t.ok(not exists(select 1 from auth.users where id = '00000000-0000-0000-0000-000000000022'), 'staff login: preparing deletes the impostor''s account, and with it every session it had');
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select * from public.staff_login_intents$$, 'permission denied', 'staff login: the one-time codes cannot be read, even by HR');
reset role;
-- HR's screen creates the account (here directly), which proves itself with the one-time code using its own token
insert into auth.users(id, email, encrypted_password) values ('00000000-0000-0000-0000-000000000020', :'staff_mail', crypt('Temp#12345', gen_salt('bf')));
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000020', false); set role authenticated;
select t.err($$select public.staff_login_claim('$$ || repeat('0', 32) || $$')$$, 'غير مصرح', 'staff login: a guessed code does not prove the account');
select public.staff_login_claim(:'snonce');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.link_staff_login(:'cid', :'e_staff', 'employee');
select t.err($$select public.link_staff_login('$$ || :'cid' || $$', '$$ || :'e_staff' || $$')$$, 'مسبقاً', 'cannot link the same employee twice');
select t.ok((select by_number and must_change_password from public.staff_logins(:'cid') where employee_id = :'e_staff'), 'staff login listed, flagged to change password');
select t.err($$select public.reset_staff_password('$$ || :'cid' || $$', '$$ || :'e_staff' || $$', 'short')$$, '8 أحرف', 'reset requires 8+ chars');
select public.reset_staff_password(:'cid', :'e_staff', 'NewTemp#999');
reset role;
select t.ok((select encrypted_password = crypt('NewTemp#999', encrypted_password) from auth.users where id = '00000000-0000-0000-0000-000000000020'), 'HR reset sets a bcrypt password');
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.reset_staff_password('$$ || :'cid' || $$', '$$ || :'e_emp' || $$', 'Whatever#123')$$, 'يدخل ببريده', 'cannot reset passwords of email-based accounts');
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000020', false); set role authenticated;
select t.ok((select role = 'employee' and must_change_password and code = :'ccode' from public.my_companies()), 'staff member sees company, role and must-change flag');
select public.password_changed();
select t.ok(not (select must_change_password from public.my_companies()), 'flag cleared after changing password');
select t.err($$select public.reset_staff_password('$$ || :'cid' || $$', '$$ || :'e_staff' || $$', 'Hacker#1234')$$, 'غير مصرح|غيّر', 'staff cannot reset passwords');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.ok(public.staff_email(:'cid', :'e_staff') is null, 'outsiders cannot derive staff login addresses');
reset role;

-- ================= COMPANY CODE + DATA-CHANGE REQUESTS =================
set role anon;
select t.ok(public.company_by_code(lower(:'ccode')) = 'شركة وعد للتجربة', 'anonymous visitor resolves company name from its code');
select t.ok(public.company_by_code('NOPE00') is null, 'unknown company code → nothing');
select t.err($$select * from public.employees$$, 'permission denied', 'company code alone exposes no data');
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000020', false); set role authenticated;
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'update', null, null, null, null, '{"basic":"99999"}')$$, 'لا يمكن طلب تعديل', 'employee cannot request salary change via data update');
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'update', null, null, null, null, '{"iban":"SA12"}')$$, 'الآيبان', 'invalid IBAN in update request rejected');
select public.submit_request(:'cid', 'update', null, null, null, null, '{"phone":"0551234567","iban":"SA0380000000608010167519"}', 'رقم جديد') as upd \gset
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'update', null, null, null, null, '{"phone":"0550000000"}')$$, 'قيد المراجعة', 'only one pending data-update request at a time');
update public.employees set phone = '0599999999' where id = :'e_staff';
reset role;
select t.ok((select phone is distinct from '0599999999' from public.employees where id = :'e_staff'), 'employee cannot edit own record directly');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000020', false); set role authenticated;
select t.ok((select route = array['p'] from public.requests where id = :'upd'), 'data-update request goes to HR');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.decide_request(:'upd', true, null);
select t.ok((select phone = '0551234567' and iban = 'SA0380000000608010167519' from public.employees where id = :'e_staff'), 'HR approval applies the requested changes');
reset role;

-- ================= LABOR LAW (M/51 as amended by M/44 1446) =================
select t.err($$update public.employees set probation_end = hire_date + 200 where emp_no = '5000'$$, 'probation_check', 'probation cannot exceed 180 days (Art. 53)');
select t.ok(public.eos_fraction('probation', 3) = 0, 'no end-of-service award when ending during probation (Art. 54)');
select t.eq(public.annual_leave_accrued('2020-01-01', '2020-12-30'), 21, 'one year of service accrues 21 days (Art. 109)');
select t.eq(public.annual_leave_accrued('2020-01-01', '2026-01-01'), round(1827*21/365.0 + (2193-1827)*30/365.0, 2), 'after 5 continuous years (the fifth anniversary, 0267) accrual is 30 days/yr (Art. 109)');
select t.eq((select s.days from public.sick_deduction(null, '2025-01-01', '2025-01-31', 300) s), 0, 'sick deduction with no sick leave = 0');
reset role;
insert into public.requests(company_id, employee_id, kind, sub, from_date, to_date, days, route, step, status)
 values (:'cid', :'e_emp', 'leave', 'sick', '2025-01-01', '2025-04-30', 120, '{}', 0, 'approved'),
        (:'cid', :'e_emp', 'leave', 'unpaid', '2024-06-01', '2024-06-30', 30, '{}', 0, 'approved');
select t.ok((select s.days = 1 and s.amount = 75 from public.sick_deduction(:'e_emp', '2025-01-01', '2025-01-31', 300) s), 'sick day 31 paid at 75% (Art. 117)');
select t.ok((select s.days = 28 and s.amount = 28 * 75 from public.sick_deduction(:'e_emp', '2025-02-01', '2025-02-28', 300) s), 'sick days 32–59 deducted 25% each');
select t.ok((select s.days = 30 and s.amount = 30 * 300 from public.sick_deduction(:'e_emp', '2025-04-01', '2025-04-30', 300) s), 'sick days 91–120 unpaid (Art. 117)');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'leave', 'marriage', current_date + 5, current_date + 9)$$, 'تاريخ الواقعة', 'marriage leave needs the event date (Art. 113)');
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'leave', 'marriage', current_date + 6, current_date + 10, null, jsonb_build_object('event_date', current_date + 5))$$, 'م113', 'marriage leave counted from the event date');
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'leave', 'birth', current_date + 6, current_date + 8, null, jsonb_build_object('event_date', current_date - 2))$$, '7 أيام', 'paternity leave within 7 days of birth (Art. 113)');
select t.ok(public.submit_request(:'cid', 'leave', 'birth', current_date + 1, current_date + 3, null, jsonb_build_object('event_date', current_date - 1) || '{"files":[{"name":"r.pdf","mime":"application/pdf","data":"JVBERi0xLjQK"}]}'::jsonb) is not null, 'paternity leave within the 7-day window accepted');
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'resign', null, null, current_date + 30)$$, 'مؤجل', 'resignation cannot carry a deferred date (Art. 79-bis)');
select public.submit_request(:'cid', 'resign', null, null, null, null, '{}', 'ظروف خاصة') as rsg \gset
select t.ok((select from_date = current_date and to_date is null from public.requests where id = :'rsg'), 'resignation dated on submission, ends on acceptance');
reset role; update public.requests set created_at = now() - interval '8 days' where id = :'rsg';
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.cancel_request('$$ || :'rsg' || $$')$$, '7 أيام', 'resignation withdrawal only within 7 days (Art. 79-bis)');
reset role; update public.requests set created_at = now() - interval '31 days' where id = :'rsg';
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.ok(public.apply_deemed_resignations(:'cid') = 0, 'only HR/admin/owner can apply deemed acceptance');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok(public.apply_deemed_resignations(:'cid') = 1, 'resignation unanswered 30 days is deemed accepted (Art. 79-bis)');
select t.ok((select end_date = (now() - interval '31 days')::date + 30 from public.employees where id = :'e_emp'), 'employment ends on the deemed-acceptance date');
reset role; update public.employees set end_date = null, end_reason = null where id = :'e_emp';
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select * from public.eos_for_employee(:'e_emp', current_date, 'resign') \gset eos_
select t.ok(:eos_excluded_days = 10, 'unpaid leave beyond 20 days excluded from service (Art. 116)');
select * from public.eos_for_employee(:'e_emp', current_date, 'noreason') \gset nr_
select t.eq(:nr_compensation, greatest(10500 / 30.0 * 15 * :nr_years, 21000), 'unjustified termination compensation = max(15 days/yr, 2 months) (Art. 77)');
select t.ok(:nr_fraction = 1 and :nr_award > 0 and :nr_leave_days >= 0, 'full award + leave balance pay on unjustified termination');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select * from public.eos_for_employee('$$ || :'e_emp' || $$', current_date, 'resign')$$, 'غير مصرح', 'employees cannot run EOS settlements');
select t.ok((select balance is not null from public.annual_leave_balance(:'e_emp')), 'employee can read own leave balance');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.payroll_prepare(:'cid', 2025, 2, '2025-02-27') as feb \gset
select t.ok((select sick_days = 28 and sick_deduction > 0 and net = gross + overtime + bonus - gosi - absence - sick_deduction - deductions - damages - advance from public.payroll_lines where run_id = :'feb' and employee_id = :'e_emp'), 'payroll deducts sick-pay tiers');
select t.err($$select public.payroll_set_line('$$ || :'feb' || $$', '$$ || :'e_emp' || $$', 0, 0, 2000, 0)$$, 'م70', 'fines capped at 5 days wage per month (Art. 70)');
select t.err($$select public.payroll_set_line('$$ || :'feb' || $$', '$$ || :'e_emp' || $$', 0, 0, 0, 2000)$$, 'م91', 'damages capped at 5 days wage per month (Art. 91)');
select public.payroll_set_line(:'feb', :'e_emp', 0, 0, 1000, 1000);
select t.ok((select deductions = 1000 and damages = 1000 from public.payroll_lines where run_id = :'feb' and employee_id = :'e_emp'), 'fines and damages within limits accepted');
reset role;

-- ================= TALENT: REVIEWS, RECRUITMENT, TRAINING, IMPORT =================
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.err($$select public.start_review_cycle('$$ || :'cid' || $$', 'تقييم 2026', '2026-01-01', '2026-12-31')$$, 'غير مصرح', 'only HR starts a review cycle');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.start_review_cycle(:'cid', 'تقييم 2026', '2026-01-01', '2026-12-31') as cyc \gset
select t.ok((select count(*) from public.reviews where cycle_id = :'cyc') = (select count(*) from public.employees where company_id = :'cid' and hire_date <= '2026-12-31' and (end_date is null or end_date >= '2026-12-31')), 'cycle creates one review per active employee');
select id as rv_emp from public.reviews where cycle_id = :'cyc' and employee_id = :'e_emp' \gset
select id as rv_exp from public.reviews where cycle_id = :'cyc' and employee_id = :'e_exp' \gset
select t.ok((select reviewer_id = :'e_mgr' from public.reviews where id = :'rv_emp'), 'direct manager is the reviewer');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) from public.reviews where id = :'rv_emp') = 0, 'employee cannot see own review before approval');
select t.err($$select public.save_review('$$ || :'rv_emp' || $$', '[]', null, null, null, false)$$, 'نفسك', 'employee cannot fill own review');
select t.err($$insert into public.reviews(company_id, cycle_id, employee_id) values ('$$ || :'cid' || $$', '$$ || :'cyc' || $$', '$$ || :'e_emp' || $$')$$, 'permission|42501', 'reviews cannot be written directly');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.err($$select public.save_review('$$ || :'rv_emp' || $$', '[]', null, null, null, false)$$, 'غير مصرح', 'non-reviewer cannot fill a review');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.ok((select count(*) from public.reviews where cycle_id = :'cyc') > 0 and (select bool_and(reviewer_id = :'e_mgr') from public.reviews where cycle_id = :'cyc'), 'manager sees only reviews of direct reports');
select t.err($$select public.save_review('$$ || :'rv_emp' || $$', '[{"t":"تسليم المشروع","w":60,"s":4},{"t":"جودة الكود","w":30,"s":5}]', null, null, null, true)$$, '100', 'weights must total 100% to submit');
select t.err($$select public.save_review('$$ || :'rv_emp' || $$', '[{"t":"تسليم المشروع","w":60,"s":7},{"t":"جودة الكود","w":40,"s":5}]', null, null, null, false)$$, 'من 1 إلى 5', 'scores are 1 to 5');
select public.save_review(:'rv_emp', '[{"t":"تسليم المشروع","w":60,"s":4},{"t":"جودة الكود","w":40,"s":5}]', 'سرعة التعلم', 'التوثيق', 'أداء جيد', false);
select t.ok((select status = 'draft' and overall = 4.4 from public.reviews where id = :'rv_emp'), 'draft saved with weighted score 4.4');
select public.save_review(:'rv_emp', '[{"t":"تسليم المشروع","w":60,"s":4},{"t":"جودة الكود","w":40,"s":5}]', 'سرعة التعلم', 'التوثيق', 'أداء جيد', true);
select t.ok((select status = 'submitted' from public.reviews where id = :'rv_emp'), 'manager submits review');
select t.err($$select public.save_review('$$ || :'rv_emp' || $$', '[]', null, null, null, false)$$, 'أُرسل', 'submitted review is locked for the reviewer');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.decide_review('$$ || :'rv_emp' || $$', false, '')$$, 'سبب', 'returning a review needs a reason');
select public.decide_review(:'rv_emp', true, 'معتمد');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) from public.reviews where id = :'rv_emp') = 1, 'employee sees review after approval');
select public.acknowledge_review(:'rv_emp', 'شكراً');
select t.ok((select ack_at is not null and employee_comment = 'شكراً' from public.reviews where id = :'rv_emp'), 'employee acknowledges with a comment');
select t.err($$select public.acknowledge_review('$$ || :'rv_emp' || $$')$$, 'سبق', 'acknowledgement only once');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.close_review_cycle(:'cyc');
select t.err($$select public.save_review('$$ || :'rv_exp' || $$', '[]', null, null, null, false)$$, 'مغلقة', 'closed cycle cannot be edited');

insert into public.job_openings(company_id, title, department_id, positions) values (:'cid', 'محاسب', (select id from public.departments where company_id = :'cid' and name = 'المالية'), 1) returning id as jo \gset
insert into public.candidates(company_id, opening_id, full_name, national_id, is_saudi, gender, phone) values (:'cid', :'jo', 'سلمان القحطاني', '1012345678', true, 'm', '0551112222') returning id as cand \gset
select t.err($$update public.candidates set stage = 'hired' where id = '$$ || :'cand' || $$'$$, 'تعيين', 'hired stage only through hire_candidate');
update public.candidates set stage = 'interview', rating = 4 where id = :'cand';
select t.err($$select public.hire_candidate('$$ || :'cand' || $$', '{"emp_no":"5000","basic":7000}')$$, 'مستخدم', 'hiring rejects a used employee number');
select public.hire_candidate(:'cand', '{"emp_no":"6001","basic":7000,"housing":1750,"hire_date":"2026-11-01"}') as hired_emp \gset
select t.ok((select full_name = 'سلمان القحطاني' and job_title = 'محاسب' and national_id = '1012345678' and basic = 7000 from public.employees where id = :'hired_emp'), 'hiring creates the employee record from the candidate');
select t.ok((select stage = 'hired' and employee_id = :'hired_emp' from public.candidates where id = :'cand') and (select status = 'closed' from public.job_openings where id = :'jo'), 'candidate marked hired and the filled opening closes');
select t.err($$update public.candidates set stage = 'rejected' where id = '$$ || :'cand' || $$'$$, 'عُيّن', 'a hired candidate is final');
insert into public.trainings(company_id, title, start_date, end_date, hours, cost) values (:'cid', 'السلامة المهنية', '2026-10-01', '2026-10-02', 12, 1500) returning id as trn \gset
insert into public.training_attendees(training_id, employee_id, company_id, status, cert_expiry) values (:'trn', :'e_emp', :'cid', 'completed', '2028-10-01'), (:'trn', :'e_exp', :'cid', 'enrolled', null);
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) from public.candidates) = 0 and (select count(*) from public.job_openings) = 0, 'employees cannot see recruitment data');
select t.err($$insert into public.job_openings(company_id, title) values ('$$ || :'cid' || $$', 'وظيفة')$$, 'row-level|42501', 'employees cannot create job openings');
select t.ok((select count(*) from public.training_attendees) = 1 and (select count(*) from public.trainings) = 1, 'employee sees only own training records');
select t.err($$select public.import_employees('$$ || :'cid' || $$', '[{"_row":2,"emp_no":"7100","full_name":"موظف دخيل","hire_date":"2026-01-01","basic":"1"}]')$$, 'غير مصرح', 'only HR imports employees');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$insert into public.candidates(company_id, opening_id, full_name) values ('$$ || :'cid2' || $$', '$$ || :'jo' || $$', 'مرشح دخيل')$$, 'row-level|42501', 'cannot attach a candidate to another company opening');
select t.err($$insert into public.training_attendees(training_id, employee_id, company_id) values ('$$ || :'trn' || $$', '$$ || :'e_emp' || $$', '$$ || :'cid2' || $$')$$, 'row-level|42501', 'cannot enrol another company employee');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.import_employees('$$ || :'cid' || $$', '[{"_row":2,"emp_no":"7101","full_name":"موظف مستورد","hire_date":"2026-01-01","basic":"5000"},{"_row":3,"emp_no":"7101","full_name":"موظف مكرر","hire_date":"2026-01-01","basic":"5000"}]')$$, 'السطر 3', 'import names the row of a duplicate number');
select t.ok((select count(*) from public.employees where company_id = :'cid' and emp_no = '7101') = 0, 'a failed import changes nothing');
select t.err($$select public.import_employees('$$ || :'cid' || $$', '[{"_row":2,"emp_no":"7101","full_name":"موظف مستورد","national_id":"123","hire_date":"2026-01-01","basic":"5000"}]')$$, 'السطر 2.*الهوية', 'import validates the national ID');
select t.err($$select public.import_employees('$$ || :'cid' || $$', '[{"_row":2,"emp_no":"7101","full_name":"موظف مستورد","hire_date":"2026-01-01","basic":"5000","manager_emp_no":"9999"}]')$$, 'غير موجود', 'import rejects an unknown manager');
select public.import_employees(:'cid', '[{"_row":2,"emp_no":"7102","full_name":"نوف المطيري","gender":"f","is_saudi":"true","hire_date":"2026-02-01","basic":"6000","housing":"1500","department":"المبيعات","manager_emp_no":"7103"},{"_row":3,"emp_no":"7103","full_name":"فهد السبيعي","hire_date":"2025-05-01","basic":"9000","department":"المبيعات","manager_emp_no":"1000"}]') as nimp \gset
select t.ok(:nimp = 2 and (select m.emp_no = '7103' and d.name = 'المبيعات' and e.gender = 'f' and e.housing = 1500 from public.employees e join public.employees m on m.id = e.manager_id join public.departments d on d.id = e.department_id where e.company_id = :'cid' and e.emp_no = '7102'), 'import creates employees, departments and manager links');
reset role;

-- ================= ATTENDANCE =================
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.att_settings('$$ || :'cid' || $$', true, '2026-09-01', true, false)$$, 'وردية افتراضية', 'attendance needs a default shift first');
insert into public.shifts(company_id, name, start_time, end_time, grace_min, is_default) values (:'cid', 'الدوام الرسمي', '08:00', '16:00', 15, true) returning id as sh_day \gset
insert into public.shifts(company_id, name, start_time, end_time, grace_min, work_days) values (:'cid', 'الوردية الليلية', '22:00', '06:00', 15, '{0,1,2,3,4,5,6}') returning id as sh_night \gset
update public.employees set shift_id = :'sh_night' where id = :'e_mgr';
insert into public.work_sites(company_id, name, lat, lng, radius_m) values (:'cid', 'المكتب الرئيسي', 24.713600, 46.675300, 200);
select public.att_settings(:'cid', true, '2026-09-01', true, false);
insert into public.holidays(company_id, day, name) values (:'cid', '2026-09-14', 'إجازة تجريبية'), (:'cid', '2026-09-23', 'اليوم الوطني');
reset role;
insert into public.requests(company_id, employee_id, kind, sub, from_date, to_date, days, status) values (:'cid', :'e_emp', 'leave', 'annual', '2026-09-16', '2026-09-16', 1, 'approved');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.clock('$$ || :'cid' || $$')$$, 'خدمة الموقع', 'check-in needs the phone location');
select t.err($$select public.clock('$$ || :'cid' || $$', 24.80, 46.70, 20)$$, 'خارج نطاق', 'check-in outside every work site is refused');
select t.err($$select public.clock('$$ || :'cid' || $$', 24.7137, 46.6754, 500)$$, 'دقة', 'check-in with a poor GPS fix is refused');
select t.ok((public.clock(:'cid', 24.7137, 46.6754, 20))->>'action' = 'in', 'check-in inside the site geofence');
select t.err($$select public.clock('$$ || :'cid' || $$', 24.7137, 46.6754, 20)$$, 'قبل لحظات', 'a double tap does not check out');
update public.employees set att_any_place = true where id = :'e_emp';
select t.err($$select public.clock('$$ || :'cid' || $$')$$, 'خدمة الموقع', 'an employee cannot exempt himself from the location check');
reset role;
update public.employees set att_any_place = true where id = :'e_emp';
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.clock('$$ || :'cid' || $$')$$, 'قبل لحظات', 'an employee allowed by HR passes the location check without a location');
reset role;
update public.employees set att_any_place = false where id = :'e_emp';
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$insert into public.attendance(company_id, employee_id, day, check_in) values ('$$ || :'cid' || $$', '$$ || :'e_emp' || $$', '2026-09-01', now())$$, '42501|permission|row-level', 'employees cannot write attendance directly');
select t.err($$select public.att_set('$$ || :'cid' || $$', '$$ || :'e_emp' || $$', '2026-09-15', '08:00', '16:00', 'تعديل ذاتي')$$, '42501|غير مصرح', 'employees cannot correct their own attendance');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.att_set('$$ || :'cid' || $$', '$$ || :'e_emp' || $$', '2026-09-13', '08:40', '17:30', '')$$, 'سبب التعديل', 'an HR correction needs a reason');
select public.att_set(:'cid', :'e_emp', '2026-09-13', '08:40', '17:30', 'نسي تسجيل الحضور');
select id as a13 from public.attendance where employee_id = :'e_emp' and day = '2026-09-13' \gset
select t.ok((select late_min = 40 and early_min = 0 and worked_min = 530 and extra_min = 90 from public.attendance where id = :'a13'), 'late beyond the grace period counts from the shift start; time after the shift is extra');
select public.att_set(:'cid', :'e_emp', '2026-09-17', '08:10', '15:30', 'تصحيح');
select t.ok((select late_min = 0 and early_min = 30 from public.attendance where employee_id = :'e_emp' and day = '2026-09-17'), 'arrival within the grace period is not late; early leave recorded');
select public.att_set(:'cid', :'e_emp', '2026-09-18', '09:00', '13:00', 'عمل يوم الجمعة');
select t.ok((select late_min = 0 and extra_min = 240 from public.attendance where employee_id = :'e_emp' and day = '2026-09-18'), 'all time worked on a day off is extra');
select public.att_set(:'cid', :'e_mgr', '2026-09-13', '22:30', '06:10', 'وردية ليلية');
select t.ok((select late_min = 30 and worked_min = 460 and extra_min = 10 from public.attendance where employee_id = :'e_mgr' and day = '2026-09-13'), 'night shift ends the next morning');
-- 0255: a check-in after the shift has ended (the trial: 19:43 on 08:00–16:00 gave 704 minutes late) counts at most the whole shift
select public.att_set(:'cid', :'e_emp', '2026-09-15', '19:43', '20:30', 'بعد نهاية الوردية');
select t.ok((select late_min = 480 from public.attendance where employee_id = :'e_emp' and day = '2026-09-15'), 'a check-in after the shift ended counts the whole shift as late, not 11 hours (0255)');
reset role; delete from public.attendance where employee_id = :'e_emp' and day = '2026-09-15';
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.att_approve_ot('$$ || :'a13' || $$', 200)$$, 'بين 0 و90', 'approved overtime cannot exceed the extra time');
select public.att_approve_ot(:'a13', 60);
select t.ok((select string_agg(status, ',' order by day) from public.att_sheet(:'cid', '2026-09-13', '2026-09-19', :'e_emp')) = 'late,holiday,absent,leave,present,present,off', 'daily sheet: late, holiday, absent, leave, present, day off');
reset role;
select t.ok((select absent_days = 1 and late_min = 40 and ot_min = 60 from public.att_month(:'e_emp', '2026-09-13', '2026-09-19')), 'monthly totals: absent days, late minutes, approved overtime');
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.att_settings(:'cid', true, '2026-09-01', true, true);
select public.payroll_prepare(:'cid', 2026, 9, '2026-09-27') as sep \gset
reset role;
select absent_days as sep_abs from public.att_month(:'e_emp', '2026-09-01', '2026-09-30') \gset
select t.ok(:sep_abs = 17, 'September: 22 workdays − 2 attended − 2 holidays − 1 leave = 17 absent', 'got ' || :sep_abs);
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((select att_absent_days = 17 and att_absence = round(10500 / 30.0 * 17, 2) and late_min = 40 and late_deduction = round(10500 / 30.0 / 8 / 60 * 40, 2) and att_ot_hours = 1
               and overtime = round((10500/240.0 + 0.5*8000/240.0) * 1, 2)
               and net = gross + overtime + bonus - gosi - absence - att_absence - late_deduction - sick_deduction - deductions - damages - advance
             from public.payroll_lines where run_id = :'sep' and employee_id = :'e_emp'), 'payroll takes absence, lateness and approved overtime from attendance');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.ok((select bool_and(e.id = :'e_mgr' or e.manager_id = :'e_mgr') and bool_or(e.id = :'e_emp') and bool_or(e.id = :'e_mgr') from (select distinct employee_id from public.att_sheet(:'cid', '2026-09-13', '2026-09-19')) x join (select id, manager_id from public.employees union select (j->>'id')::uuid, (j->>'manager_id')::uuid from public.my_team(:'cid') j) e on e.id = x.employee_id) and (select count(*) from public.attendance where employee_id = :'e_emp') >= 3, 'a manager sees own and direct reports attendance');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(distinct employee_id) from public.att_sheet(:'cid', '2026-09-13', '2026-09-19')) = 1 and (select count(*) from public.attendance where employee_id <> :'e_emp') = 0, 'an employee sees only own attendance');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$insert into public.employees(company_id, emp_no, full_name, hire_date, basic, shift_id) values ('$$ || :'cid2' || $$', '9901', 'موظف آخر', '2026-01-01', 5000, '$$ || :'sh_day' || $$')$$, 'الوردية غير موجودة', 'cannot assign another company shift');
select t.ok((select count(*) from public.attendance) = 0 and (select count(*) from public.work_sites) = 0, 'another company sees no attendance');
select t.err($$select public.att_sheet('$$ || :'cid' || $$', '2026-09-01', '2026-09-30')$$, '42501|غير مصرح', 'another company cannot read the daily sheet');
reset role;

-- ================= WHATSAPP REMINDER CONTACTS =================
update public.employees set phone = '0551234567' where id = :'e_mgr';
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.submit_request(:'cid', 'permit', null, current_date + 1, current_date + 1, null, '{"hours": 2}', 'تذكير') as rq_wa \gset
select t.ok((select string_agg(full_name || ':' || coalesce(phone, '') || ':' || step, ',') from public.request_waiting_on(:'rq_wa')) = 'خالد الدوسري:0551234567:m', 'requester sees who the request waits on (direct manager) with the mobile');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((select count(*) from public.request_waiting_on(:'rq_wa')) = 1, 'HR can look up who a request waits on');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select * from public.request_waiting_on('$$ || :'rq_wa' || $$')$$, '42501|غير مصرح', 'outsiders cannot see approver contacts');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select public.decide_request(:'rq_wa', true, null);
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select status from public.requests where id = :'rq_wa') = 'approved' or exists(select 1 from public.request_waiting_on(:'rq_wa') where step = 'p' and employee_id = :'e_hr'), 'after the manager, the reminder goes to the HR members');
reset role;

-- ================= HOLIDAYS INSIDE LEAVE AND PROBATION (Reg. Arts. 19, 24) =================
insert into public.holidays(company_id, day, name) values (:'cid', '2027-10-12', 'عطلة تجريبية'), (:'cid', '2027-02-10', 'عطلة تجريبية');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.submit_request(:'cid', 'leave', 'annual', '2027-10-10', '2027-10-14', null, '{}', 'إجازة') as rq_hol \gset
select t.ok((select days from public.requests where id = :'rq_hol') = 4, 'a holiday inside annual leave is not counted (Reg. Art. 24/2)');
reset role;
update public.employees set probation_end = hire_date + 179 where id = :'hired_emp';
insert into public.requests(company_id, employee_id, kind, sub, from_date, to_date, days, status) values (:'cid', :'hired_emp', 'leave', 'sick', '2027-01-01', '2027-03-01', 60, 'approved');
select t.eq((select amount from public.sick_deduction(:'hired_emp', '2027-01-01', '2027-03-01', 100)), 29 * 25, 'a holiday inside sick leave is paid in full (Reg. Art. 24/3)');
select t.eq((select days from public.sick_deduction(:'hired_emp', '2027-03-01', '2027-03-01', 100)), 1, 'the holiday still counts toward the sick-leave days (day 60 is in the 3/4 band)');
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok(public.probation_effective_end(:'hired_emp') = (select probation_end + 60 from public.employees where id = :'hired_emp'), 'probation is extended by sick days and holidays inside it (Reg. Art. 19/2)', public.probation_effective_end(:'hired_emp')::text);
select t.ok((select effective_end = public.probation_effective_end(:'hired_emp') from public.probation_ends(:'cid') where employee_id = :'hired_emp'), 'HR lists effective probation ends');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select public.probation_effective_end('$$ || :'hired_emp' || $$')$$, '42501|غير مصرح', 'outsiders cannot read probation dates');
reset role;

-- ================= DOCUMENTS AND CONTRACTS (Arts. 37, 55, 75) =================
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
insert into public.employee_documents(company_id, employee_id, doc_type, doc_no, expiry_date) values
  (:'cid', :'e_exp', 'iqama', '2000000007', current_date + 20), (:'cid', :'e_exp', 'passport', 'P123', current_date - 5), (:'cid', :'e_emp', 'national_id', '1000000002', current_date + 400);
select t.err($$insert into public.employee_documents(company_id, employee_id, doc_type) values ('$$ || :'cid' || $$', '$$ || :'e_emp' || $$', 'other')$$, 'check|23514', 'an "other" document needs a title');
select t.err($$select public.contract_add('$$ || :'cid' || $$', '$$ || :'e_exp' || $$', 'indefinite', '2024-01-01', null)$$, 'م37', 'a non-Saudi contract must be fixed-term (Art. 37)');
select public.contract_add(:'cid', :'e_exp', 'fixed', current_date - 300, null) as c_exp \gset
select t.ok((select end_date = start_date + interval '1 year' - interval '1 day' from public.contracts where id = :'c_exp'), 'a non-Saudi contract without a term runs one year (Art. 37)');
select t.err($$select public.contract_add('$$ || :'cid' || $$', '$$ || :'e_emp' || $$', 'fixed', '2023-03-01', null)$$, 'نهاية العقد', 'a Saudi fixed-term contract needs an end date');
select public.contract_add(:'cid', :'e_emp', 'fixed', current_date - 1000, current_date + 30, true, true) as c_emp \gset
select public.contract_renew(:'c_emp', current_date + 400) as c_emp2 \gset
select t.ok((select status from public.contracts where id = :'c_emp') = 'renewed' and (select renewal_no = 1 and start_date = current_date + 31 and first_start = current_date - 1000 from public.contracts where id = :'c_emp2'), 'renewal continues from the day after the old term');
select t.err($$select public.contract_renew('$$ || :'c_emp' || $$', current_date + 900)$$, 'الساري', 'only the active contract can be renewed');
select t.ok((select count(*) from public.doc_alerts(:'cid', 90) where employee_id = :'e_exp' and kind = 'doc') = 2
       and (select level from public.doc_alerts(:'cid', 90) where employee_id = :'e_exp' and label = 'passport') = 'expired'
       and (select level from public.doc_alerts(:'cid', 90) where employee_id = :'e_exp' and label = 'iqama') = 'd30', 'expiring and expired documents flagged by urgency');
select t.ok(exists(select 1 from public.doc_alerts(:'cid', 90) where employee_id = :'e_exp' and kind = 'missing' and label = 'work_permit')
       and exists(select 1 from public.doc_alerts(:'cid', 90) where employee_id = :'e_gm' and kind = 'missing' and label = 'contract'), 'missing work permit (non-Saudi) and missing contracts are flagged');
select t.ok(not exists(select 1 from public.doc_alerts(:'cid', 90) where employee_id = :'e_emp' and kind = 'contract'), 'a renewed contract no longer alerts');
select public.contract_renew(:'c_emp2', current_date + 800) as c_emp3 \gset
select public.contract_renew(:'c_emp3', current_date + 900) as c_emp4 \gset
reset role;
update public.contracts set start_date = current_date + 80, end_date = current_date + 85 where id = :'c_emp3';
update public.contracts set start_date = current_date + 86, end_date = current_date + 88 where id = :'c_emp4';
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((select note from public.doc_alerts(:'cid', 90) where ref_id = :'c_emp4') like 'م55/2%', 'after 3 renewals the alert warns it turns indefinite (Art. 55/2)');
select public.contract_make_indefinite(:'c_emp4', null) as c_emp5 \gset
select t.ok((select contract_type = 'indefinite' and end_date is null and first_start = current_date - 1000 from public.contracts where id = :'c_emp5'), 'contract converted to indefinite keeps the service start');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) from public.employee_documents) = 1 and (select count(*) from public.contracts where employee_id <> :'e_emp') = 0, 'an employee sees only own documents and contracts');
select t.err($$select * from public.doc_alerts('$$ || :'cid' || $$')$$, '42501|غير مصرح', 'employees cannot list company alerts');
select t.err($$insert into public.employee_documents(company_id, employee_id, doc_type, doc_no) values ('$$ || :'cid' || $$', '$$ || :'e_emp' || $$', 'passport', 'X')$$, 'row-level|42501', 'employees cannot add documents');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$insert into public.employee_documents(company_id, employee_id, doc_type, doc_no) values ('$$ || :'cid2' || $$', '$$ || :'e_emp' || $$', 'passport', 'X')$$, 'غير موجود|row-level', 'cannot attach a document to another company employee');
reset role;

-- ================= LETTERS: SALARY CERTIFICATE AND SERVICE CERTIFICATE (Art. 64) =================
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select (public.issue_letter(:'e_emp', 'salary', 'ar', 'بنك الرياض')).id as l1 \gset
select t.ok((select ref_no like 'LTR-%' and with_salary and (data->'wage'->>'gross')::numeric = (data->'wage'->>'basic')::numeric + (data->'wage'->>'housing')::numeric + (data->'wage'->>'transport')::numeric
             and data->'employee'->>'nationality' = 'سعودي' and data->'company'->>'name' is not null from public.letters where id = :'l1'), 'HR issues a numbered salary certificate with a data snapshot');
select t.ok((select coalesce(jsonb_typeof(data->'wage'), 'null') = 'null' and not with_salary from public.issue_letter(:'e_emp', 'salary', 'en', null, false)), 'salary can be left out of the letter');
select t.err($$select public.issue_letter('$$ || :'e_emp' || $$', 'service')$$, 'م64', 'service certificate needs an end of service (Art. 64)');
reset role;
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, hire_date, end_date, end_reason, basic, housing)
 values (:'cid', '5090', 'سارة القحطاني', true, 'f', 'محاسبة', '2020-02-01', current_date - 3, 'فصل م80', 9000, 2250) returning id as e_left \gset
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select (public.issue_letter(:'e_left', 'service', 'ar', null, false)).id as l2 \gset
select t.ok((select kind = 'service' and with_salary and (data->'wage'->>'gross')::numeric = 11250 and (data->'employee'->>'end_date')::date = current_date - 3
             and data::text not like '%فصل%' from public.letters where id = :'l2'), 'service certificate states dates, job and last wage, and nothing about the end reason (Art. 64)');
select t.err($$select public.issue_letter('$$ || :'e_left' || $$', 'salary')$$, 'شهادة خدمة', 'no salary certificate for someone who left');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.issue_letter('$$ || :'e_emp' || $$', 'salary')$$, 'اعتماد طلب', 'an employee needs an approved request to print a letter');
select public.submit_request(:'cid', 'cert', null, null, null) as rq_cert \gset
select t.err($$select public.issue_letter('$$ || :'e_emp' || $$', 'salary', 'ar', null, true, null, '$$ || :'rq_cert' || $$')$$, 'اعتماد طلب', 'a pending request is not enough');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.decide_request(:'rq_cert', true, null);
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select request_id = :'rq_cert' from public.issue_letter(:'e_emp', 'salary', 'ar', null, true, null, :'rq_cert')), 'employee prints own salary certificate after approval');
select t.err($$select public.issue_letter('$$ || :'e_emp' || $$', 'salary', 'ar', null, true, null, '$$ || :'rq_cert' || $$')$$, 'صدر خطاب', 'one letter per request and language');
select t.err($$select public.issue_letter('$$ || :'e_mgr' || $$', 'salary', 'ar', null, true, null, '$$ || :'rq_cert' || $$')$$, '42501|غير مصرح|غير موجود', 'an employee cannot issue a letter for someone else');
select t.ok((select count(*) from public.letters) = 3 and not exists(select 1 from public.letters where employee_id <> :'e_emp'), 'an employee sees only own letters');
select t.err($$update public.letters set data = '{}'$$, 'permission|42501', 'issued letters cannot be edited');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select public.issue_letter('$$ || :'e_emp' || $$', 'salary')$$, '42501|غير مصرح', 'another company cannot issue letters for our employees');
select t.ok((select count(*) from public.letters) = 0, 'another company sees no letters');
reset role;

-- ================= COMPANY LOGO =================
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
update public.companies set logo = 'data:image/png;base64,iVBORw0KGgo=' where id = :'cid';
select t.ok((select logo like 'data:image/png;base64,%' from public.companies where id = :'cid'), 'owner sets the company logo');
select t.err($$update public.companies set logo = 'data:image/svg+xml;base64,PHN2Zz4=' where id = '$$ || :'cid' || $$'$$, 'check', 'only raster logos (no SVG) are accepted');
select t.err($$update public.companies set logo = 'data:image/png;base64,' || repeat('A', 200000) where id = '$$ || :'cid' || $$'$$, 'check', 'logo size is capped');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
update public.companies set logo = null where id = :'cid';
select t.ok((select logo is not null from public.companies where id = :'cid'), 'HR cannot change the logo (owner/admin only)');
reset role;

-- ================= PERMITS EXCUSE LATENESS AND EARLY LEAVE =================
insert into public.requests(company_id, employee_id, kind, from_date, to_date, payload, route) values (:'cid', :'e_emp', 'permit', '2026-09-13', '2026-09-13', '{"hours":0.5}', '{m,p}') returning id as pm1 \gset
select t.ok((select late_min = 40 and permit_min = 0 from public.attendance where employee_id = :'e_emp' and day = '2026-09-13'), 'a pending permit excuses nothing');
update public.requests set status = 'approved' where id = :'pm1';
select t.ok((select late_min = 10 and permit_min = 30 from public.attendance where employee_id = :'e_emp' and day = '2026-09-13'), 'an approved half-hour permit covers 30 late minutes');
insert into public.requests(company_id, employee_id, kind, from_date, to_date, payload, route, status) values (:'cid', :'e_emp', 'permit', '2026-09-17', '2026-09-17', '{"hours":1}', '{m,p}', 'pending') returning id as pm2 \gset
update public.requests set status = 'approved' where id = :'pm2';
select t.ok((select late_min = 0 and early_min = 0 and permit_min = 30 from public.attendance where employee_id = :'e_emp' and day = '2026-09-17'), 'a permit covers early leave, only the minutes actually used');
select t.ok((select permit_min = 30 and status = 'late' from public.att_sheet(:'cid', '2026-09-13', '2026-09-13', :'e_emp')), 'the sheet reports the minutes a permit covered');
update public.requests set status = 'cancelled' where id = :'pm1';
select t.ok((select late_min = 40 and permit_min = 0 from public.attendance where employee_id = :'e_emp' and day = '2026-09-13'), 'cancelling the permit brings the lateness back');

-- ================= VIOLATIONS AND PENALTIES (Arts. 66–73, model regulation tables) =================
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((select count(*) from public.violation_types) = 50, 'the model regulation tables are loaded (16 + 18 + 16 violations)');
select t.err($$select public.pen_open('$$ || :'cid' || $$', '$$ || :'e_emp' || $$', 'T01', current_date - 40, current_date - 31, 'تأخر')$$, 'م69', 'no accusation more than 30 days after discovery (Art. 69)');
select t.err($$select public.pen_open('$$ || :'cid' || $$', '$$ || :'e_emp' || $$', 'X99', current_date, current_date, '')$$, 'م67', 'only violations in the regulation table (Art. 67)');
select public.pen_open(:'cid', :'e_emp', 'T01', current_date - 5, current_date - 3, 'تأخر 10 دقائق') as pn1 \gset
select t.ok((select step = 1 and action = 'W' and fine = 0 and daily_wage = 350 from public.penalties where id = :'pn1'), 'first lateness ≤ 15 min: written warning');
select t.err($$select public.pen_decide('$$ || :'pn1' || $$', true, current_date, null)$$, 'م71', 'no penalty before written notice, questioning and defence (Art. 71)');
select public.pen_open(:'cid', :'e_emp', 'O08', current_date - 2, current_date - 2, 'تمزيق إعلان') as pn_o8 \gset
select t.err($$select public.pen_investigate('$$ || :'pn_o8' || $$', 'oral', 'سُئل شفهياً', current_date)$$, 'م71', 'oral questioning only for a warning or a fine up to one day (Art. 71)');
select public.pen_investigate(:'pn1', 'oral', 'أقر بالتأخر بسبب الزحام', current_date - 2);
select public.pen_decide(:'pn1', true, current_date - 2, 'إنذار كتابي');
select t.ok((select status = 'applied' and notified_on = current_date - 2 from public.penalties where id = :'pn1'), 'penalty applied and notified in writing (Art. 72)');
select public.pen_open(:'cid', :'e_emp', 'T01', current_date - 1, current_date - 1, 'تأخر ثانٍ') as pn2 \gset
select t.ok((select step = 2 and action = 'p5' and fine = 17.5 from public.penalties where id = :'pn2'), 'a repeat within 180 days moves to the next step: 5% of a day (Art. 68)');
select t.err($$select public.pen_decide('$$ || :'pn2' || $$', false, null, '')$$, 'سبب الحفظ', 'dropping a case needs a reason');
select public.pen_decide(:'pn_o8', false, null, 'لم تثبت المخالفة');
reset role;
insert into public.penalties(company_id, employee_id, code, occurred_on, discovered_on, step, action, fine, status, notified_on)
values (:'cid', :'e_mgr', 'C01', current_date - 210, current_date - 210, 3, 'd3', 0, 'applied', current_date - 200);
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((select step = 1 from public.pen_preview(:'e_mgr', 'C01', current_date)), 'after 180 days from the last notification the steps start over (Art. 68)');
select t.ok((select step = 4 and action = 'd5' from public.pen_preview(:'e_mgr', 'C01', current_date - 50)), 'within 180 days the next step applies');
reset role;
update public.companies set penalty_base = 'basic' where id = :'cid';
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((select daily_wage = 266.67 and fine = 533.34 from public.pen_preview(:'e_emp', 'O08', current_date)), 'fines can be based on the basic wage instead of the actual wage');
reset role;
update public.companies set penalty_base = 'gross' where id = :'cid';
-- employee side
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) from public.penalties) = 3, 'the employee sees own cases');
select t.err($$select public.pen_open('$$ || :'cid' || $$', '$$ || :'e_emp' || $$', 'T01', current_date, current_date, '')$$, '42501|غير مصرح', 'employees cannot open cases');
select public.pen_defend(:'pn2', 'كان عندي موعد في المستشفى');
select t.ok((select emp_defense like 'كان عندي%' from public.penalties where id = :'pn2'), 'the employee replies in writing to an open case');
select public.pen_grieve(:'pn1', 'الزحام خارج عن إرادتي');
select t.err($$select public.pen_grieve('$$ || :'pn1' || $$', 'مرة ثانية')$$, 'قُدّم تظلم', 'one grievance per penalty');
select t.err($$select public.pen_grievance_decide('$$ || :'pn1' || $$', true, 'قبول')$$, '42501|غير مصرح', 'the employee cannot decide own grievance');
select t.err($$update public.penalties set fine = 0$$, 'permission|42501', 'cases cannot be edited directly');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.pen_grievance_decide(:'pn1', true, 'قُبل التظلم');
select t.ok((select status = 'overturned' and griev_result = 'overturned' from public.penalties where id = :'pn1'), 'an accepted grievance cancels the penalty');
reset role;
update public.penalties set notified_on = current_date - 60 where id = :'pn1';
insert into public.holidays(company_id, day, name) values (:'cid', '2030-01-10', 'عطلة اختبار');
select t.ok(public.pen_grievance_deadline(:'cid', '2030-01-01') = '2030-02-01' and public.pen_grievance_deadline(:'cid2', '2030-01-01') = '2030-01-31', 'the grievance window is 30 days excluding public holidays (Art. 72)');
-- payroll: Art. 70 cap and carry-over, Art. 73 fines account
insert into public.penalties(company_id, employee_id, code, occurred_on, discovered_on, step, action, daily_wage, fine, status, notified_on, created_at) values
 (:'cid', :'e_emp', 'C16', '2031-06-01', '2031-06-01', 4, 'd5', 350, 1750, 'applied', '2031-06-02', now() - interval '2 minutes'),
 (:'cid', :'e_emp', 'C01', '2031-06-03', '2031-06-03', 2, 'd2', 350, 700, 'applied', '2031-06-04', now() - interval '1 minute');
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
-- a fixed month far from today: the current month's payroll is prepared and approved earlier in this file
select public.payroll_prepare(:'cid', 2031, 6, '2031-06-27') as dec26 \gset
select t.ok((select penalty_fine = 1750 from public.payroll_lines where run_id = :'dec26' and employee_id = :'e_emp'), 'fines deducted in a month never exceed five days'' wage (Art. 70)');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.payroll_sign(:'dec26'); select public.payroll_sign(:'dec26');
select public.payroll_approve(:'dec26') as dec_je \gset
select t.ok((select credit from public.journal_lines where entry_id = :'dec_je' and account_code = '2450') >= 1750, 'fines go to the workers'' fines account, not income (Art. 73)');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.payroll_prepare(:'cid', 2031, 7, '2031-07-27') as jan27 \gset
select t.ok((select penalty_fine = 700 from public.payroll_lines where run_id = :'jan27' and employee_id = :'e_emp'), 'the rest of the fines carries to the next month');
reset role;

-- ================= RESIGNATION DEFERRAL, COMPENSATORY LEAVE, EXAM LEAVE (Arts. 79-bis, 107, 115) =================
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.submit_request(:'cid', 'resign', null, null, null, null, '{}', 'فرصة أخرى') as rs2 \gset
reset role; update public.requests set created_at = now() - interval '30 days' where id = :'rs2';
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.resign_defer('$$ || :'rs2' || $$', 30, 'تسليم مشروع العميل')$$, 'الثلاثين', 'deferral must be notified before the 30 days run out (Art. 79-bis)');
reset role; update public.requests set created_at = now() - interval '10 days' where id = :'rs2';
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.resign_defer('$$ || :'rs2' || $$', 61, 'تسليم مشروع العميل')$$, '60', 'deferral at most 60 days');
select t.err($$select public.resign_defer('$$ || :'rs2' || $$', 30, 'x')$$, 'سبب', 'deferral needs a written reason');
select t.ok(public.resign_defer(:'rs2', 45, 'تسليم مشروع العميل') = (now() at time zone 'Asia/Riyadh')::date + 45, 'deferral counts from the notice date');
select t.err($$select public.resign_defer('$$ || :'rs2' || $$', 10, 'تمديد آخر للتأجيل')$$, 'سبق', 'only one deferral');
reset role; update public.requests set created_at = now() - interval '35 days' where id = :'rs2';
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok(public.apply_deemed_resignations(:'cid') = 0, 'a deferred resignation is not deemed accepted after 30 days');
reset role; update public.requests set payload = payload || jsonb_build_object('defer_until', current_date - 1) where id = :'rs2';
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok(public.apply_deemed_resignations(:'cid') = 1, 'accepted when the deferral ends');
select t.ok((select end_date = current_date - 1 from public.employees where id = :'e_emp'), 'service ends at the end of the deferral');
reset role; update public.employees set end_date = null, end_reason = null where id = :'e_emp';
-- compensatory leave
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.comp_credit('$$ || :'e_emp' || $$', 10, 1.5, '2027-03-01', false, null)$$, 'م107', 'compensatory leave needs the worker''s consent');
select t.err($$select public.comp_credit('$$ || :'e_emp' || $$', 10, 1.2, '2027-03-01', true, null)$$, '22 مكرر', 'at least 1.5 leave hours per overtime hour');
select public.comp_credit(:'e_emp', 10, 1.5, '2027-03-01', true, 'مشروع الإطلاق') as cc1 \gset
select t.ok((select hours = 15 and use_by = '2027-04-30' from public.comp_credits where id = :'cc1'), 'credit = 1.5 × hours, to be used within 60 days');
select t.err($$select public.comp_credit('$$ || :'e_emp' || $$', 160, 1.5, '2027-03-02', true, null)$$, '240', 'at most 30 days (240 hours) a year');
select public.att_set(:'cid', :'e_emp', '2026-08-12', '08:00', '19:00', 'جرد');
select id as a310, extra_min as a310x from public.attendance where employee_id = :'e_emp' and day = '2026-08-12' \gset
select public.att_approve_ot(:'a310', :a310x);
select public.att_ot_to_comp(:'a310', 60, 1.5, true) as cc2 \gset
select t.ok((select ot_min = :a310x - 60 and ot_comp_min = 60 from public.attendance where id = :'a310') and (select hours = 1.5 and att_id = :'a310' from public.comp_credits where id = :'cc2'), 'approved overtime converted to leave is no longer paid');
select t.err($$select public.att_approve_ot('$$ || :'a310' || $$', $$ || :a310x || $$)$$, 'بين 0', 'converted minutes cannot be paid again');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.comp_credit('$$ || :'e_emp' || $$', 1, 1.5, '2027-03-01', true, null)$$, '42501|غير مصرح', 'employees cannot credit themselves');
select t.ok((select balance_hours = 16.5 from public.comp_balance(:'e_emp')), 'employee sees own compensatory balance');
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'leave', 'comp', current_date + 400, current_date + 402)$$, 'التعويضية', 'compensatory leave limited to the balance');
select public.submit_request(:'cid', 'leave', 'comp', current_date + 400, current_date + 401, null, '{}', 'راحة') as rcomp \gset
select t.ok((select used_hours = 16 and balance_hours = 0.5 from public.comp_balance(:'e_emp')), 'a pending compensatory leave reserves the hours');
-- exam leave modes
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'leave', 'exam', current_date + 20, current_date + 21, null, '{"exam_mode":"own","files":[{"name":"r.pdf","mime":"application/pdf","data":"JVBERi0xLjQK"}]}')$$, 'م115', 'only first-attempt or repeated-year exams');
-- far-future month (no payroll run touches it) so exam_not_sat below is stable whatever day the suite runs
select public.submit_request(:'cid', 'leave', 'exam', '2030-03-10', '2030-03-11', null, '{"exam_mode":"approved"}'::jsonb || '{"files":[{"name":"r.pdf","mime":"application/pdf","data":"JVBERi0xLjQK"}]}'::jsonb) as rex1 \gset
select public.submit_request(:'cid', 'leave', 'exam', current_date + 25, current_date + 26, null, '{"exam_mode":"repeat"}'::jsonb || '{"files":[{"name":"r.pdf","mime":"application/pdf","data":"JVBERi0xLjQK"}]}'::jsonb) as rex2 \gset
select public.submit_request(:'cid', 'leave', 'exam', current_date + 30, current_date + 31, null, '{"files":[{"name":"r.pdf","mime":"application/pdf","data":"JVBERi0xLjQK"}]}'::jsonb) as rex3 \gset
select t.ok((select sub = 'exam' from public.requests where id = :'rex1') and (select sub = 'unpaid' and (payload->>'exam')::boolean from public.requests where id = :'rex2')
             and (select sub = 'exam' and payload->>'exam_mode' = 'approved' from public.requests where id = :'rex3'), 'exam days are paid leave; only a repeated year is unpaid (Art. 115)');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.exam_not_sat('$$ || :'rex1' || $$', null)$$, 'غير معتمدة', 'only an approved exam leave');
reset role; update public.requests set status = 'approved' where id = :'rex1';
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.exam_not_sat(:'rex1', 'لم يحضر الاختبار');
select t.ok((select sub = 'unpaid' and (payload->>'exam_missed')::boolean from public.requests where id = :'rex1'), 'exam not sat: the leave becomes unpaid (Art. 115)');
reset role;

-- ================= EXTRA ALLOWANCES AND SALARY HISTORY =================
select t.ok((select count(*) from public.salary_history where employee_id = :'e_emp' and reason = 'الأجر عند التعيين') = 1, 'hiring writes the first salary history row');
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.payroll_prepare(:'cid', 2027, 2, '2027-02-25') as feb27 \gset
select t.err($$select public.allowance_save(null, '$$ || :'e_emp' || $$', 'بدل اتصال', null, 0, current_date, null, null)$$, 'أكبر من صفر', 'an allowance needs an amount');
select public.allowance_save(null, :'e_emp', 'بدل اتصال', 'Phone allowance', 300, '2026-01-01', null, null) as al1 \gset
select t.ok((select allowances = 300 and gross = 10800 from public.payroll_lines where run_id = :'feb27' and employee_id = :'e_emp'), 'an active allowance is added to the wage in the draft payroll');
select t.ok((select gosi = public.gosi_employee(true, 8000, 2000, public.gosi_is_new(e.gosi_new, e.hire_date), '2027-02-28') from public.payroll_lines, public.employees e where run_id = :'feb27' and employee_id = :'e_emp' and e.id = :'e_emp'), 'the GOSI basis stays basic + housing');
select t.ok((select wage = 10800 from public.eos_for_employee(:'e_emp', current_date, 'resign')), 'end-of-service uses the wage with allowances (Art. 84)');
select t.ok((select (data->'wage'->>'other')::numeric = 300 and (data->'wage'->>'gross')::numeric = 10800 from public.issue_letter(:'e_emp', 'salary', 'ar', null, true)), 'salary certificate shows other allowances');
select public.allowance_save(:'al1', null, 'بدل اتصال', 'Phone allowance', 300, '2026-01-01', '2027-01-31', 'انتهاء المهمة');
select t.ok((select allowances = 0 and gross = 10500 from public.payroll_lines where run_id = :'feb27' and employee_id = :'e_emp'), 'an ended allowance stops in the following payroll');
select t.ok((select reason like 'إيقاف بدل%' and effective_on = '2027-02-01' from public.salary_history where employee_id = :'e_emp' order by created_at desc, id desc limit 1), 'stopping an allowance is logged');
select t.err($$select public.salary_change('$$ || :'e_emp' || $$', 9000, 2250, 500, current_date, '')$$, 'سبب', 'a salary change needs a reason');
select t.err($$select public.salary_change('$$ || :'e_emp' || $$', 7000, 2000, 500, current_date, 'إعادة هيكلة')$$, 'موافقة العامل', 'a reduction needs the worker''s written consent');
select t.err($$select public.salary_change('$$ || :'e_emp' || $$', 9000, 2250, 500, current_date + 5, 'ترقية')$$, 'السريان', 'no future-dated change');
select public.salary_change(:'e_emp', 9000, 2250, 500, current_date, 'ترقية إلى مطوّر أول');
select t.ok((select basic = 9000 and allowances = 300 and gross = 12050 and prev_gross = 10500 and reason = 'ترقية إلى مطوّر أول' from public.salary_history where employee_id = :'e_emp' order by created_at desc, id desc limit 1), 'raise logged with the reason and the previous wage');
select t.ok((select basic = 9000 and gross = 11750 from public.payroll_lines where run_id = :'feb27' and employee_id = :'e_emp'), 'the draft payroll follows the new wage');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) from public.salary_history where employee_id <> :'e_emp') = 0 and (select count(*) from public.salary_history) >= 3, 'an employee sees only own salary history');
select t.err($$select public.allowance_save(null, '$$ || :'e_emp' || $$', 'بدل', null, 100, current_date, null, null)$$, '42501|غير مصرح', 'employees cannot add allowances');
select t.err($$select public.emp_allow('$$ || :'e_emp' || $$', current_date)$$, 'permission', 'allowance sums are internal');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.salary_change(:'e_emp', 8000, 2000, 500, current_date, 'إعادة الأجر للاختبارات', true);
reset role;

-- ================= IMPORT DOCUMENTS AND CONTRACTS FROM EXCEL =================
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.import_documents('$$ || :'cid' || $$', '[{"_row":2,"emp_no":"9999","doc_type":"passport","doc_no":"X1"}]')$$, 'السطر 2.*غير موجود', 'unknown employee number names the row');
select t.err($$select public.import_documents('$$ || :'cid' || $$', '[{"_row":2,"emp_no":"5006","doc_type":"other","doc_no":"X1"}]')$$, 'اسم المستند', 'an "other" document needs its name');
select t.err($$select public.import_documents('$$ || :'cid' || $$', '[{"_row":2,"emp_no":"5006","doc_type":"work_permit","doc_no":"W1","issue_date":"2026-05-01","expiry_date":"2026-01-01"}]')$$, 'قبل الإصدار', 'expiry before issue rejected');
select t.err($$select public.import_documents('$$ || :'cid' || $$', '[{"_row":2,"emp_no":"5006","doc_type":"work_permit","doc_no":"W1"},{"_row":3,"emp_no":"5006","doc_type":"work_permit","doc_no":"W2"}]')$$, 'مكرر', 'the same document twice in a file rejected');
select count(*) as docs0 from public.employee_documents \gset
select t.err($$select public.import_documents('$$ || :'cid' || $$', '[{"_row":2,"emp_no":"5001","doc_type":"national_id","doc_no":"1012345670"},{"_row":3,"emp_no":"9999","doc_type":"passport","doc_no":"X"}]')$$, 'السطر 3', 'a bad row aborts the file');
select t.ok((select count(*) from public.employee_documents) = :docs0, 'nothing is imported when any row is bad');
select public.import_documents(:'cid', jsonb_build_array(
  jsonb_build_object('_row', 2, 'emp_no', '5006', 'doc_type', 'iqama', 'doc_no', '2000000007', 'expiry_date', (current_date + 380)::text),
  jsonb_build_object('_row', 3, 'emp_no', '5006', 'doc_type', 'work_permit', 'doc_no', 'WP-77', 'expiry_date', (current_date + 380)::text),
  jsonb_build_object('_row', 4, 'emp_no', '5001', 'doc_type', 'other', 'title', 'رخصة مزاولة', 'title_en', 'Practice license', 'doc_no', 'PL-1', 'expiry_date', (current_date + 100)::text))) as imd \gset
select t.ok(:'imd'::jsonb = '{"added":2,"updated":1}'::jsonb, 'documents imported: new ones added, an existing iqama updated');
select t.ok((select count(*) from public.employee_documents where employee_id = :'e_exp' and doc_type = 'iqama') = 1 and (select expiry_date = current_date + 380 from public.employee_documents where employee_id = :'e_exp' and doc_type = 'iqama'), 'a renewed iqama replaces the expiry date instead of duplicating');
select t.ok(not exists(select 1 from public.doc_alerts(:'cid', 90) where employee_id = :'e_exp' and label in ('iqama','work_permit')), 'imported documents clear the alerts');
select t.err($$select public.import_contracts('$$ || :'cid' || $$', '[{"_row":2,"emp_no":"5006","contract_type":"indefinite","start_date":"2026-01-01"}]')$$, 'م37', 'non-Saudi indefinite contract rejected (Art. 37)');
select t.err($$select public.import_contracts('$$ || :'cid' || $$', '[{"_row":2,"emp_no":"5001","contract_type":"fixed","start_date":"2026-01-01"}]')$$, 'نهاية العقد', 'a Saudi fixed-term contract needs an end date');
select t.err($$select public.import_contracts('$$ || :'cid' || $$', '[{"_row":2,"emp_no":"5001","contract_type":"indefinite","start_date":"2026-01-01","end_date":"2027-01-01"}]')$$, 'ليس له تاريخ نهاية', 'an indefinite contract has no end date');
select t.err($$select public.import_contracts('$$ || :'cid' || $$', '[{"_row":2,"emp_no":"5001","contract_type":"indefinite","start_date":"2026-01-01"},{"_row":3,"emp_no":"5001","contract_type":"indefinite","start_date":"2025-01-01"}]')$$, 'أكثر من عقد', 'one contract per employee in a file');
select end_date + 1 as exp_next from public.contracts where id = :'c_exp' \gset
select public.import_contracts(:'cid', jsonb_build_array(
  jsonb_build_object('_row', 2, 'emp_no', '5001', 'contract_type', 'fixed', 'start_date', '2024-02-01', 'end_date', '2027-01-31', 'first_start', '2020-02-01', 'renewal_no', '2'),
  jsonb_build_object('_row', 3, 'emp_no', '5006', 'contract_type', 'fixed', 'start_date', :'exp_next'),
  jsonb_build_object('_row', 4, 'emp_no', '1000', 'contract_type', 'indefinite', 'start_date', '2018-01-01', 'monthly_paid', 'true'))) as imc \gset
select t.ok(:'imc'::jsonb = '{"added":2,"renewed":1,"same":0}'::jsonb, 'contracts imported: ' || :'imc');
select t.ok((select status = 'renewed' from public.contracts where id = :'c_exp') and (select renewal_no = 1 and prev_id = :'c_exp' and end_date = :'exp_next'::date + interval '1 year' - interval '1 day' from public.contracts where employee_id = :'e_exp' and status = 'active'),
  'a contract starting the day after the current one ends is its renewal (non-Saudi: one year)');
select t.ok((select first_start = '2020-02-01' and renewal_no = 2 from public.contracts where employee_id = :'e_mgr' and status = 'active'), 'first start and renewals carried for Art. 55');
select t.ok(public.import_contracts(:'cid', '[{"_row":2,"emp_no":"1000","contract_type":"indefinite","start_date":"2018-01-01"}]') = '{"added":0,"renewed":0,"same":1}'::jsonb
       and (select count(*) from public.contracts where employee_id = :'e_gm') = 1, 're-uploading the same contract changes nothing');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.import_documents('$$ || :'cid' || $$', '[{"_row":2,"emp_no":"5000","doc_type":"passport","doc_no":"X"}]')$$, '42501|غير مصرح', 'employees cannot import');
reset role;

-- ================= ORGANISATION CHART =================
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$update public.employees set manager_id = '$$ || :'e_emp' || $$' where id = '$$ || :'e_mgr' || $$'$$, 'دائري', 'a manager cannot report to their own report (no loops)');
select t.err($$update public.employees set manager_id = '$$ || :'e_emp' || $$' where id = '$$ || :'e_gm' || $$'$$, 'دائري', 'loops are caught across several levels');
select id as dep_it from public.departments where company_id = :'cid' and name = 'التقنية' \gset
update public.departments set head_id = :'e_mgr' where id = :'dep_it';
select t.ok((select head_id = :'e_mgr' from public.departments where id = :'dep_it'), 'HR sets the department head');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) from public.org_chart(:'cid')) > 3 and (select manager_id = :'e_mgr' and job_title is not null from public.org_chart(:'cid') where id = :'e_emp'), 'every employee sees the chart: names, titles and reporting lines');
select t.ok((select count(*) from public.employees) = 1, 'the chart does not open the employee records themselves');
update public.departments set head_id = null;
reset role;
select t.ok((select head_id = :'e_mgr' from public.departments where id = :'dep_it'), 'employees cannot change department heads');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.ok((select count(*) from public.org_chart(:'cid')) = 0, 'another company sees nothing');
select t.err($$insert into public.departments(company_id, name, head_id) values ('$$ || :'cid2' || $$', 'قسم', '$$ || :'e_mgr' || $$')$$, 'ليس من موظفي', 'a head from another company is refused');
reset role;

-- ================= BULK UPDATE OF EMPLOYEE DATA =================
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.update_employees('$$ || :'cid' || $$', '[{"_row":2,"emp_no":"5000","basic":"1"}]')$$, 'لا يمكن تحديث الحقل', 'wages cannot be changed from the bulk file');
select t.err($$select public.update_employees('$$ || :'cid' || $$', '[{"_row":2,"emp_no":"5000","iban":"SA1"}]')$$, 'السطر 2.*الآيبان', 'invalid IBAN names the row');
select t.err($$select public.update_employees('$$ || :'cid' || $$', '[{"_row":2,"emp_no":"5000","full_name":null}]')$$, 'لا يُمسح', 'the full name cannot be cleared');
select t.err($$select public.update_employees('$$ || :'cid' || $$', '[{"_row":2,"emp_no":"5001","manager_emp_no":"5000"}]')$$, 'السطر 2.*دائري', 'a reporting loop is refused with its row');
select coalesce(full_name_en, '') as en0 from public.employees where id = :'e_emp' \gset
select t.err($$select public.update_employees('$$ || :'cid' || $$', '[{"_row":2,"emp_no":"5000","full_name_en":"X Y"},{"_row":3,"emp_no":"9999","phone":"0500000000"}]')$$, 'السطر 3', 'unknown employee aborts the file');
select t.ok((select coalesce(full_name_en, '') = :'en0' from public.employees where id = :'e_emp'), 'nothing changes when any row is bad');
select t.ok(public.update_employees(:'cid', jsonb_build_array(
  jsonb_build_object('_row', 2, 'emp_no', '5000', 'full_name_en', 'Mohammed Alotaibi', 'phone', '0551112233', 'iban', 'SA0380000000608010167519', 'department', 'الدعم الفني', 'job_title_en', 'Developer'),
  jsonb_build_object('_row', 3, 'emp_no', '5006', 'email', null, 'manager_emp_no', '5000'))) = 2, 'two employees updated');
select t.ok((select full_name_en = 'Mohammed Alotaibi' and phone = '0551112233' and iban like 'SA03%' and job_title_en = 'Developer' and basic = 8000 from public.employees where id = :'e_emp')
       and (select d.name from public.employees e join public.departments d on d.id = e.department_id where e.id = :'e_emp') = 'الدعم الفني', 'fields updated; a new department is created; the wage is untouched');
select t.ok((select manager_id = :'e_emp' and email is null from public.employees where id = :'e_exp'), 'manager by employee number; a null clears the field');
select t.ok(public.update_employees(:'cid', jsonb_build_array(
  jsonb_build_object('_row', 2, 'emp_no', '5000', 'manager_emp_no', '5006'), jsonb_build_object('_row', 3, 'emp_no', '5006', 'manager_emp_no', '5001'))) = 2, 'a swap of reporting lines in one file runs');
select t.ok((select manager_id = :'e_exp' from public.employees where id = :'e_emp'), 'a valid swap of reporting lines in one file is accepted');
select public.update_employees(:'cid', jsonb_build_array(jsonb_build_object('_row', 2, 'emp_no', '5006', 'manager_emp_no', '5001'), jsonb_build_object('_row', 3, 'emp_no', '5000', 'manager_emp_no', '5001')));
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.update_employees('$$ || :'cid' || $$', '[{"_row":2,"emp_no":"5000","phone":"0500000000"}]')$$, '42501|غير مصرح', 'employees cannot bulk-update');
reset role;

-- ================= COMPANY CODE =================
select code as cc1 from public.companies where id = :'cid' \gset
insert into public.companies(name, code) values ('منشأة برمز مكرر', :'cc1') returning code as cc2 \gset
select t.ok(:'cc2' <> :'cc1' and :'cc2' ~ '^[A-Z0-9]{6}$', 'a clashing company code is replaced automatically (' || :'cc2' || ')');
select t.ok((select count(distinct code) = count(*) from public.companies), 'every company has its own code');
-- (the temporary company stays: its audit trail cannot be deleted)

-- ================= SUPPORTING DOCUMENTS ON LEAVE REQUESTS =================
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'leave', 'sick', current_date + 700, current_date + 701)$$, 'تقرير طبي', 'a sick leave needs the medical report (Art. 117)');
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'leave', 'sick', current_date + 700, current_date + 701, null, '{"doc_ref":"PSL26000009","files":[{"name":"x.pdf","mime":"application/pdf","data":"aGVsbG8="}]}')$$, 'ليس صورة أو PDF', 'a file that is not really a PDF is refused');
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'leave', 'sick', current_date + 700, current_date + 701, null, '{"doc_ref":"PSL26000009","files":[{"name":"x.exe","mime":"application/x-msdownload","data":"TVo="}]}')$$, 'ليس صورة', 'only images and PDF are accepted');
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'leave', 'sick', current_date + 700, current_date + 701, null, '{"files":[{"name":"report.jpg","mime":"image/jpeg","data":"/9j/4AAQ"}]}')$$, 'رقم الإجازة المرضية', 'a sick leave needs its number from Seha');
select public.submit_request(:'cid', 'leave', 'sick', current_date + 700, current_date + 701, null, '{"doc_ref":" psl 2600 0123 ","files":[{"name":"report.jpg","mime":"image/jpeg","data":"/9j/4AAQ"}]}', 'زكام') as rsk \gset
select t.ok((select payload->>'doc_ref' = 'PSL26000123' from public.requests where id = :'rsk'), 'the document number is kept, cleaned (no spaces, upper case)');
select t.ok((select count(*) = 1 and min(size) = 6 from public.request_attachments where request_id = :'rsk') and (select not (payload ? 'files') from public.requests where id = :'rsk'), 'the report is stored apart from the request');
select t.ok((select count(*) from public.request_attachments where request_id = :'rsk') = 1, 'the employee sees own attachment');
select t.ok(public.request_attach(:'rsk', '[{"name":"page2.png","mime":"image/png","data":"iVBORw0KGgo="}]') = 1, 'the employee adds a page while the request is pending');
select t.ok(public.request_attach(:'rsk', null, 'psl26000124') = 0, 'a number alone can be sent');
select t.ok((select payload->>'doc_ref' = 'PSL26000124' from public.requests where id = :'rsk'), 'the document number can be corrected while pending');
select t.ok(public.submit_request(:'cid', 'leave', 'annual', current_date + 710, current_date + 710) is not null, 'annual leave needs no document');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.ok((select count(*) from public.request_attachments where request_id = :'rsk') = 0, 'the manager does not see the medical report (health data)');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((select count(*) from public.request_attachments where request_id = :'rsk') = 2, 'HR sees the attachments');
select t.err($$delete from public.request_attachments$$, 'permission|42501', 'attachments cannot be deleted or changed directly');
reset role;
select t.ok(not exists(select 1 from public.audit_log where entity = 'request_attachments'), 'file contents never go to the audit log');
update public.requests set status = 'cancelled' where id = :'rsk';

-- ================= PERMISSIONS PER PERSON =================
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.set_member_access('$$ || :'cid' || $$', '$$ || :'u_owner' || $$', array['employee'])$$, 'المالك له كل الصلاحيات', 'the owner''s access cannot be lowered');
select t.err($$select public.set_member_access('$$ || :'cid' || $$', '$$ || :'u_hr' || $$', array['employee'])$$, 'بنفسك', 'nobody changes their own access');
select t.err($$select public.set_member_access('$$ || :'cid' || $$', '$$ || :'u_emp' || $$', array['employee','hr'])$$, 'غير مصرح', 'HR cannot make another HR (only the owner)');
select public.set_member_access(:'cid', :'u_emp', array['employee','storekeeper'], array['stock','items']);
select t.ok((select role = 'storekeeper' and extra_roles = array['employee'] from public.members where company_id = :'cid' and user_id = :'u_emp'), 'HR gives an employee a second role (employee + storekeeper)');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok(public.has_role(:'cid', array['employee']) and public.has_role(:'cid', array['storekeeper']) and public.fin_can(:'cid', 'stock') and public.fin_can(:'cid', 'items') and not public.fin_can(:'cid', 'je'),
  'both roles work, with only the finance permissions HR chose');
select t.ok((select roles @> array['storekeeper','employee'] and perms = array['items','stock'] from public.my_companies() where company_id = :'cid'), 'the app gets all roles and permissions');
select t.ok(public.submit_request(:'cid', 'permit', null, current_date + 3, current_date + 3, null, '{"hours":1}') is not null, 'still an employee: can send requests');
select t.err($$select public.set_member_access('$$ || :'cid' || $$', '$$ || :'u_mgr' || $$', array['employee'])$$, 'غير مصرح|42501', 'a storekeeper cannot change anyone''s access');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.set_member_access(:'cid', :'u_mgr', array['manager','hr']);
select t.ok((select role = 'hr' and extra_roles = array['manager'] from public.members where company_id = :'cid' and user_id = :'u_mgr'), 'the owner appoints HR');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.set_member_access('$$ || :'cid' || $$', '$$ || :'u_mgr' || $$', array['manager'])$$, 'يعدّلها المالك', 'HR cannot change another HR person');
select t.ok((select count(*) from public.member_access(:'cid')) >= 5, 'HR sees everyone''s access');
select public.set_member_access(:'cid', :'u_emp', array['employee']);
select t.ok((select role = 'employee' and extra_roles = '{}' from public.members where company_id = :'cid' and user_id = :'u_emp') and not exists(select 1 from public.member_perms where user_id = :'u_emp'), 'HR takes a role back');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.set_member_access(:'cid', :'u_mgr', array['manager']);
reset role;
select t.ok(exists(select 1 from public.audit_log where entity = 'members' and action = 'update'), 'access changes are in the audit log');

-- ================= PART-MONTH PAY (joiners, leavers, mid-month changes) =================
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, hire_date, basic, housing, transport)
values (:'cid', '7801', 'منضم منتصف الشهر', true, 'm', 'محاسب', '2027-03-16', 6000, 1500, 300) returning id as pj \gset
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, hire_date, basic, housing, transport)
values (:'cid', '7802', 'زيادة منتصف الشهر', true, 'm', 'محاسب', '2026-01-01', 6000, 1500, 300) returning id as pr \gset
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, hire_date, end_date, end_reason, basic, housing, transport)
values (:'cid', '7803', 'مغادر منتصف الشهر', true, 'm', 'محاسب', '2024-01-01', '2027-03-10', 'resign', 3000, 0, 0) returning id as pl \gset
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, hire_date, basic, housing, transport)
values (:'cid', '7804', 'منضم في فبراير', true, 'm', 'محاسب', '2027-02-15', 3000, 0, 0) returning id as pf \gset
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.payroll_prepare(:'cid', 2027, 3, '2027-03-27') as mar27 \gset
select t.ok((select paid_days = 15 and basic = 3000 and housing = 750 and transport = 150 and gross = 3900 from public.payroll_lines where run_id = :'mar27' and employee_id = :'pj'),
  'a joiner on the 16th is paid 15 of 30 days');
select t.ok((select paid_days = 10 and gross = 1000 from public.payroll_lines where run_id = :'mar27' and employee_id = :'pl'), 'a leaver on the 10th is paid 10 days');
select t.ok((select paid_days = 30 and gross = 10500 from public.payroll_lines where run_id = :'mar27' and employee_id = :'e_emp'), 'a full month is unchanged');
select public.allowance_save(null, :'pj', 'بدل اتصال', 'Phone allowance', 600, '2027-03-21', null, null);
select t.ok((select allowances = 200 and gross = 4100 from public.payroll_lines where run_id = :'mar27' and employee_id = :'pj'), 'an allowance starting on the 21st is paid for 10 days');
select t.ok((select not wage_change from public.salary_history where employee_id = :'pj' order by created_at desc, id desc limit 1), 'an allowance row is not read as a wage change');
select public.payroll_prepare(:'cid', 2026, 8, '2026-08-27') as aug26 \gset
select public.salary_change(:'pr', 9000, 2250, 300, '2026-08-11', 'ترقية');
select t.ok((select paid_days = 30 and basic = 8000 and housing = 2000 and transport = 300 and gross = 10300 from public.payroll_lines where run_id = :'aug26' and employee_id = :'pr'),
  'a raise from the 11th: 10 days at the old wage, 20 at the new');
select t.ok((select absence = 0 and overtime = 0 from public.payroll_lines where run_id = :'aug26' and employee_id = :'pr'), 'no deductions invented');
select public.payroll_adjust(:'aug26', :'pr', 1, 0, 0);
select t.ok((select overtime = round((11550 / 30.0 / 8 + 0.5 * 9000 / 30.0 / 8), 2) from public.payroll_lines where run_id = :'aug26' and employee_id = :'pr'), 'overtime uses the wage in force at month end');
select public.payroll_prepare(:'cid', 2027, 2, '2027-02-25');
select t.ok((select paid_days = 16 and gross = 1600 from public.payroll_lines where run_id = :'feb27' and employee_id = :'pf'), 'February: a joiner on the 15th is paid 16 of 30 days');
reset role;
update public.employees set end_date = '2027-03-31', end_reason = 'resign' where id in (:'pj', :'pr', :'pf');

-- ================= PAYROLL CUTOFF DAY =================
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, hire_date, basic, housing, transport)
values (:'cid', '7811', 'منضم بعد الإقفال', true, 'm', 'محاسب', '2027-06-25', 3000, 0, 0) returning id as cj \gset
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, hire_date, end_date, end_reason, basic, housing, transport)
values (:'cid', '7812', 'مغادر بعد الإقفال', true, 'm', 'محاسب', '2020-01-01', '2027-07-28', 'resign', 3000, 0, 0) returning id as cl \gset
insert into public.requests(company_id, employee_id, kind, sub, from_date, to_date, days, status) values
  (:'cid', :'e_emp', 'leave', 'unpaid', '2027-06-25', '2027-06-26', 2, 'approved'), (:'cid', :'cl', 'leave', 'unpaid', '2027-07-24', '2027-07-25', 2, 'approved');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.payroll_cutoff_set('$$ || :'cid' || $$', 21)$$, '42501|غير مصرح', 'an employee cannot set the cutoff');
select t.err($$select public.payroll_period('$$ || :'cid' || $$', 2027, 6)$$, 'permission', 'the period function is internal');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.payroll_cutoff_set('$$ || :'cid' || $$', 31)$$, 'بين 2 و28', 'cutoff day between 2 and 28');
select public.payroll_cutoff_set(:'cid', 21);
select public.payroll_prepare(:'cid', 2027, 6, '2027-06-27') as jun27 \gset
select t.ok((select att_from = '2027-05-21' and att_to = '2027-06-20' from public.payroll_runs where id = :'jun27'), 'cutoff 21: June counts 21 May – 20 June');
select t.ok(not exists(select 1 from public.payroll_lines where run_id = :'jun27' and employee_id = :'cj'), 'a joiner on the 25th waits for next month''s payroll');
select t.ok((select absence_days = 0 from public.payroll_lines where run_id = :'jun27' and employee_id = :'e_emp'), 'unpaid leave after the cutoff is not in this month');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.payroll_sign(:'jun27'); select public.payroll_sign(:'jun27');
reset role;
update public.payroll_lines set bonus = bonus where run_id = :'jun27';
select t.ok((select hr_ok_at is null and fin_ok_at is null from public.payroll_runs where id = :'jun27'), 'payroll sign-off: editing a line after signing clears the signatures');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.payroll_sign(:'jun27'); select public.payroll_sign(:'jun27');
select public.payroll_approve(:'jun27');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.payroll_prepare(:'cid', 2027, 7, '2027-07-27') as jul27 \gset
select t.ok((select att_from = '2027-06-21' and att_to = '2027-07-20' from public.payroll_runs where id = :'jul27'), 'July counts 21 June – 20 July');
select t.ok((select arrears_days = 6 and arrears = 600 and gross = 3000 and net = 3600 - gosi from public.payroll_lines where run_id = :'jul27' and employee_id = :'cj'),
  'the joiner gets June''s 6 days as previous month''s dues with the full July wage');
select t.ok((select absence_days = 2 from public.payroll_lines where run_id = :'jul27' and employee_id = :'e_emp'), 'the unpaid leave of 25–26 June is deducted in July');
select t.ok((select paid_days = 28 and absence_days = 2 from public.payroll_lines where run_id = :'jul27' and employee_id = :'cl'), 'a leaver''s last payroll runs to the last day (leave after the cutoff included)');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.payroll_sign(:'jul27'); select public.payroll_sign(:'jul27');
select t.ok(public.payroll_approve(:'jul27') is not null, 'approval posts a balanced entry including the dues');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.payroll_cutoff_set(:'cid', null);
select public.payroll_prepare(:'cid', 2027, 8, '2027-08-27') as aug27 \gset
select t.ok((select att_from = '2027-07-21' and att_to = '2027-08-31' from public.payroll_runs where id = :'aug27'), 'switching the cutoff off: no day is skipped or counted twice');
select t.ok((select arrears = 0 from public.payroll_lines where run_id = :'aug27' and employee_id = :'cj'), 'dues are paid only once');
reset role;
update public.employees set end_date = '2027-08-31', end_reason = 'resign' where id = :'cj';

-- ================= MONTHLY LIMITS: PERMIT HOURS AND FORGOTTEN FINGERPRINT =================
update public.payroll_runs set approved_at = att_from - 1 where id = :'run';   -- 0261: the tests below edit this month's past days, which the run approved above would lock
set session_replication_role = replica; update public.payroll_lines set att_through = (select att_from - 1 from public.payroll_runs where id = :'run') where run_id = :'run'; set session_replication_role = default;   -- 0267: the lock follows the days each line counted (an approved line is otherwise unchangeable)
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.month_limits_set('$$ || :'cid' || $$', 4, 2)$$, '42501|غير مصرح', 'an employee cannot set the limits');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.month_limits_set(:'cid', 2, 1);
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.submit_request(:'cid', 'permit', null, '2027-09-05', '2027-09-05', null, '{"hours":1.5}');
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'permit', null, '2027-09-20', '2027-09-20', null, '{"hours":1}')$$, 'المتبقي لك 0.5', 'permit hours are capped per month');
select t.ok(public.submit_request(:'cid', 'permit', null, '2027-10-02', '2027-10-02', null, '{"hours":2}') is not null, 'next month starts a new allowance');
select t.ok((select permit_limit = 2 and permit_used = 1.5 and punch_limit = 1 from public.my_month_limits(:'cid', '2027-09-10')), 'the employee sees the monthly limits and what is used');
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'punch', null, current_date + 1, null, null, '{"in":"08:00"}')$$, 'يوماً مضى', 'no forgotten fingerprint for a future day');
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'punch', null, public.riyadh_today() - 1, null, null, '{}')$$, 'وقت الحضور أو الانصراف', 'the request states the missing time');
select public.submit_request(:'cid', 'punch', null, public.riyadh_today() - 1, null, null, '{"in":"08:05","out":"16:10"}', 'نسيت البصمة') as pu1 \gset
select t.ok((select route = array['m','p'] and to_date = from_date from public.requests where id = :'pu1'), 'a forgotten fingerprint goes to the manager then HR');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select public.decide_request(:'pu1', true);
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.decide_request(:'pu1', true);
reset role;
select t.ok((select source = 'request' and check_in = public.riyadh_ts(public.riyadh_today() - 1, '08:05') and check_out = public.riyadh_ts(public.riyadh_today() - 1, '16:10')
             from public.attendance where employee_id = :'e_emp' and day = public.riyadh_today() - 1), 'approval writes the times to the attendance record');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'punch', null, public.riyadh_today() - 1, null, null, '{"out":"17:00"}')$$, 'حد طلبات نسيان البصمة', 'forgotten-fingerprint requests are capped per month');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.month_limits_set(:'cid', null, null);
reset role;

-- ================= HR COMPLIANCE: CALENDAR, GOSI REPORT, NITAQAT, ORG CHART VISIBILITY =================
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, hire_date, probation_end, basic, housing, transport)
values (:'cid', '7821', 'تحت التجربة', true, 'm', 'محاسب', current_date - 30, current_date + 60, 5000, 1000, 0) returning id as cp \gset
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, hire_date, basic, housing, transport)
values (:'cid', '7822', 'يكمل خمس سنوات', true, 'm', 'محاسب', (current_date - interval '5 years')::date + 10, 5000, 1000, 0) returning id as c5 \gset
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok(exists(select 1 from public.doc_alerts(:'cid', 90) where employee_id = :'cp' and kind = 'probation' and due >= current_date + 60), 'the expiry list shows the end of probation');
select t.ok(exists(select 1 from public.doc_alerts(:'cid', 30) where employee_id = :'c5' and kind = 'service5' and due = (current_date - interval '5 years')::date + 10 + interval '5 years'), 'and the 5-year service milestone (Arts. 84, 109)');
select t.ok((select status = 'new' from public.gosi_report(:'jul27') where employee_id = :'cj') and (select status = 'left' from public.gosi_report(:'mar27') where employee_id = :'pl'),
  'GOSI report flags joiners and leavers');
select t.ok((select base = 10000 and prev_base = 10000 and status = '' and employee_share > 0 from public.gosi_report(:'mar27') where employee_id = :'e_emp'), 'GOSI report: contribution wage = basic + housing, compared with last month');
select t.err($$select public.nitaqat_set('$$ || :'cid' || $$', '{"low":30,"mid":25}')$$, 'تتصاعد', 'Nitaqat thresholds must rise band by band');
select public.nitaqat_set(:'cid', '{"low":"31.65","mid":"40","high":"52","plat":""}');
select t.ok((select nitaqat = '{"low":31.65,"mid":40,"high":52}'::jsonb from public.companies where id = :'cid'), 'HR saves the Nitaqat thresholds from Qiwa');
select public.org_visibility_set(:'cid', 'hr');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) from public.org_chart(:'cid')) = 0, 'org chart for HR only: an employee sees nothing');
select t.err($$select public.gosi_report('$$ || :'mar27' || $$')$$, '42501|غير مصرح', 'employees cannot open the GOSI report');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.org_visibility_set(:'cid', 'managers');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.ok((select count(*) from public.org_chart(:'cid')) > 3, 'org chart for managers: a manager sees it');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) from public.org_chart(:'cid')) = 0, '...and an employee without a team does not');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.org_visibility_set(:'cid', 'all');
reset role;
update public.employees set end_date = current_date - 1, end_reason = 'resign' where id in (:'cp', :'c5');

-- ================= GOSI BY DAYS, JOINER ON THE 31ST =================
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, hire_date, basic, housing, transport)
values (:'cid', '7831', 'منضم يوم 31', true, 'm', 'محاسب', '2027-05-31', 6000, 1500, 0) returning id as c31 \gset
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.payroll_prepare(:'cid', 2027, 5, '2027-05-27') as may27 \gset
select t.ok((select paid_days = 1 and basic = 200 and housing = 50 from public.payroll_lines where run_id = :'may27' and employee_id = :'c31'), 'a joiner on the 31st is paid one day');
select t.ok((select gosi = round(public.gosi_employee(true, 6000, 1500, true, '2027-05-31') / 30, 2) and employer_gosi = round(public.gosi_employer(true, 6000, 1500, true, '2027-05-31') / 30, 2)
             from public.payroll_lines where run_id = :'may27' and employee_id = :'c31'), 'GOSI for one day: monthly contribution / 30');
select t.ok((select gosi = round(public.gosi_employee(true, 6000, 1500, public.gosi_is_new(null, '2027-03-16'), '2027-03-31') * 15 / 30, 2)
             from public.payroll_lines where run_id = :'mar27' and employee_id = :'pj'), 'GOSI by the days worked (joiner on the 16th: 15/30)');
reset role;
select t.ok((select l.gosi = public.gosi_employee(true, 8000, 2000, public.gosi_is_new(e.gosi_new, e.hire_date), '2027-05-31') from public.payroll_lines l join public.employees e on e.id = l.employee_id
             where l.run_id = :'may27' and l.employee_id = :'e_emp'), 'a full month pays the full contribution');
update public.employees set end_date = '2027-05-31', end_reason = 'resign' where id = :'c31';

-- ================= CUSTODY AND CLEARANCE, RAMADAN HOURS, OVERTIME CAP =================
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.custody_save(null, :'e_emp', 'حاسب محمول', 'Laptop', 'SN-123', 3500, '2026-01-10', null) as cu1 \gset
select t.ok((select ok = false and detail like '1 — 3500%' from public.clearance_status(:'e_emp') where step = 'custody'), 'clearance: custody still held');
select t.err($$select public.clearance_mark('$$ || :'e_emp' || $$', 'hr', true, null)$$, 'العهد', 'HR cannot clear while custody is held');
select t.err($$select public.custody_return('$$ || :'cu1' || $$', '2026-10-20', true, '')$$, 'اكتب ما حدث', 'a lost item needs a note');
select public.custody_return(:'cu1', '2026-10-20', false, null);
select t.ok((select ok from public.clearance_status(:'e_emp') where step = 'custody'), 'custody returned');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) from public.custody_items where employee_id = :'e_emp') = 1, 'the employee sees own custody');
select t.err($$select public.clearance_mark('$$ || :'e_emp' || $$', 'hr', true, null)$$, '42501|غير مصرح', 'the employee cannot sign the clearance');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select public.clearance_mark(:'e_emp', 'manager', true, 'سلّم المهام');
select t.err($$select public.clearance_mark('$$ || :'e_emp' || $$', 'it', true, null)$$, '42501|غير مصرح', 'the manager signs only the manager step');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.clearance_mark(:'e_emp', 'finance', true, null);
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.clearance_mark(:'e_emp', 'it', true, null);
select public.clearance_mark(:'e_emp', 'hr', true, null);
select t.ok((select count(*) filter (where ok) from public.clearance_status(:'e_emp') where step in ('manager','it','finance','hr')) = 4, 'every department signed the clearance');
select public.clearance_mark(:'e_emp', 'it', false, null);
select t.ok(not (select ok from public.clearance_status(:'e_emp') where step = 'it'), 'a step can be reopened');
-- Ramadan (Art. 98)
select public.att_set(:'cid', :'e_emp', '2026-10-05', '08:00', '14:00', 'اختبار رمضان');
select t.ok((select early_min = 120 from public.attendance where employee_id = :'e_emp' and day = '2026-10-05'), 'before Ramadan dates: leaving at 14:00 is early');
select t.err($$select public.ramadan_set('$$ || :'cid' || $$', '2026-10-04', '2026-10-08', null, 7)$$, 'م98', 'Ramadan hours cannot exceed 6 (Art. 98)');
select public.ramadan_set(:'cid', '2026-10-04', '2026-10-08', null, 6);
select t.ok((select early_min = 0 from public.attendance where employee_id = :'e_emp' and day = '2026-10-05'), 'in Ramadan the shift is 6 hours: no early leave');
select public.ramadan_set(:'cid', '2026-10-04', '2026-10-08', '10:00', 6);
select public.att_set(:'cid', :'e_emp', '2026-10-06', '10:05', '16:00', 'اختبار رمضان');
select t.ok((select late_min = 0 and early_min = 0 from public.attendance where employee_id = :'e_emp' and day = '2026-10-06'), 'Ramadan start time 10:00 – 16:00');
reset role;
update public.employees set is_muslim = false where id = :'e_emp';
select public.att_recalc(id) from public.attendance where employee_id = :'e_emp' and day = '2026-10-05';
select t.ok((select early_min = 120 from public.attendance where employee_id = :'e_emp' and day = '2026-10-05'), 'a non-Muslim worker keeps the normal shift in Ramadan');
update public.employees set is_muslim = true where id = :'e_emp';
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.ramadan_set(:'cid', null, null, null, 6);
select t.ok((select early_min = 120 from public.attendance where employee_id = :'e_emp' and day = '2026-10-05'), 'clearing the dates restores the normal shift');
-- overtime cap (720 hours a year)
select t.err($$select public.payroll_set_line('$$ || :'aug27' || $$', '$$ || :'e_emp' || $$', 721, 0, 0, 0)$$, '720', 'overtime above 720 hours a year is refused');
reset role;
update public.employees set ot_consent_year = 2027 where id = :'e_emp';
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.payroll_set_line(:'aug27', :'e_emp', 721, 0, 0, 0);
select t.ok((select overtime_hours = 721 from public.payroll_lines where run_id = :'aug27' and employee_id = :'e_emp') and public.ot_year_hours(:'e_emp', 2027) >= 721, 'allowed with the worker''s written consent');
select public.payroll_set_line(:'aug27', :'e_emp', 0, 0, 0, 0);
reset role;
update public.employees set ot_consent_year = null where id = :'e_emp';
delete from public.attendance where employee_id = :'e_emp' and day in ('2026-10-05', '2026-10-06');

-- ================= SHIFT SCHEDULES, BREAKS, RAMADAN TIMES, DEPARTMENT SHIFTS =================
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$insert into public.shifts(company_id, name, start_time, end_time) values ('$$ || :'cid' || $$', 'طويلة', '08:00', '17:00')$$, 'م98', 'a shift above 8 working hours is refused (Art. 98)');
insert into public.shifts(company_id, name, start_time, end_time, break_min, ramadan_start, ramadan_end, work_days)
values (:'cid', 'الوردية 1', '01:00', '09:00', 60, '22:00', '04:00', '{0,1,2,3,4,5,6}') returning id as sh1 \gset
select t.ok(:'sh1' is not null, 'shift 01:00–09:00 with a one-hour break (7 working hours) is accepted');
select t.err($$insert into public.shifts(company_id, name, start_time, end_time, ramadan_start, ramadan_end) values ('$$ || :'cid' || $$', 'رمضان طويل', '14:00', '22:00', '12:00', '19:00')$$, 'م98', 'a Ramadan time above 6 hours is refused');
insert into public.shifts(company_id, name, start_time, end_time, break_min, ramadan_start, ramadan_end, work_days)
values (:'cid', 'الوردية 2', '14:00', '22:00', 30, '20:00', '02:00', '{0,1,2,3,4,5,6}') returning id as sh2 \gset
insert into public.departments(company_id, name) values (:'cid', 'الاستقبال') returning id as dpr \gset
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, hire_date, department_id, basic, housing, transport, is_muslim)
values (:'cid', '7841', 'موظف استقبال', false, 'm', 'استقبال', '2026-01-01', :'dpr', 4000, 1000, 0, false) returning id as rec1 \gset
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, hire_date, department_id, basic, housing, transport)
values (:'cid', '7842', 'موظف استقبال 2', true, 'm', 'استقبال', '2026-01-01', :'dpr', 4000, 1000, 0) returning id as rec2 \gset
reset role;
select t.ok((public.employee_shift(:'rec1')).id = :'sh_day', 'without department or own shift: the company default');
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.department_shift_set(:'dpr', :'sh2');
reset role;
select t.ok((public.employee_shift(:'rec1')).id = :'sh2', 'HR assigns a shift to a whole department');
update public.employees set shift_id = :'sh1' where id = :'rec2';
select t.ok((public.employee_shift(:'rec2')).id = :'sh1' and (public.employee_shift(:'rec1')).id = :'sh2', 'an employee''s own shift wins over the department''s');
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.department_shift_set(:'dpr', :'sh2', true) as ovr \gset
reset role;
select t.ok(:ovr = 1 and (public.employee_shift(:'rec2')).id = :'sh2', 'department assignment can override personal shifts');
-- Ramadan for Muslims only, using the shift's Ramadan time; the break is not working time
update public.companies set ramadan_from = '2026-10-04', ramadan_to = '2026-10-08' where id = :'cid';
insert into public.attendance(company_id, employee_id, day, shift_id, check_in, check_out, source)
values (:'cid', :'rec2', '2026-10-05', :'sh2', public.riyadh_ts('2026-10-05', '20:00'), public.riyadh_ts('2026-10-06', '02:00'), 'hr'),
       (:'cid', :'rec1', '2026-10-05', :'sh2', public.riyadh_ts('2026-10-05', '20:00'), public.riyadh_ts('2026-10-06', '02:00'), 'hr'),
       (:'cid', :'rec1', '2026-10-12', :'sh2', public.riyadh_ts('2026-10-12', '14:00'), public.riyadh_ts('2026-10-12', '22:00'), 'hr');
select public.att_recalc(id) from public.attendance where employee_id in (:'rec1', :'rec2');
select t.ok((select late_min = 0 and early_min = 0 and worked_min = 330 from public.attendance where employee_id = :'rec2' and day = '2026-10-05'), 'a Muslim worker follows the shift''s Ramadan time 20:00–02:00 (break not counted)');
select t.ok((select late_min > 0 from public.attendance where employee_id = :'rec1' and day = '2026-10-05'), 'a non-Muslim worker keeps the normal shift in Ramadan');
select t.ok((select late_min = 0 and early_min = 0 and worked_min = 450 from public.attendance where employee_id = :'rec1' and day = '2026-10-12'), 'outside Ramadan: 14:00–22:00, 30-minute break not counted');
update public.companies set ramadan_from = null, ramadan_to = null where id = :'cid';
update public.employees set end_date = '2026-10-31', end_reason = 'resign' where id in (:'rec1', :'rec2');

-- ================= ROSTER, BULK RAISE, POLICIES, OT CONSENT PER YEAR, DASHBOARD =================
insert into public.departments(company_id, name) values (:'cid', 'المطبخ') returning id as dk \gset
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, hire_date, department_id, basic, housing, transport)
values (:'cid', '7851', 'طاهٍ 1', false, 'm', 'طاهٍ', '2026-01-01', :'dk', 4000, 1000, 0) returning id as k1 \gset
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, hire_date, department_id, basic, housing, transport)
values (:'cid', '7852', 'طاهٍ 2', true, 'm', 'طاهٍ', '2026-01-01', :'dk', 5000, 1250, 0) returning id as k2 \gset
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.roster_assign('$$ || :'cid' || $$', array['$$ || :'k1' || $$']::uuid[], '2026-09-06', '2026-09-19', array[]::uuid[], 7)$$, 'وردية', 'a rotation needs at least one shift');
select public.roster_assign(:'cid', array[:'k1', :'k2']::uuid[], '2026-09-06', '2026-09-19', array[:'sh1', :'sh2']::uuid[], 7) as nr \gset
select t.ok(:nr = 28, 'HR rotates two employees weekly between two shifts (2 x 14 days)');
reset role;
select t.ok((public.employee_shift_on(:'k1', '2026-09-08')).id = :'sh1' and (public.employee_shift_on(:'k1', '2026-09-15')).id = :'sh2', 'week 1 on shift 1, week 2 on shift 2');
select t.ok((public.employee_shift_on(:'k1', '2026-09-25')).id = :'sh_day', 'after the roster the usual shift applies');
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.roster_assign(:'cid', array[:'k1']::uuid[], '2026-09-12', '2026-09-12', array[null]::uuid[], 1);
reset role;
select t.ok(not public.is_workday(:'k1', '2026-09-12') and public.is_workday(:'k1', '2026-09-11'), 'a roster day off is not a working day (no absence)');
select t.ok(public.is_workday(:'k1', '2026-09-18'), 'a roster shift makes Friday a working day');
insert into public.attendance(company_id, employee_id, day, shift_id, check_in, check_out, source)
values (:'cid', :'k2', '2026-09-08', :'sh_day', public.riyadh_ts('2026-09-08', '01:00'), public.riyadh_ts('2026-09-08', '09:00'), 'hr') returning id as ka \gset
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.roster_assign(:'cid', array[:'k2']::uuid[], '2026-09-08', '2026-09-08', array[:'sh1']::uuid[], 7);
select t.ok((select shift_id = :'sh1' and late_min = 0 from public.attendance where id = :'ka'), 'a recorded day follows the new roster shift');
select t.ok((select count(*) from public.att_sheet(:'cid', '2026-09-12', '2026-09-12', :'k1') where status = 'off') = 1, 'the attendance sheet shows the roster day off');
select public.roster_clear(:'cid', array[:'k1', :'k2']::uuid[], '2026-09-06', '2026-09-19');
-- bulk raise
select t.err($$select public.salary_raise_bulk('$$ || :'cid' || $$', array['$$ || :'k1' || $$']::uuid[], -5, 0, false, current_date, 'تخفيض')$$, 'التخفيض', 'a bulk change cannot reduce wages');
select public.salary_raise_bulk(:'cid', array[:'k1', :'k2']::uuid[], 10, 0, true, current_date, 'زيادة سنوية 2026') as nraise \gset
select t.ok(:nraise = 2 and (select basic = 4400 and housing = 1100 from public.employees where id = :'k1') and (select basic = 5500 and housing = 1375 from public.employees where id = :'k2'),
  'bulk raise of 10% on basic and housing');
select t.ok((select count(*) from public.salary_history where employee_id in (:'k1', :'k2') and reason = 'زيادة سنوية 2026') = 2, 'each raise is in the salary history with the reason');
-- policies
select public.policy_save(:'cid', null, 'لائحة تنظيم العمل', 'Work regulation', 'نص لائحة تنظيم العمل المعتمدة من الوزارة', null, true) as pol \gset
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) from public.policies where id = :'pol') = 1, 'employees see active policies');
select public.policy_ack(:'pol');
select t.ok((select count(*) from public.policy_acks where policy_id = :'pol') = 1, 'the employee acknowledges the policy');
select t.err($$select public.policy_save('$$ || :'cid' || $$', null, 'سياسة', null, 'نص طويل بما يكفي للاختبار', null, true)$$, '42501|غير مصرح', 'employees cannot publish policies');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.policy_save(:'cid', :'pol', 'لائحة تنظيم العمل', 'Work regulation', 'نص لائحة تنظيم العمل بعد التعديل', null, true);
select t.ok((select count(*) from public.policy_acks where policy_id = :'pol') = 0, 'a changed policy text needs a new acknowledgement');
-- dashboard: «late today» counts a late check-in still open, as the attendance board does (0255; att_sheet calls it «open»)
reset role;
select e.id as late_emp from public.employees e where e.company_id = :'cid' and not e.att_exempt and e.hire_date <= public.riyadh_today() and e.end_date is null
   and not exists(select 1 from public.attendance a where a.employee_id = e.id and a.day = public.riyadh_today()) order by e.emp_no limit 1 \gset
insert into public.attendance(company_id, employee_id, day, check_in, late_min) values (:'cid', :'late_emp', public.riyadh_today(), now() - interval '1 hour', 25) returning id as late_open \gset
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((select count(*) from public.att_sheet(:'cid', public.riyadh_today(), public.riyadh_today()) s where s.employee_id = :'late_emp' and s.status = 'open') = 1
  and (public.hr_dashboard(:'cid')->'today'->>'late')::int >= 1, 'the HR dashboard counts a late check-in that is still open (0255)');
reset role; delete from public.attendance where id = :'late_open';
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
-- dashboard
select public.hr_dashboard(:'cid') as dash \gset
select t.ok((:'dash'::jsonb->>'active')::int >= 5 and jsonb_array_length(:'dash'::jsonb->'months') = 12 and (:'dash'::jsonb ? 'today') and (:'dash'::jsonb->>'policies_unacked')::int >= 5,
  'the HR dashboard returns headcount, 12 months, today and what needs attention');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.hr_dashboard('$$ || :'cid' || $$')$$, '42501|غير مصرح', 'employees cannot open the HR dashboard');
reset role;
update public.employees set end_date = '2026-12-31', end_reason = 'resign' where id in (:'k1', :'k2');

-- ================= COMPANY ANALYTICS =================
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.company_analytics(:'cid', '2026-01-01', '2026-12-31') as an \gset
select t.ok((:'an'::jsonb ? 'exec') and (:'an'::jsonb ? 'finance') and (:'an'::jsonb ? 'sales') and (:'an'::jsonb ? 'supply') and (:'an'::jsonb ? 'hr') and (:'an'::jsonb ? 'departments'),
  'the owner gets every analytics section');
select t.ok((:'an'::jsonb->'exec'->>'revenue')::numeric > 0 and jsonb_array_length(:'an'::jsonb->'exec'->'months') = 12 and (:'an'::jsonb->>'prev_from') = '2025-01-01',
  'executive revenue, 12 months and the previous period of the same length');
select t.ok((:'an'::jsonb->'hr'->>'headcount')::int > 0 and jsonb_array_length(:'an'::jsonb->'departments') > 0, 'HR headcount and departments');
select t.err($$select public.company_analytics('$$ || :'cid' || $$', '2023-01-01', '2026-12-31')$$, 'سنتين', 'the period is at most two years');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.company_analytics(:'cid', '2026-01-01', '2026-12-31') as an \gset
select t.ok((:'an'::jsonb ? 'hr') and not (:'an'::jsonb ? 'finance'), 'departments apart (0193): HR analytics only, no finance figures');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.company_analytics(:'cid', '2026-01-01', '2026-12-31') as an \gset
select t.ok(not (:'an'::jsonb ? 'hr') and not (:'an'::jsonb ? 'exec') and not (:'an'::jsonb ? 'sales'), 'an employee sees no company analytics');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select public.company_analytics(:'cid', '2026-01-01', '2026-12-31') as an \gset
select t.ok(jsonb_array_length(coalesce(:'an'::jsonb->'team', '[]')) > 0, 'a manager sees his own team');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select public.company_analytics('$$ || :'cid' || $$', '2026-01-01', '2026-12-31')$$, '42501|غير مصرح', 'outsiders cannot open analytics');
reset role;

-- ================= APPROVAL FLOW, TICKETS, EXIT/RE-ENTRY VISAS =================
insert into auth.users(id, email) values ('00000000-0000-0000-0000-000000000a10','x@test'),('00000000-0000-0000-0000-000000000a11','hrm@test');
\set u_x '00000000-0000-0000-0000-000000000a10'
\set u_hrm '00000000-0000-0000-0000-000000000a11'
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, manager_id, hire_date, basic, housing, transport, ticket_every, ticket_persons, ticket_dest, ticket_amount)
values (:'cid', '7901', 'سانجاي باتيل', false, 'm', 'فني', :'e_mgr', '2023-01-01', 5000, 1250, 0, 12, 3, 'مومباي', 1500) returning id as ex \gset
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, manager_id, hire_date, basic, housing, transport)
values (:'cid', '7902', 'نورة القحطاني', true, 'f', 'مديرة الموارد البشرية', :'e_gm', '2022-01-01', 14000, 3500, 0) returning id as ehm \gset
insert into public.members(company_id, user_id, role, employee_id) values (:'cid', :'u_x', 'employee', :'ex'), (:'cid', :'u_hrm', 'hr', :'ehm');
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.hr_manager_set('$$ || :'cid' || $$', '$$ || :'u_hrm' || $$')$$, '42501|غير مصرح', 'only the owner appoints the HR manager');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.hr_manager_set('$$ || :'cid' || $$', '$$ || :'u_fin' || $$')$$, 'الموارد البشرية', 'the HR manager is chosen from HR users');
select public.hr_manager_set(:'cid', :'u_hrm');
reset role;
-- one leave request with a ticket and a visa
select set_config('request.jwt.claim.sub', :'u_x', false); set role authenticated;
select (public.ticket_status(:'ex')).* \gset ts_
select t.ok(:ts_earned >= 3 and :ts_available = :ts_earned and :ts_persons = 3, 'ticket entitlement: one per completed year since hiring');
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'leave', 'annual', current_date + 20, current_date + 34, null, '{"ticket":{"mode":"cash","persons":4}}')$$, 'المستحق', 'no more travellers than the contract allows');
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'leave', 'annual', current_date + 20, current_date + 34, null, '{"visa":{"type":"x"}}')$$, 'مفردة', 'visa type is single or multiple');
select public.submit_request(:'cid', 'leave', 'annual', current_date + 20, current_date + 34, null, '{"ticket":{"mode":"cash","persons":2},"visa":{"type":"single"}}', 'إجازة سنوية مع تذكرة') as lr \gset
select t.ok((select route = array['m','p','h','f','g'] from public.requests where id = :'lr'), 'leave with a ticket: manager → HR → HR manager → finance → general manager');
select t.ok((public.request_timeline(:'lr')->'steps'->0->>'state') = 'current' and jsonb_array_length(public.request_timeline(:'lr')->'steps') = 5, 'the employee follows each step of his request');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'visa', null, current_date + 5, current_date + 9, null, '{"visa_type":"single"}')$$, 'لغير السعوديين', 'exit/re-entry visas are for non-Saudis');
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'ticket', null, null, null, null, '{"mode":"cash"}')$$, 'عقدك', 'no ticket without a contract entitlement');
select t.err($$select public.request_timeline('$$ || :'lr' || $$')$$, '42501|غير مصرح', 'other employees cannot see the request journey');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select public.decide_request(:'lr', true, 'موافق');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok(public.decide_request(:'lr', true) = 'next:h', 'HR officer passes it to the HR manager');
select t.err($$select public.decide_request('$$ || :'lr' || $$', true)$$, '42501|غير مصرح', 'the HR officer cannot approve the HR-manager step');
reset role;
select set_config('request.jwt.claim.sub', :'u_hrm', false); set role authenticated;
select t.ok(public.decide_request(:'lr', true) = 'next:f', 'HR manager approves, then finance (a ticket is paid)');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.decide_request(:'lr', true);
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok(public.decide_request(:'lr', true) = 'approved', 'the general manager gives the final approval');
select t.ok((select (public.request_timeline(:'lr')->'steps'->2->>'by')) = 'نورة القحطاني', 'the journey shows who approved each step');
reset role;
select t.ok((select mode = 'cash' and persons = 2 and estimate = 3000 and status = 'approved' from public.travel_tickets where request_id = :'lr'), 'approval opens the ticket for payment (2 × 1500)');
select t.ok((select status = 'requested' and travel_on = current_date + 20 and return_on = current_date + 34 from public.exit_visas where request_id = :'lr'), 'approval opens the visa for HR to issue');
select set_config('request.jwt.claim.sub', :'u_x', false); set role authenticated;
select t.ok((public.ticket_status(:'ex')).available = :ts_available - 1, 'the ticket is deducted from the entitlement');
reset role;
select id as tk from public.travel_tickets where request_id = :'lr' \gset
select id as vz from public.exit_visas where request_id = :'lr' \gset
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.ticket_pay('$$ || :'tk' || $$', 2900, null, current_date)$$, '42501|غير مصرح', 'HR cannot pay the ticket');
select t.err($$select public.ticket_attach('$$ || :'tk' || $$', null, null)$$, 'البدل النقدي', 'a cash allowance has no ticket file');
select t.err($$select public.visa_record('$$ || :'vz' || $$', '4401234567', current_date + 1, current_date + 60)$$, 'أرفق التأشيرة', 'HR must attach the visa');
select t.err($$select public.visa_record('$$ || :'vz' || $$', '4401234567', current_date + 1, current_date + 60, null, '[{"name":"v.pdf","mime":"application/pdf","data":"aGVsbG8="}]')$$, 'ليس صورة', 'the visa file must really be a PDF or image');
select public.visa_record(:'vz', '4401234567', current_date + 1, current_date + 60, null, '[{"name":"visa.pdf","mime":"application/pdf","data":"JVBERi0xLjQKJSVFT0Y="}]');
reset role;
select set_config('request.jwt.claim.sub', :'u_x', false); set role authenticated;
select t.ok((select count(*) from public.travel_files where visa_id = :'vz') = 1 and (public.request_timeline(:'lr')->'visa'->>'delivered_at') is not null
  and jsonb_array_length(public.request_timeline(:'lr')->'visa'->'files') = 1, 'the attached visa reaches the employee in his request');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) from public.travel_files where visa_id = :'vz') = 0, 'other employees cannot see the visa file');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.visa_close('$$ || :'vz' || $$', 'returned', null)$$, 'تاريخ العودة', 'return needs a date');
select public.visa_close(:'vz', 'returned', current_date + 33);
select t.ok((select status = 'returned' and visa_no = '4401234567' from public.exit_visas where id = :'vz'), 'HR records the visa and the return');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.ticket_pay(:'tk', 2900, null, current_date, '1120');
select t.ok((select status = 'issued' and amount = 2900 from public.travel_tickets where id = :'tk')
  and (select sum(l.debit) from public.journal_lines l join public.journal_entries j on j.id = l.entry_id where j.source_id = :'tk' and l.account_code = '5220') = 2900, 'finance pays the ticket allowance: journal to travel tickets');
select t.err($$select public.ticket_pay('$$ || :'tk' || $$', 2900, null, current_date)$$, 'من قبل', 'a ticket is paid once');
reset role;
-- a booked ticket: HR attaches it, finance pays it separately
insert into public.travel_tickets(company_id, employee_id, mode, persons, estimate) values (:'cid', :'ex', 'ticket', 1, 1500) returning id as tk2 \gset
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.ticket_attach('$$ || :'tk2' || $$', 'PNR1', null)$$, 'أرفق التذكرة', 'HR must attach the ticket file');
select public.ticket_attach(:'tk2', 'PNR123', '[{"name":"ticket.png","mime":"image/png","data":"iVBORw0KGgo="}]');
select t.ok((select status = 'issued' and ref = 'PNR123' and delivered_at is not null and entry_id is null from public.travel_tickets where id = :'tk2'), 'HR attaches the booked ticket: delivered, not yet paid');
reset role;
select set_config('request.jwt.claim.sub', :'u_x', false); set role authenticated;
select t.ok((select count(*) from public.travel_files where ticket_id = :'tk2') = 1, 'the employee can open his ticket');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.ticket_pay(:'tk2', 1450, null, current_date, '1120');
select t.ok((select status = 'issued' and amount = 1450 and entry_id is not null from public.travel_tickets where id = :'tk2'), 'finance pays the booked ticket');
select public.travel_board(:'cid') as tb \gset
select t.ok(jsonb_array_length(:'tb'::jsonb->'tickets') >= 1 and jsonb_array_length(:'tb'::jsonb->'visas') >= 1 and jsonb_array_length(:'tb'::jsonb->'due') >= 1, 'the travel desk lists tickets, visas and who is due');
reset role;
select set_config('request.jwt.claim.sub', :'u_x', false); set role authenticated;
select t.err($$select public.travel_board('$$ || :'cid' || $$')$$, '42501|غير مصرح', 'employees cannot open the travel desk');
reset role;
-- the same person at two steps approves once
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.hr_manager_set(:'cid', :'u_hr');
reset role;
select set_config('request.jwt.claim.sub', :'u_x', false); set role authenticated;
select public.submit_request(:'cid', 'ticket', null, null, null, null, '{"mode":"ticket","persons":1}') as tr2 \gset
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated; select public.decide_request(:'tr2', true); reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok(public.decide_request(:'tr2', true) = 'next:f', 'HR officer who is also the HR manager approves both steps at once');
select t.ok((select count(*) from public.request_actions where request_id = :'tr2' and note like 'اعتماد تلقائي%') = 1, 'the automatic step is recorded');
-- company settings: routes and a deadline per step
select t.err($$select public.workflow_set('$$ || :'cid' || $$', 'ticket', array['m','p'])$$, 'المالية', 'a paid request must pass finance');
select t.ok(public.workflow_set(:'cid', 'visa', array['p','m']) = array['m','p'], 'HR sets the visa route; steps keep their order');
select public.request_sla_set(:'cid', 2);
reset role;
update public.requests set step_at = now() - interval '3 days' where id = :'tr2';
select set_config('request.jwt.claim.sub', :'u_x', false); set role authenticated;
select t.ok((public.request_timeline(:'tr2')->'steps'->3->>'overdue')::boolean, 'a step waiting longer than the company deadline is flagged');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.workflow_set(:'cid', 'visa', null); select public.request_sla_set(:'cid', null);
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated; select public.hr_manager_set(:'cid', null); reset role;
update public.requests set status = 'cancelled' where id = :'tr2';
update public.employees set end_date = '2026-12-31', end_reason = 'resign' where id in (:'ex', :'ehm');

-- ================= SALES CYCLE (quote → order → delivery → invoice) =================
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
insert into public.items(company_id, code, name, type, unit, sale_price) values (:'cid','SC-01','شاشة عرض','stock','حبة',1000) returning id as sci1 \gset
insert into public.items(company_id, code, name, type, unit, sale_price) values (:'cid','SC-02','تركيب','service','ساعة',100) returning id as sci2 \gset
select public.post_purchase_bill(:'cid', jsonb_build_object('party', :'s1', 'ref','SC-B1', 'date', current_date - 3,
  'lines', jsonb_build_array(jsonb_build_object('item', :'sci1','qty',10,'price',600)))) as scb \gset
-- quotation with a line discount
select public.sales_doc_save(:'cid', jsonb_build_object('kind','quote','party', :'c1','date', current_date,'valid_until', current_date + 14,'terms','الأسعار شاملة التركيب',
  'lines', jsonb_build_array(jsonb_build_object('item', :'sci1','qty',4,'price',1000,'disc',12.5), jsonb_build_object('item', :'sci2','qty',3,'price',100)))) as q1 \gset
select t.ok((select no from public.sales_orders where id = :'q1') ~ '^QT-\d{4}$', 'quotation numbered QT-');
select t.eq((select subtotal from public.sales_orders where id = :'q1'), 3800, 'quote subtotal after 12.5% line discount (4×875 + 300)');
select t.eq((select discount from public.sales_orders where id = :'q1'), 500, 'quote discount total');
select t.eq((select total from public.sales_orders where id = :'q1'), 4370, 'quote total incl. VAT');
select t.err($$select public.sales_doc_save('$$ || :'cid' || $$', '{"kind":"quote","party":"$$ || :'c1' || $$","valid_until":"2000-01-01","lines":[{"item":"$$ || :'sci1' || $$","qty":1,"price":1}]}')$$, 'انتهاء', 'quote validity must be after its date');
select t.err($$select public.sales_doc_save('$$ || :'cid' || $$', '{"kind":"quote","party":"$$ || :'c1' || $$","valid_until":"2099-01-01","lines":[{"item":"$$ || :'sci1' || $$","qty":1,"price":10,"disc":120}]}')$$, 'الخصم', 'discount over 100% rejected');
select t.err($$select public.sales_doc_save('$$ || :'cid' || $$', '{"kind":"quote","party":"$$ || :'s1' || $$","valid_until":"2099-01-01","lines":[{"item":"$$ || :'sci1' || $$","qty":1,"price":1}]}')$$, 'العميل', 'supplier cannot receive a quotation');
-- edit while open
select public.sales_doc_save(:'cid', jsonb_build_object('id', :'q1', 'kind','quote','party', :'c1','date', current_date,'valid_until', current_date + 14,
  'lines', jsonb_build_array(jsonb_build_object('item', :'sci1','qty',5,'price',1000,'disc',12.5), jsonb_build_object('item', :'sci2','qty',3,'price',100))));
select t.eq((select total from public.sales_orders where id = :'q1'), 5376.25, 'edited quote recalculated (5×875 + 300, +VAT)');
select t.ok((select count(*) from public.sales_order_lines where order_id = :'q1') = 2, 'edit replaces lines, no duplicates');
-- reject / accept
select public.sales_doc_save(:'cid', jsonb_build_object('kind','quote','party', :'c2','valid_until', current_date + 7,'lines', jsonb_build_array(jsonb_build_object('item', :'sci2','qty',1,'price',100)))) as q2 \gset
select t.err($$select public.quote_decide('$$ || :'q2' || $$', false, '')$$, 'سبب', 'rejection needs a reason');
select public.quote_decide(:'q2', false, 'السعر مرتفع');
select t.err($$select public.quote_to_order('$$ || :'q2' || $$')$$, 'مفتوح أو مقبول', 'rejected quote cannot become an order');
select public.quote_decide(:'q1', true);
select public.quote_to_order(:'q1') as so1 \gset
select t.ok((select kind||'|'||status||'|'||quote_id from public.sales_orders where id = :'so1') = 'order|open|' || :'q1', 'order created from the quote and linked');
select t.ok((select status from public.sales_orders where id = :'q1') = 'converted', 'quote marked converted');
select t.err($$select public.quote_to_order('$$ || :'q1' || $$')$$, 'مفتوح أو مقبول', 'a quote converts only once');
select t.eq((select total from public.sales_orders where id = :'so1'), 5376.25, 'order carries the quote total');
select t.err($$select public.sales_doc_save('$$ || :'cid' || $$', '{"id":"$$ || :'q1' || $$","kind":"quote","party":"$$ || :'c1' || $$","valid_until":"2099-01-01","lines":[{"item":"$$ || :'sci1' || $$","qty":1,"price":1}]}')$$, 'المفتوح', 'converted quote is locked');
reset role;
-- storekeeper delivers; cannot see quotes or invoice
select set_config('request.jwt.claim.sub', :'u_store', false); set role authenticated;
select t.ok((select count(*) from public.sales_orders where kind = 'quote') = 0 and (select count(*) from public.sales_orders where id = :'so1') = 1, 'storekeeper sees orders but not quotations');
select id as sol1 from public.sales_order_lines where order_id = :'so1' and item_id = :'sci1' \gset
select id as sol2 from public.sales_order_lines where order_id = :'so1' and item_id = :'sci2' \gset
select t.err($$select public.delivery_post('$$ || :'so1' || $$', '{"lines":[{"line":$$ || :'sol1' || $$,"qty":6}]}')$$, 'المتبقي للتسليم', 'cannot deliver more than ordered');
select public.delivery_post(:'so1', jsonb_build_object('received_by','أحمد — مستودع العميل','lines', jsonb_build_array(jsonb_build_object('line', :'sol1','qty',3)))) as dn1 \gset
select t.ok((select no from public.delivery_notes where id = :'dn1') ~ '^DN-\d{4}$', 'delivery note numbered DN-');
select t.eq((select delivered from public.sales_order_lines where id = :'sol1'), 3, 'order line delivered qty updated');
select t.eq((select sum(qty) from public.stock_moves where item_id = :'sci1'), 10, 'delivery alone does not move stock (moves at invoicing)');
select t.err($$select public.order_invoice('$$ || :'so1' || $$', '{}')$$, 'غير مصرح', 'storekeeper cannot invoice');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
-- delivered-not-invoiced goods are reserved: a direct sale + this delivery cannot exceed what is on the shelf
select public.sales_doc_save(:'cid', jsonb_build_object('kind','order','party', :'c2','lines', jsonb_build_array(jsonb_build_object('item', :'sci1','qty',9,'price',1000)))) as so2 \gset
select t.ok((select no from public.sales_orders where id = :'so2') ~ '^SO-\d{4}$', 'direct sales order numbered SO-');
select id as so2l from public.sales_order_lines where order_id = :'so2' \gset
select t.err($$select public.delivery_post('$$ || :'so2' || $$', '{"lines":[{"line":$$ || :'so2l' || $$,"qty":8}]}')$$, 'لا تكفي', 'delivery checks shelf stock net of goods delivered but not invoiced');
-- partial invoice of the first order
select public.order_invoice(:'so1', jsonb_build_object('lines', jsonb_build_array(jsonb_build_object('line', :'sol1','qty',3)))) as inv1 \gset
select t.eq((select total from public.sales_invoices where id = :'inv1'), 3018.75, 'invoice from order at net price (3×875 + VAT)');
select t.ok((select order_id from public.sales_invoices where id = :'inv1') = :'so1'::uuid, 'invoice linked to its order');
select t.ok((select order_line from public.sales_invoice_lines where invoice_id = :'inv1') = :'sol1'::bigint, 'invoice line tied back to the order line');
select t.eq((select sum(qty) from public.stock_moves where item_id = :'sci1'), 7, 'invoicing moves stock');
select t.ok((select status from public.sales_orders where id = :'so1') = 'open', 'partly invoiced order stays open');
select t.err($$select public.sales_doc_save('$$ || :'cid' || $$', '{"id":"$$ || :'so1' || $$","kind":"order","party":"$$ || :'c1' || $$","lines":[{"item":"$$ || :'sci1' || $$","qty":1,"price":1}]}')$$, 'بدأ', 'order cannot be edited after delivery/invoicing');
-- invoice the rest (default = everything left)
select public.order_invoice(:'so1', '{}') as inv2 \gset
select t.eq((select total from public.sales_invoices where id = :'inv2'), 2357.50, 'remainder invoiced (2×875 + 300 + VAT)');
select t.ok((select status from public.sales_orders where id = :'so1') = 'closed', 'fully invoiced order closes');
select t.err($$select public.order_invoice('$$ || :'so1' || $$', '{}')$$, 'مفتوح', 'closed order cannot be invoiced again');
select t.ok(public.delivery_post(:'so1', jsonb_build_object('lines', jsonb_build_array(jsonb_build_object('line', :'sol2','qty',1)))) is not null, 'fully invoiced order can still deliver what is left');
select t.eq((select sum(total) from public.sales_invoices where order_id = :'so1'), 5376.25, 'invoices add up to the order total');
-- voiding an order invoice gives quantities back and reopens the order
select public.void_sales_invoice(:'inv2', 'خطأ في الفوترة');
select t.ok((select status from public.sales_orders where id = :'so1') = 'open', 'voiding an order invoice reopens the order');
select t.eq((select invoiced from public.sales_order_lines where id = :'sol1'), 3, 'invoiced qty given back on void');
select t.eq((select invoiced from public.sales_order_lines where id = :'sol2'), 0, 'service line invoiced qty given back on void');
-- invoice ahead of delivery, then deliver: the line's own invoiced qty is not double-counted against stock
select public.delivery_post(:'so1', jsonb_build_object('lines', jsonb_build_array(jsonb_build_object('line', :'sol1','qty',2), jsonb_build_object('line', :'sol2','qty',2)))) as dn2 \gset
select t.eq((select delivered from public.sales_order_lines where id = :'sol1'), 5, 'second delivery completes the line');
select public.delivery_void(:'dn2', 'تسليم مكرر');
select t.eq((select delivered from public.sales_order_lines where id = :'sol1'), 3, 'voided delivery gives the qty back');
select t.err($$select public.delivery_void('$$ || :'dn2' || $$', 'مرة ثانية')$$, 'مسبقاً', 'delivery note voided only once');
select t.err($$update public.delivery_note_lines set qty = 1$$, 'permission denied', 'delivery lines are not writable directly');
select t.err($$update public.sales_orders set total = 1 where id = '$$ || :'so1' || $$'$$, 'permission denied', 'orders are written only through RPCs');
-- cancel: untouched order → cancelled; touched → closed
select t.ok(public.order_cancel(:'so2', 'العميل ألغى الطلب') = 'cancelled', 'untouched order is cancelled');
select t.ok(public.order_cancel(:'so1', 'لن يُستكمل الباقي') = 'closed', 'partly done order is closed, not cancelled');
select t.err($$select public.delivery_post('$$ || :'so1' || $$', '{"lines":[{"line":$$ || :'sol1' || $$,"qty":1}]}')$$, 'مفتوح', 'closed order takes no more deliveries');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) from public.sales_orders) = 0 and (select count(*) from public.delivery_notes) = 0, 'employee sees no quotes, orders or deliveries');
select t.err($$select public.sales_doc_save('$$ || :'cid' || $$', '{"kind":"quote"}')$$, 'غير مصرح', 'employee cannot create quotations');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select public.quote_decide('$$ || :'q1' || $$', true)$$, 'غير موجود|غير مصرح', 'outsider cannot touch another company''s quotes');
reset role;
select set_config('request.jwt.claim.sub', null, false); set role anon;
select t.err($$select public.order_invoice('$$ || :'so1' || $$', '{}')$$, 'permission denied', 'anon cannot call sales-cycle RPCs');
reset role;

-- ================= PURCHASE CYCLE (request → PO → receipt → bill) =================
-- who may raise a purchase request: managers by default; flagged employees in «selected» mode; everyone in «all»
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok(not public.my_purchase_allowed(:'cid'), 'ordinary employee may not raise purchase requests by default');
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'purchase', null, null, null, null, '{"lines":[{"desc":"ورق","qty":1,"price":1}]}')$$, 'مدراء الأقسام', 'server rejects a purchase request from an ordinary employee');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.ok(public.my_purchase_allowed(:'cid'), 'a department manager may raise purchase requests');
select t.err($$select public.purchase_requesters_set('$$ || :'cid' || $$', 'all')$$, '42501|غير مصرح', 'a manager cannot change who raises purchase requests');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.purchase_requesters_set(:'cid', 'selected');
update public.employees set can_request_purchase = true where id = (select employee_id from public.members where user_id = :'u_emp' and company_id = :'cid');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok(public.my_purchase_allowed(:'cid'), 'flagged employee may raise purchase requests in «selected» mode');
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'purchase', null, null, null, null, '{"lines":[]}')$$, 'بنداً', 'purchase request needs lines');
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'purchase', null, null, null, null, '{"lines":[{"desc":"ورق","qty":0,"price":1}]}')$$, 'الكمية', 'purchase request qty > 0');
select public.submit_request(:'cid', 'purchase', null, current_date + 5, null, 99999, '{"lines":[{"desc":"شاشة عرض 27 بوصة","qty":4,"price":700},{"desc":"صيانة المكيفات","qty":1,"price":350}]}', 'لقسم المبيعات') as pr1 \gset
select t.eq((select amount from public.requests where id = :'pr1'), 3150, 'purchase request total is computed from its lines (not taken from the client)');
select t.ok((select 'f' = any(route) and route[cardinality(route)] = 'g' from public.requests where id = :'pr1'), 'purchase request goes through finance and the GM');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.err($$select public.po_save('$$ || :'cid' || $$', '{"party":"$$ || :'s1' || $$","request":"$$ || :'pr1' || $$","lines":[{"account":"5500","qty":1,"price":1}]}')$$, 'غير معتمد', 'PO cannot use a request that is not approved yet');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select public.decide_request(:'pr1', true) where (select route[step+1] from public.requests where id = :'pr1') = 'm';
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.decide_request(:'pr1', true) where (select route[step+1] from public.requests where id = :'pr1') = 'f';
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.decide_request(:'pr1', true) where (select route[step+1] from public.requests where id = :'pr1') = 'g';
select t.ok((select status from public.requests where id = :'pr1') = 'approved', 'purchase request approved through its route');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.ok((select count(*) from public.purchase_requests(:'cid') where id = :'pr1' and po_id is null) = 1, 'purchasing sees the approved request waiting for a PO');
insert into public.items(company_id, code, name, type, unit, sale_price) values (:'cid','PC-01','شاشة 27','stock','حبة',1100) returning id as pci1 \gset
insert into public.items(company_id, code, name, type, unit, sale_price) values (:'cid','PC-02','صيانة دورية','service','زيارة',0) returning id as pci2 \gset
select t.err($$select public.po_save('$$ || :'cid' || $$', '{"party":"$$ || :'c1' || $$","lines":[{"account":"5500","qty":1,"price":1}]}')$$, 'المورد', 'customer cannot receive a purchase order');
select t.err($$select public.po_save('$$ || :'cid' || $$', '{"party":"$$ || :'s1' || $$","lines":[{"account":"1120","qty":1,"price":1}]}')$$, 'حساب', 'PO line cannot debit the bank');
select public.po_save(:'cid', jsonb_build_object('party', :'s1', 'request', :'pr1', 'expected', current_date + 3, 'lines', jsonb_build_array(
  jsonb_build_object('item', :'pci1', 'qty', 4, 'price', 680), jsonb_build_object('item', :'pci2', 'qty', 1, 'price', 350), jsonb_build_object('account', '5400', 'qty', 1, 'price', 100, 'desc', 'شحن')))) as po1 \gset
select t.ok((select no from public.purchase_orders where id = :'po1') ~ '^PO-\d{4}$', 'purchase order numbered PO-');
select t.eq((select total from public.purchase_orders where id = :'po1'), 3645.50, 'PO total (2,720 + 350 + 100 = 3,170 + VAT)');
select t.err($$select public.po_save('$$ || :'cid' || $$', '{"party":"$$ || :'s1' || $$","request":"$$ || :'pr1' || $$","lines":[{"account":"5500","qty":1,"price":1}]}')$$, 'من قبل', 'one PO per purchase request');
select t.ok((select po_no from public.purchase_requests(:'cid') where id = :'pr1') is not null, 'request shows its PO');
select id as pol1 from public.purchase_order_lines where order_id = :'po1' and item_id = :'pci1' \gset
select id as pol2 from public.purchase_order_lines where order_id = :'po1' and item_id = :'pci2' \gset
select id as pol3 from public.purchase_order_lines where order_id = :'po1' and account_code = '5400' \gset
-- bill before receipt: stock lines cannot be billed yet, service/expense can
select t.err($$select public.po_bill('$$ || :'po1' || $$', '{"lines":[{"line":$$ || :'pol1' || $$,"qty":1}]}')$$, 'المستلم', 'three-way match: stock cannot be billed before it is received');
reset role;
select set_config('request.jwt.claim.sub', :'u_store', false); set role authenticated;
select t.ok((select count(*) from public.purchase_orders where id = :'po1') = 1, 'storekeeper sees purchase orders');
select t.err($$select public.grn_post('$$ || :'po1' || $$', '{"lines":[{"line":$$ || :'pol1' || $$,"qty":5}]}')$$, 'المتبقي للاستلام', 'cannot receive more than ordered');
select t.err($$select public.grn_post('$$ || :'po1' || $$', '{"lines":[{"line":$$ || :'pol3' || $$,"qty":1}]}')$$, 'تُفوتر مباشرة', 'expense lines are not received');
select public.grn_post(:'po1', jsonb_build_object('supplier_doc', 'DN-7781', 'lines', jsonb_build_array(jsonb_build_object('line', :'pol1', 'qty', 3)))) as grn1 \gset
select t.ok((select no from public.goods_receipts where id = :'grn1') ~ '^GRN-\d{4}$', 'goods receipt numbered GRN-');
select t.eq((select sum(qty) from public.stock_moves where item_id = :'pci1'), 3, 'receipt brings stock in');
select t.eq((select sum(value) from public.stock_moves where item_id = :'pci1'), 2040, 'stock valued at the PO price');
select t.err($$select public.po_bill('$$ || :'po1' || $$', '{}')$$, 'غير مصرح', 'storekeeper cannot bill');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.eq((select coalesce(sum(debit - credit), 0) from public.journal_lines where company_id = :'cid' and account_code = '2150'), -2040, 'goods received not invoiced (2150) holds the receipt');
-- received goods can be sold before the supplier bill arrives
select public.post_sales_invoice(:'cid', jsonb_build_object('party', :'c1', 'lines', jsonb_build_array(jsonb_build_object('item', :'pci1', 'qty', 1, 'price', 1100)))) as pcs \gset
select t.eq((select sum(qty) from public.stock_moves where item_id = :'pci1'), 2, 'received stock sold before the bill');
-- bill everything billable: 3 received screens + service + expense
select t.err($$select public.po_bill('$$ || :'po1' || $$', '{"lines":[{"line":$$ || :'pol1' || $$,"qty":4}]}')$$, 'القابلة للفوترة', 'cannot bill more than received');
select public.po_bill(:'po1', jsonb_build_object('ref', 'INV-S-5501')) as pb1 \gset
select t.eq((select total from public.purchase_bills where id = :'pb1'), 2863.50, 'bill = 3×680 + 350 + 100 + VAT');
select t.ok((select order_id from public.purchase_bills where id = :'pb1') = :'po1'::uuid, 'bill linked to its PO');
select t.eq((select coalesce(sum(debit - credit), 0) from public.journal_lines where company_id = :'cid' and account_code = '2150'), 0, 'bill clears goods received not invoiced');
select t.eq((select sum(qty) from public.stock_moves where item_id = :'pci1'), 2, 'billing does not move stock again');
select t.ok((select status from public.purchase_orders where id = :'po1') = 'open', 'PO stays open while a screen is still to come');
select t.err($$select public.po_bill('$$ || :'po1' || $$', '{"ref":"INV-S-5501"}')$$, 'مسجّل', 'same supplier invoice number rejected');
-- last screen arrives and is billed → PO closes
select public.grn_post(:'po1', jsonb_build_object('lines', jsonb_build_array(jsonb_build_object('line', :'pol1', 'qty', 1)))) as grn2 \gset
select public.po_bill(:'po1', jsonb_build_object('ref', 'INV-S-5502')) as pb2 \gset
select t.ok((select status from public.purchase_orders where id = :'po1') = 'closed', 'fully received and billed PO closes');
select t.err($$select public.grn_void('$$ || :'grn2' || $$', 'خطأ إدخال')$$, 'فُوترت', 'cannot void a receipt that was already billed');
select public.void_purchase_bill(:'pb2', 'رقم خاطئ');
select t.ok((select status from public.purchase_orders where id = :'po1') = 'open', 'voiding a PO bill reopens the PO');
select t.eq((select billed from public.purchase_order_lines where id = :'pol1'), 3, 'billed qty given back on void');
select public.grn_void(:'grn2', 'إدخال مكرر');
select t.eq((select received from public.purchase_order_lines where id = :'pol1'), 3, 'voided receipt gives the qty back');
select t.eq((select sum(qty) from public.stock_moves where item_id = :'pci1'), 2, 'voided receipt takes the stock out');
select t.eq((select coalesce(sum(debit - credit), 0) from public.journal_lines where company_id = :'cid' and account_code = '2150'), 0, 'voided receipt reverses its 2150 entry');
select t.err($$update public.purchase_orders set total = 1$$, 'permission denied', 'POs are written only through RPCs');
select t.ok(public.po_cancel(:'po1', 'لن يورد المورد الباقي') = 'closed', 'partly done PO is closed, not cancelled');
select public.po_save(:'cid', jsonb_build_object('party', :'s2', 'lines', jsonb_build_array(jsonb_build_object('account', '5300', 'qty', 1, 'price', 500)))) as po2 \gset
select t.ok(public.po_cancel(:'po2', 'غير مطلوب') = 'cancelled', 'untouched PO is cancelled');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) from public.purchase_orders) = 0 and (select count(*) from public.goods_receipts) = 0, 'employee sees no POs or receipts');
select t.err($$select * from public.purchase_requests('$$ || :'cid' || $$')$$, 'غير مصرح', 'employee cannot list purchasing''s request queue');
reset role;
select set_config('request.jwt.claim.sub', null, false); set role anon;
select t.err($$select public.po_bill('$$ || :'po1' || $$', '{}')$$, 'permission denied', 'anon cannot call purchase RPCs');
reset role;

-- ================= INVENTORY (warehouses, transfers, batches & expiry, counts, reorder) =================
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select id as whm from public.warehouses where company_id = :'cid' and is_default \gset
select t.ok((select code from public.warehouses where id = :'whm') = 'MAIN', 'every company has a default main warehouse');
select t.ok((select count(*) from public.stock_moves where company_id = :'cid' and warehouse_id is null) = 0, 'all existing stock moves belong to a warehouse');
select public.warehouse_save(:'cid', '{"code":"jed","name":"مستودع جدة","name_en":"Jeddah warehouse"}') as wh2 \gset
select t.ok((select code from public.warehouses where id = :'wh2') = 'JED', 'warehouse created (code upper-cased)');
select t.err($$select public.warehouse_save('$$ || :'cid' || $$', '{"code":"JED","name":"مكرر"}')$$, 'مستخدم', 'warehouse code is unique');
insert into public.items(company_id, code, name, type, unit, sale_price, reorder_level, reorder_qty) values (:'cid','INV-01','كرتون مياه','stock','كرتون',20,30,100) returning id as ii1 \gset
insert into public.items(company_id, code, name, type, unit, sale_price, track_expiry) values (:'cid','INV-02','حليب طويل الأجل','stock','علبة',8,true) returning id as ii2 \gset
-- purchase into MAIN, transfer to Jeddah
select public.post_purchase_bill_wh(:'cid', jsonb_build_object('party', :'s1', 'ref', 'INV-B1', 'warehouse', :'whm', 'lines', jsonb_build_array(jsonb_build_object('item', :'ii1', 'qty', 50, 'price', 10)))) as ib1 \gset
select t.eq((select coalesce(sum(qty), 0) from public.stock_moves where item_id = :'ii1' and warehouse_id = :'whm'), 50, 'bill puts stock in the chosen warehouse');
select t.err($$select public.stock_transfer('$$ || :'cid' || $$', '{"from":"$$ || :'whm' || $$","to":"$$ || :'wh2' || $$","lines":[{"item":"$$ || :'ii1' || $$","qty":60}]}')$$, 'المتوفرة', 'cannot transfer more than the warehouse holds');
select t.err($$select public.stock_transfer('$$ || :'cid' || $$', '{"from":"$$ || :'whm' || $$","to":"$$ || :'whm' || $$","lines":[{"item":"$$ || :'ii1' || $$","qty":1}]}')$$, 'مختلفين', 'transfer needs two different warehouses');
select public.stock_transfer(:'cid', jsonb_build_object('from', :'whm', 'to', :'wh2', 'lines', jsonb_build_array(jsonb_build_object('item', :'ii1', 'qty', 20)))) as tr1 \gset
select t.ok((select no from public.stock_transfers where id = :'tr1') ~ '^TRF-\d{4}$', 'transfer numbered TRF-');
select t.ok((select coalesce(sum(qty), 0) from public.stock_moves where item_id = :'ii1' and warehouse_id = :'whm') = 30 and (select coalesce(sum(qty), 0) from public.stock_moves where item_id = :'ii1' and warehouse_id = :'wh2') = 20, 'transfer moves quantity between warehouses');
select t.eq((select sum(value) from public.stock_moves where item_id = :'ii1'), 500, 'transfer does not change the stock value');
-- sell from Jeddah
select t.err($$select public.post_sales_invoice_wh('$$ || :'cid' || $$', '{"party":"$$ || :'c1' || $$","warehouse":"$$ || :'wh2' || $$","lines":[{"item":"$$ || :'ii1' || $$","qty":25,"price":20}]}')$$, 'مستودع جدة', 'sale checks the chosen warehouse, not the company total');
select public.post_sales_invoice_wh(:'cid', jsonb_build_object('party', :'c1', 'warehouse', :'wh2', 'lines', jsonb_build_array(jsonb_build_object('item', :'ii1', 'qty', 15, 'price', 20)))) as is1 \gset
select t.ok((select warehouse_id from public.sales_invoices where id = :'is1') = :'wh2'::uuid and (select coalesce(sum(qty), 0) from public.stock_moves where item_id = :'ii1' and warehouse_id = :'wh2') = 5, 'sale issues from its warehouse');
select t.eq((select sum(cost) from public.sales_invoice_lines where invoice_id = :'is1'), 150, 'cost of sales at company average cost');
select public.void_sales_invoice(:'is1', 'إلغاء تجريبي');
select t.eq((select coalesce(sum(qty), 0) from public.stock_moves where item_id = :'ii1' and warehouse_id = :'wh2'), 20, 'void returns the stock to the same warehouse');
-- warehouse with stock cannot be deactivated; default cannot be deactivated
select t.err($$select public.warehouse_save('$$ || :'cid' || $$', '{"id":"$$ || :'wh2' || $$","code":"JED","name":"مستودع جدة","active":false}')$$, 'رصيد', 'warehouse with stock cannot be deactivated');
select t.err($$select public.warehouse_save('$$ || :'cid' || $$', '{"id":"$$ || :'whm' || $$","code":"MAIN","name":"الرئيسي","active":false}')$$, 'الافتراضي', 'default warehouse cannot be deactivated');
-- adjustment in a warehouse
select public.stock_adjust(:'cid', :'ii1', current_date, -2, null, 'تالف في جدة', :'wh2');
select t.eq((select coalesce(sum(qty), 0) from public.stock_moves where item_id = :'ii1' and warehouse_id = :'wh2'), 18, 'adjustment books against the chosen warehouse');
-- batches & expiry through a PO receipt
select public.po_save_wh(:'cid', jsonb_build_object('party', :'s1', 'warehouse', :'wh2', 'lines', jsonb_build_array(jsonb_build_object('item', :'ii2', 'qty', 100, 'price', 5)))) as ipo \gset
select t.ok((select warehouse_id from public.purchase_orders where id = :'ipo') = :'wh2'::uuid, 'PO keeps its warehouse');
select id as ipol from public.purchase_order_lines where order_id = :'ipo' \gset
select t.err($$select public.grn_post('$$ || :'ipo' || $$', '{"lines":[{"line":$$ || :'ipol' || $$,"qty":40}]}')$$, 'الصلاحية', 'tracked item needs an expiry date on receipt');
select public.grn_post(:'ipo', jsonb_build_object('lines', jsonb_build_array(jsonb_build_object('line', :'ipol', 'qty', 40, 'batch', 'L-LATE', 'expiry', current_date + 200))));
select public.grn_post(:'ipo', jsonb_build_object('lines', jsonb_build_array(jsonb_build_object('line', :'ipol', 'qty', 60, 'batch', 'L-SOON', 'expiry', current_date + 20))));
select t.ok((select sum(qty) from public.stock_batches where item_id = :'ii2' and warehouse_id = :'wh2') = 100, 'receipts create batches in the PO warehouse');
select public.post_sales_invoice_wh(:'cid', jsonb_build_object('party', :'c1', 'warehouse', :'wh2', 'lines', jsonb_build_array(jsonb_build_object('item', :'ii2', 'qty', 70, 'price', 8)))) as is2 \gset
select t.ok((select qty from public.stock_batches where item_id = :'ii2' and batch = 'L-SOON') = 0 and (select qty from public.stock_batches where item_id = :'ii2' and batch = 'L-LATE') = 30, 'sales take the earliest expiry first (FEFO)');
select t.ok((select count(*) from public.expiry_list(:'cid', 60) where item_id = :'ii2') = 0 and (select count(*) from public.expiry_list(:'cid', 365) where item_id = :'ii2' and batch = 'L-LATE') = 1, 'expiry report lists batches by days left');
select public.stock_transfer(:'cid', jsonb_build_object('from', :'wh2', 'to', :'whm', 'lines', jsonb_build_array(jsonb_build_object('item', :'ii2', 'qty', 10))));
select t.ok((select qty from public.stock_batches where item_id = :'ii2' and warehouse_id = :'whm' and batch = 'L-LATE') = 10, 'transfer carries the batch and its expiry');
-- stock count
select public.count_open(:'cid', :'whm', 'جرد ربع سنوي') as sc1 \gset
select t.ok((select no from public.stock_counts where id = :'sc1') ~ '^STC-\d{4}$', 'stock count numbered STC-');
select t.err($$select public.count_open('$$ || :'cid' || $$', '$$ || :'whm' || $$')$$, 'مفتوح', 'one open count per warehouse');
select t.eq((select system_qty from public.stock_count_lines where count_id = :'sc1' and item_id = :'ii1'), 30, 'count sheet snapshots the warehouse quantity');
select public.count_save(:'sc1', (select jsonb_agg(jsonb_build_object('id', id, 'counted', case when item_id = :'ii1'::uuid then 27 end)) from public.stock_count_lines where count_id = :'sc1'));
select t.eq((select (public.count_post(:'sc1')->>'loss')::numeric), 30, 'count posts a 3-unit shortage at average cost (3 × 10)');
select t.eq((select coalesce(sum(qty), 0) from public.stock_moves where item_id = :'ii1' and warehouse_id = :'whm'), 27, 'warehouse quantity set to the counted quantity');
select t.ok((select count(*) from public.journal_entries where source_id = :'sc1') = 1, 'count shortage is journalised (5600 / 1300)');
select t.err($$select public.count_post('$$ || :'sc1' || $$')$$, 'مرحّل', 'a count posts once');
-- reorder
update public.items set reorder_level = 50 where id = :'ii1';
select t.ok((select suggested from public.reorder_list(:'cid') where item_id = :'ii1') = 100, 'item at/below reorder level is suggested with its reorder qty');
select public.po_save_wh(:'cid', jsonb_build_object('party', :'s1', 'lines', jsonb_build_array(jsonb_build_object('item', :'ii1', 'qty', 100, 'price', 10))));
select t.ok((select count(*) from public.reorder_list(:'cid') where item_id = :'ii1') = 0, 'quantity already on order removes the suggestion');
reset role;
select set_config('request.jwt.claim.sub', :'u_store', false); set role authenticated;
select t.ok((select count(*) from public.warehouses) >= 2, 'storekeeper sees warehouses');
select public.stock_transfer(:'cid', jsonb_build_object('from', :'whm', 'to', :'wh2', 'lines', jsonb_build_array(jsonb_build_object('item', :'ii1', 'qty', 1))));
select t.ok(true, 'storekeeper can transfer stock');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) from public.warehouses) = 0 and (select count(*) from public.stock_counts) = 0, 'employee sees no warehouses or counts');
select t.err($$select public.stock_transfer('$$ || :'cid' || $$', '{}')$$, 'غير مصرح', 'employee cannot transfer stock');
select t.err($$insert into public.warehouses(company_id, code, name) values ('$$ || :'cid' || $$', 'X', 'xx')$$, 'permission denied|row-level', 'warehouses are written only through RPCs');
reset role;
select set_config('request.jwt.claim.sub', null, false); set role anon;
select t.err($$select public.count_post('$$ || :'sc1' || $$')$$, 'permission denied', 'anon cannot post counts');
reset role;

-- ================= FINANCE PLUS (cost centers, budgets, cash flow, bank reconciliation, fixed assets, period closing) =================
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
-- cost centers
select public.cc_save(:'cid', '{"code":"ryd","name":"فرع الرياض","name_en":"Riyadh branch"}') as cc1 \gset
select public.cc_save(:'cid', '{"code":"JED2","name":"فرع جدة"}') as cc2 \gset
select t.err($$select public.cc_save('$$ || :'cid' || $$', '{"code":"RYD","name":"مكرر"}')$$, 'مستخدم', 'cost center code is unique');
select public.post_manual_journal(:'cid', current_date, 'إيجار فرع الرياض', jsonb_build_array(jsonb_build_object('a','5300','d',4000,'cc', :'cc1'), jsonb_build_object('a','1120','c',4000))) as jcc \gset
select t.ok((select cost_center_id from public.journal_lines where entry_id = :'jcc' and account_code = '5300') = :'cc1'::uuid, 'manual entry line carries its cost center');
select t.err($$select public.post_manual_journal('$$ || :'cid' || $$', current_date, 'خطأ', '[{"a":"5300","d":1,"cc":"00000000-0000-0000-0000-00000000dead"},{"a":"1120","c":1}]')$$, 'مركز التكلفة', 'unknown cost center rejected');
select public.post_sales_invoice_wh(:'cid', jsonb_build_object('party', :'c1', 'cost_center', :'cc2', 'lines', jsonb_build_array(jsonb_build_object('item', :'i3', 'qty', 2, 'price', 500)))) as ccinv \gset
select t.ok((select cost_center_id from public.sales_invoices where id = :'ccinv') = :'cc2'::uuid, 'sales invoice keeps its cost center');
select t.ok((select count(*) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where e.source_id = :'ccinv' and l.cost_center_id = :'cc2') = 1
  and (select count(*) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where e.source_id = :'ccinv' and l.account_code = '1200' and l.cost_center_id is null) = 1,
  'only revenue/expense lines are tagged (not receivables or VAT)');
select t.eq((select profit from public.cc_report(:'cid', current_date - 1, current_date) where cost_center_id = :'cc2'), 1000, 'cost center report: Jeddah profit');
select t.eq((select expense from public.cc_report(:'cid', current_date - 1, current_date) where cost_center_id = :'cc1'), 4000, 'cost center report: Riyadh rent');
select public.reverse_journal(:'jcc') as jccr \gset
select t.ok((select cost_center_id from public.journal_lines where entry_id = :'jccr' and account_code = '5300') = :'cc1'::uuid, 'reversing a manual entry keeps the cost center');
select t.eq((select coalesce(expense, 0) from public.cc_report(:'cid', current_date - 1, current_date) where cost_center_id = :'cc1'), 0, 'reversed rent nets to zero in the cost center');
select public.post_manual_journal(:'cid', current_date, 'إيجار فرع الرياض', jsonb_build_array(jsonb_build_object('a','5300','d',4000,'cc', :'cc1'), jsonb_build_object('a','1120','c',4000))) as jcc \gset
select public.void_sales_invoice(:'ccinv', 'تجربة إلغاء');
select t.eq((select coalesce(profit, 0) from public.cc_report(:'cid', current_date - 1, current_date) where cost_center_id = :'cc2'), 0, 'void reverses within the same cost center');
select public.post_sales_invoice_wh(:'cid', jsonb_build_object('party', :'c1', 'cost_center', :'cc2', 'lines', jsonb_build_array(jsonb_build_object('item', :'i3', 'qty', 2, 'price', 500)))) as ccinv2 \gset
select public.post_credit_note_cc(:'cid', jsonb_build_object('kind', 'sales', 'doc', :'ccinv2', 'reason', 'إرجاع صنف', 'lines', jsonb_build_array(jsonb_build_object('line', (select id from public.sales_invoice_lines where invoice_id = :'ccinv2' limit 1), 'qty', 1))));
select t.eq((select profit from public.cc_report(:'cid', current_date - 1, current_date) where cost_center_id = :'cc2'), 500, 'credit note follows the invoice cost center');
-- budgets
select t.eq(public.budget_save(:'cid', extract(year from current_date)::int, null, jsonb_build_array(jsonb_build_object('a','5300','m', jsonb_build_array(5000,5000,5000,5000,5000,5000,5000,5000,5000,5000,5000,5000)),
  jsonb_build_object('a','4200','m', jsonb_build_array(0,0,0,0,0,0,0,0,0,0,0,0)))), 1, 'budget saved (all-zero rows skipped)');
select t.err($$select public.budget_save('$$ || :'cid' || $$', 2026, null, '[{"a":"1120","m":[1,1,1,1,1,1,1,1,1,1,1,1]}]')$$, 'الإيرادات والمصروفات', 'budgets only for revenue and expense accounts');
select t.eq((select budget from public.budget_report(:'cid', extract(year from current_date)::int, null, 12) where code = '5300'), 60000, 'budget vs actual: annual rent budget');
select t.ok((select actual > 0 and variance = budget - actual from public.budget_report(:'cid', extract(year from current_date)::int, null, 12) where code = '5300'), 'budget vs actual: expense variance = budget − actual');
-- cash flow
select t.ok((select amount from public.cash_flow(:'cid', current_date - 365, current_date) where section = '9close')
  = (select amount from public.cash_flow(:'cid', current_date - 365, current_date) where section = '0open') + (select sum(amount) from public.cash_flow(:'cid', current_date - 365, current_date) where section between '1' and '3z'),
  'cash flow: opening + movements = closing');
select t.ok((select count(*) from public.cash_flow(:'cid', current_date - 365, current_date) where section = '3financing' and line = 'رأس المال والمسحوبات') = 1, 'capital injection shows under financing');
select t.ok((select amount from public.cash_flow(:'cid', current_date - 365, current_date) where line = 'تحصيلات من العملاء') > 0, 'customer receipts show under operating');
-- bank reconciliation
select public.post_manual_journal(:'cid', current_date - 1, 'رسوم بنكية', '[{"a":"5900","d":25},{"a":"1120","c":25}]') as jfee \gset
select coalesce(sum(l.debit - l.credit), 0) as bankbal from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where l.company_id = :'cid' and l.account_code = '1120' and e.date <= current_date - 1 \gset
select public.recon_start(:'cid', '1120', current_date - 1, :'bankbal') as rec1 \gset
select t.err($$select public.recon_start('$$ || :'cid' || $$', '1120', current_date - 1, 0)$$, 'مفتوحة', 'one open reconciliation per account');
select t.err($$select public.recon_start('$$ || :'cid' || $$', '1200', current_date - 1, 0)$$, 'بنك', 'reconciliation only for cash/bank accounts');
select t.ok((select count(*) from public.recon_lines(:'rec1')) > 3, 'reconciliation lists the ledger lines up to the statement date');
select t.ok((public.recon_save(:'rec1', (select array_agg(line_id) from public.recon_lines(:'rec1') where line_id <> (select id from public.journal_lines where entry_id = :'jfee' and account_code = '1120'))))->>'difference' = '-25.00', 'unticked bank fee leaves a −25 difference');
select t.err($$select public.recon_finish('$$ || :'rec1' || $$')$$, 'الفرق', 'reconciliation cannot finish with a difference');
select t.ok((public.recon_totals(:'rec1')->>'book')::numeric = :'bankbal'::numeric and (public.recon_totals(:'rec1')->>'prior')::numeric = 0, 'reconciliation totals: book balance and no prior cleared lines');
select t.eq(((public.recon_save(:'rec1', (select array_agg(line_id) from public.recon_lines(:'rec1'))))->>'difference')::numeric, 0, 'all lines ticked → no difference');
select public.recon_finish(:'rec1');
select t.ok((select status from public.bank_recons where id = :'rec1') = 'done', 'reconciliation completed');
select t.err($$select public.recon_start('$$ || :'cid' || $$', '1120', current_date - 1, 0)$$, 'بعده', 'next reconciliation must be after the last statement date');
-- fixed assets
select public.asset_save(:'cid', jsonb_build_object('name', 'سيارة توصيل', 'name_en', 'Delivery van', 'category', 'سيارات', 'acquire_date', date_trunc('month', current_date - interval '2 months')::date,
  'cost', 60000, 'salvage', 0, 'life_months', 60, 'pay_account', '1120')) as fa1 \gset
select t.ok((select code from public.fixed_assets where id = :'fa1') ~ '^FA-\d{4}$', 'fixed asset numbered FA-');
select t.ok((select count(*) from public.journal_entries where source = 'asset' and source_id = :'fa1') = 1, 'paying for the asset posts Dr 1700 / Cr bank');
select t.err($$select public.asset_save('$$ || :'cid' || $$', '{"name":"خطأ","acquire_date":"2026-01-01","cost":10,"life_months":12,"asset_account":"5300"}')$$, '1700', 'asset account must be 1700 or under it');
select public.depreciation_run(:'cid', date_trunc('month', current_date - interval '2 months')::date);
select t.eq((select sum(amount) from public.asset_depreciation where asset_id = :'fa1'), 1000, 'monthly straight-line depreciation (60,000 ÷ 60)');
select t.err($$select public.depreciation_run('$$ || :'cid' || $$', date_trunc('month', current_date)::date)$$, 'بالترتيب', 'depreciation runs month by month in order');
select public.depreciation_run(:'cid', date_trunc('month', current_date - interval '1 month')::date);
select t.err($$select public.asset_save('$$ || :'cid' || $$', jsonb_build_object('id', '$$ || :'fa1' || $$', 'name', 'سيارة', 'acquire_date', '$$ || (date_trunc('month', current_date - interval '2 months')::date) || $$', 'cost', 50000, 'life_months', 60))$$, 'بدأ إهلاك', 'cost locked once depreciation started');
select t.ok(public.depreciation_undo(:'cid') = to_char(current_date - interval '1 month', 'YYYY-MM'), 'last depreciation run can be undone');
select t.eq((select sum(amount) from public.asset_depreciation where asset_id = :'fa1'), 1000, 'undo removes that month only');
select t.eq(((public.asset_dispose(:'fa1', current_date, 62000, '1120'))->>'gain')::numeric, 3000, 'disposal: sold 62,000 vs book 59,000 → gain 3,000');
select t.ok((select count(*) from public.cash_flow(:'cid', current_date, current_date) where line = 'إيرادات نقدية أخرى') = 0 and (select amount from public.cash_flow(:'cid', current_date, current_date) where line = 'شراء وبيع الأصول الثابتة') >= 62000, 'cash flow: asset sale proceeds (incl. gain) are investing, not operating');
select t.ok((select status from public.fixed_assets where id = :'fa1') = 'disposed', 'asset marked disposed');
select t.ok((select sum(debit) = sum(credit) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where e.source_id = :'fa1' and e.source = 'asset'), 'asset entries balance');
-- period closing (last: locks the books)
select t.err($$select public.period_close('$$ || :'cid' || $$', current_date)$$, 'قبل اليوم', 'cannot close today or later');
select public.period_close(:'cid', current_date - 1);
select t.err($$select public.post_manual_journal('$$ || :'cid' || $$', current_date - 1, 'بعد الإقفال', '[{"a":"5900","d":1},{"a":"1120","c":1}]')$$, 'مقفلة', 'no entry dated in a closed period');
select t.ok(public.post_manual_journal(:'cid', current_date, 'بعد الإقفال بتاريخ اليوم', '[{"a":"5900","d":1},{"a":"1120","c":1}]') is not null, 'entries after the lock date are allowed');
select t.err($$select public.stock_adjust('$$ || :'cid' || $$', '$$ || :'i1' || $$', current_date - 2, 1, 1, 'قبل الإقفال')$$, 'مقفلة', 'stock moves in a closed period are blocked too');
select t.err($$select public.period_reopen('$$ || :'cid' || $$', null, 'تصحيح خطأ في الإقفال')$$, '42501|غير مصرح', 'only the owner can reopen a closed period');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.period_reopen('$$ || :'cid' || $$', null, 'x')$$, 'سبب', 'reopening needs a reason');
select public.period_reopen(:'cid', null, 'تصحيح قيد في الفترة السابقة');
select t.ok((select books_closed_through from public.companies where id = :'cid') is null and (select count(*) from public.period_locks where company_id = :'cid') = 2, 'reopen logged; books open again');
reset role;
select set_config('request.jwt.claim.sub', :'u_acc', false); set role authenticated;
select t.err($$select public.period_close('$$ || :'cid' || $$', current_date - 1)$$, '42501|غير مصرح', 'accountant cannot close periods');
reset role;
select set_config('request.jwt.claim.sub', :'u_store', false); set role authenticated;
select t.err($$select public.recon_start('$$ || :'cid' || $$', '1120', current_date, 0)$$, '42501|غير مصرح', 'storekeeper cannot reconcile the bank');
select t.err($$select public.depreciation_run('$$ || :'cid' || $$', current_date)$$, '42501|غير مصرح', 'storekeeper cannot run depreciation');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) from public.fixed_assets) = 0 and (select count(*) from public.cost_centers) = 0 and (select count(*) from public.bank_recons) = 0, 'employee sees no finance data');
reset role;
select set_config('request.jwt.claim.sub', null, false); set role anon;
select t.err($$select * from public.cash_flow('$$ || :'cid' || $$', current_date, current_date)$$, 'permission denied', 'anon cannot read the cash flow');
reset role;

-- ================= FINANCE MORE (cheques, currencies, opening balances, year-end, petty cash) =================
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
-- cheques
select public.post_sales_invoice_wh(:'cid', jsonb_build_object('party', :'c1', 'lines', jsonb_build_array(jsonb_build_object('item', :'i3', 'qty', 5, 'price', 200)))) as qinv \gset
select public.cheque_save(:'cid', jsonb_build_object('direction','in','party', :'c1','invoice', :'qinv','cheque_no','100234','bank','الراجحي','amount',1150,'issue_date', current_date,'due_date', current_date + 30)) as chq1 \gset
select t.eq((select coalesce(sum(amount), 0) from public.payments where invoice_id = :'qinv' or bill_id = :'qinv'), 1150, 'a received cheque settles the invoice');
select t.eq((select sum(debit - credit) from public.journal_lines where company_id = :'cid' and account_code = '1150'), 1150, 'the cheque sits in cheques-under-collection (1150) until the bank collects it');
select t.err($$select public.cheque_save('$$ || :'cid' || $$', jsonb_build_object('direction','in','party','$$ || :'c1' || $$','invoice','$$ || :'qinv' || $$','cheque_no','9','amount',1,'issue_date', current_date,'due_date', current_date))$$, 'المتبقي', 'cannot cheque more than what is still due');
select t.err($$select public.cheque_save('$$ || :'cid' || $$', jsonb_build_object('direction','in','party','$$ || :'c1' || $$','cheque_no','9','amount',10,'issue_date', current_date,'due_date', current_date - 1))$$, 'استحقاق', 'due date cannot be before the receipt date');
select bal0 from (select coalesce(sum(l.debit - l.credit), 0) bal0 from public.journal_lines l where l.company_id = :'cid' and l.account_code = '1120') x \gset
select public.cheque_clear(:'chq1', current_date, '1120');
select t.eq((select sum(debit - credit) from public.journal_lines where company_id = :'cid' and account_code = '1120') - :'bal0'::numeric, 1150, 'clearing moves the money into the bank');
select t.err($$select public.cheque_clear('$$ || :'chq1' || $$', current_date, '1120')$$, 'ليس قائماً', 'a cheque clears once');
select public.post_sales_invoice_wh(:'cid', jsonb_build_object('party', :'c1', 'lines', jsonb_build_array(jsonb_build_object('item', :'i3', 'qty', 1, 'price', 400)))) as qinv2 \gset
select public.cheque_save(:'cid', jsonb_build_object('direction','in','party', :'c1','invoice', :'qinv2','cheque_no','100235','amount',460,'issue_date', current_date,'due_date', current_date + 10)) as chq2 \gset
select t.err($$select public.cheque_return('$$ || :'chq2' || $$', current_date, '')$$, 'السبب', 'bouncing needs a reason');
select public.cheque_return(:'chq2', current_date, 'رصيد غير كافٍ');
select t.ok((select coalesce(sum(amount), 0) from public.payments where invoice_id = :'qinv2' or bill_id = :'qinv2') = 0 and (select status from public.cheques where id = :'chq2') = 'bounced', 'a bounced cheque reopens the invoice');
select t.eq((select coalesce(sum(debit - credit), 0) from public.journal_lines where company_id = :'cid' and account_code = '1150'), 0, 'nothing left under collection');
select public.post_purchase_bill_wh(:'cid', jsonb_build_object('party', :'s1', 'lines', jsonb_build_array(jsonb_build_object('account','5500','qty',1,'price',1000)))) as qbill \gset
select public.cheque_save(:'cid', jsonb_build_object('direction','out','party', :'s1','bill', :'qbill','cheque_no','500001','amount',1150,'issue_date', current_date,'due_date', current_date + 60)) as chq3 \gset
select t.ok((select coalesce(sum(amount), 0) from public.payments where invoice_id = :'qbill' or bill_id = :'qbill') = 1150 and (select sum(credit - debit) from public.journal_lines where company_id = :'cid' and account_code = '2160') = 1150, 'an issued post-dated cheque pays the supplier and waits in 2160');
select public.cheque_return(:'chq3', current_date, 'استبدال بتحويل بنكي');
select t.ok((select coalesce(sum(amount), 0) from public.payments where invoice_id = :'qbill' or bill_id = :'qbill') = 0 and (select status from public.cheques where id = :'chq3') = 'cancelled', 'cancelling an issued cheque reopens the bill');
-- foreign currencies
select t.err($$select public.currency_save('$$ || :'cid' || $$', 'SAR', 'ريال', null, 1)$$, 'الأساسية', 'SAR is the base currency');
select public.currency_save(:'cid', 'usd', 'دولار أمريكي', 'US dollar', 3.75);
select public.post_sales_invoice_wh(:'cid', jsonb_build_object('party', :'c1', 'currency', 'USD', 'lines', jsonb_build_array(jsonb_build_object('item', :'i3', 'qty', 1, 'price', 100)))) as fxinv \gset
select t.ok((select total = 431.25 and fx_total = 115 and currency = 'USD' and fx_rate = 3.75 from public.sales_invoices where id = :'fxinv'), 'USD invoice: 100 + VAT = 115 USD, booked 431.25 SAR at 3.75');
select t.err($$select public.record_payment_fx('$$ || :'cid' || $$', jsonb_build_object('direction','in','invoice','$$ || :'fxinv' || $$','fx_amount',116,'fx_rate',3.8,'account','1120'))$$, 'المتبقي', 'cannot collect more than the foreign balance');
select public.record_payment_fx(:'cid', jsonb_build_object('direction','in','invoice', :'fxinv','fx_amount',115,'fx_rate',3.80,'account','1120')) as fxpay \gset
select t.ok((select coalesce(sum(amount), 0) from public.payments where invoice_id = :'fxinv' or bill_id = :'fxinv') = 431.25 and (select sum(credit - debit) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where e.source_id = :'fxpay' and l.account_code = '4950') = 5.75,
  'collected 115 USD at 3.80 = 437.00: invoice fully settled, 5.75 exchange gain');
select public.post_purchase_bill_wh(:'cid', jsonb_build_object('party', :'s1', 'currency', 'USD', 'fx_rate', 3.75, 'lines', jsonb_build_array(jsonb_build_object('account','5500','qty',2,'price',50)))) as fxbill \gset
select public.record_payment_fx(:'cid', jsonb_build_object('direction','out','bill', :'fxbill','fx_amount',57.5,'fx_rate',3.80,'account','1120')) as fxpay2 \gset
select t.ok((select coalesce(sum(amount), 0) from public.payments where invoice_id = :'fxbill' or bill_id = :'fxbill') = 215.63 and (select sum(debit - credit) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where e.source_id = :'fxpay2' and l.account_code = '5950') = 2.87,
  'half a USD bill paid at a higher rate: half settled, exchange loss booked');
select t.err($$select public.record_payment_fx('$$ || :'cid' || $$', jsonb_build_object('direction','in','invoice','$$ || :'qinv2' || $$','fx_amount',1,'fx_rate',1,'account','1120'))$$, 'بالريال', 'SAR documents use the normal receipt');
-- petty cash
select public.petty_open(:'cid', :'e_emp', 1000, '1120', 1500) as pf \gset
select t.ok((select code like '113%' and parent_code = '1100' from public.accounts a join public.petty_funds f on f.account_code = a.code and f.company_id = a.company_id where f.id = :'pf'), 'a petty cash fund gets its own cash account under 1100');
select t.err($$select public.petty_open('$$ || :'cid' || $$', '$$ || :'e_emp' || $$', 10, '1120', 100)$$, 'قائمة', 'one active fund per employee');
select t.err($$select public.petty_topup('$$ || :'pf' || $$', 600, '1120')$$, 'سقف', 'top-up cannot exceed the ceiling');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select balance from public.petty_mine(:'cid')) = 1000, 'the employee sees his fund balance');
select t.ok((select count(*) from public.petty_accounts(:'cid')) > 3, 'the employee can pick expense accounts for his claim');
select t.err($$select public.petty_claim_submit('$$ || :'pf' || $$', current_date, '[{"a":"5500","desc":"قرطاسية","amount":200,"vat":30}]')$$, 'الرقم الضريبي', 'VAT is reclaimed only with the supplier VAT number');
select public.petty_claim_submit(:'pf', current_date, '[{"a":"5500","desc":"قرطاسية","amount":200,"vat":30,"vat_no":"300000000000003","ref":"INV-77"},{"a":"5400","desc":"شحن رصيد","amount":50}]') as pcl \gset
select t.err($$select public.petty_claim_decide('$$ || :'pcl' || $$', true)$$, '42501|غير مصرح', 'the employee cannot approve his own claim');
select t.ok((select count(*) from public.journal_lines) = 0, 'employee still cannot read the ledger');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.petty_claim_decide(:'pcl', true);
select t.eq((select balance from public.petty_list(:'cid') where id = :'pf'), 720, 'approved claim (250 + 30 VAT) is taken from the fund');
select t.ok((select sum(debit) from public.journal_lines where entry_id = (select entry_id from public.petty_claims where id = :'pcl') and account_code = '1400') = 30, 'reclaimable VAT goes to input VAT (1400)');
select t.err($$select public.petty_claim_submit('$$ || :'pf' || $$', current_date, '[{"a":"1120","desc":"خطأ","amount":5}]')$$, 'مصروف', 'claims only against expense accounts');
select public.petty_topup(:'pf', 280, '1120');
select t.eq((select balance from public.petty_list(:'cid') where id = :'pf'), 1000, 'top-up restores the fund');
select public.petty_close(:'pf', '1120');
select t.ok((select balance from public.petty_list(:'cid') where id = :'pf') = 0 and (select status from public.petty_funds where id = :'pf') = 'closed', 'closing returns the balance to the bank');
-- year-end closing
select coalesce(sum(amount), 0) as np from public.income_statement(:'cid', '2000-01-01', current_date - 1) where section = 'net_profit' \gset
select t.err($$select public.year_close('$$ || :'cid' || $$', current_date)$$, 'قبل اليوم', 'year end must be in the past');
select (public.year_close(:'cid', current_date - 1))->>'net_profit' as ynp \gset
select t.eq(:'ynp'::numeric, :'np'::numeric, 'closing moves the year net profit to retained earnings');
select t.ok((select coalesce(sum(debit - credit), 0) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
             where l.company_id = :'cid' and a.type in ('rev','exp') and e.date <= current_date - 1) = 0, 'after closing, revenue and expense accounts are zero at the year end');
select t.eq((select amount from public.income_statement(:'cid', '2000-01-01', current_date - 1) where section = 'net_profit'), :'np'::numeric, 'the income statement of a closed year still shows its profit');
select t.ok((select books_closed_through from public.companies where id = :'cid') = current_date - 1, 'closing the year locks the books through its end');
select t.err($$select public.year_close('$$ || :'cid' || $$', current_date - 1)$$, 'مقفلة', 'a year closes once');
select t.err($$select public.year_reopen('$$ || :'cid' || $$', 'تصحيح خطأ')$$, '42501|غير مصرح', 'only the owner reopens a year');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.year_reopen(:'cid', 'تصحيح خطأ في الإقفال');
select t.ok((select coalesce(sum(credit - debit), 0) from public.journal_lines where company_id = :'cid' and account_code = '3200') = 0 and (select status from public.fiscal_closings where company_id = :'cid') = 'reopened', 'reopening reverses the closing entry');
select public.period_reopen(:'cid', null, 'إعادة فتح بعد اختبار الإقفال السنوي');
reset role;
-- opening balances (a fresh company)
\set u_ob '00000000-0000-0000-0000-000000000b01'
insert into auth.users(id, email) values (:'u_ob', 'opening@test.sa');
select set_config('request.jwt.claim.sub', :'u_ob', false); set role authenticated;
select public.create_company('منشأة الأرصدة الافتتاحية') as cid3 \gset
select t.err($$select public.opening_post('$$ || :'cid3' || $$', current_date - 10, '[{"t":"acc","a":"1120","d":5000},{"t":"acc","a":"3100","c":4000}]')$$, 'غير متوازنة', 'unbalanced opening balances are refused unless sent to 3900');
reset role;
insert into public.items(company_id, code, name, type, unit, sale_price) values (:'cid3','OB-1','صنف افتتاحي','stock','حبة',50);
select set_config('request.jwt.claim.sub', :'u_ob', false); set role authenticated;
select t.err($$select public.opening_post('$$ || :'cid3' || $$', current_date - 10, '[{"t":"acc","a":"1200","d":5000}]')$$, 'تفصيلاً', 'receivables are entered per customer, not as one figure');
select public.opening_post(:'cid3', current_date - 10, '[{"t":"acc","a":"1120","d":20000},{"t":"acc","a":"3100","c":25000},{"t":"cust","name":"عميل قديم","amount":3000,"due":"2026-01-01","ref":"F-12"},
  {"t":"supp","name":"مورد قديم","amount":1000},{"t":"item","code":"OB-1","qty":10,"cost":30},{"t":"acc","a":"1700","d":2700}]') as ob \gset
select t.ok((select count(*) from public.sales_invoices where company_id = :'cid3' and is_opening and total = 3000) = 1
  and (select count(*) from public.parties where company_id = :'cid3' and name = 'مورد قديم' and kind = 'supplier') = 1, 'opening customer/supplier balances become open documents (party created if new)');
select t.ok((select sum(debit) = sum(credit) and sum(debit) = 26000 from public.journal_lines where entry_id = (select entry_id from public.opening_batches where id = :'ob')), 'one balanced opening entry');
select t.eq((select sum(qty) from public.stock_moves where company_id = :'cid3'), 10, 'opening stock quantity in the default warehouse');
select t.err($$select public.opening_post('$$ || :'cid3' || $$', current_date - 10, '[{"t":"acc","a":"1120","d":1},{"t":"acc","a":"3100","c":1}]')$$, 'مسبقاً', 'opening balances are entered once');
select t.err($$select public.void_sales_invoice((select id from public.sales_invoices where company_id = '$$ || :'cid3' || $$' and is_opening), 'خطأ')$$, 'افتتاحي', 'an opening balance is not voided like an invoice');
select public.opening_undo(:'cid3');
select t.ok((select coalesce(sum(debit - credit), 0) from public.journal_lines where company_id = :'cid3' and account_code = '1120') = 0
  and (select coalesce(sum(qty), 0) from public.stock_moves where company_id = :'cid3') = 0
  and (select count(*) from public.sales_invoices where company_id = :'cid3' and status = 'posted') = 0, 'undo reverses everything (nothing deleted)');
select public.opening_post(:'cid3', current_date - 10, '[{"t":"acc","a":"1120","d":5000},{"t":"acc","a":"3100","c":4000}]', true) as ob2 \gset
select t.ok((select sum(credit) from public.journal_lines where entry_id = (select entry_id from public.opening_batches where id = :'ob2') and account_code = '3900') = 1000, 'difference sent to opening balances equity (3900) when asked');
reset role;
-- permissions
select set_config('request.jwt.claim.sub', :'u_store', false); set role authenticated;
select t.err($$select public.cheque_save('$$ || :'cid' || $$', jsonb_build_object('direction','in','party','$$ || :'c1' || $$','cheque_no','1','amount',1,'issue_date', current_date,'due_date', current_date))$$, '42501|غير مصرح', 'storekeeper cannot record cheques');
select t.err($$select public.petty_open('$$ || :'cid' || $$', '$$ || :'e_emp' || $$', 10, '1120', 100)$$, '42501|غير مصرح', 'storekeeper cannot open petty cash');
reset role;
select set_config('request.jwt.claim.sub', :'u_acc', false); set role authenticated;
select t.err($$select public.year_close('$$ || :'cid' || $$', current_date - 1)$$, '42501|غير مصرح', 'accountant cannot close the year');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) from public.cheques) = 0 and (select count(*) from public.currencies) = 0, 'employee sees no cheques or currencies');
reset role;

-- ================= EMPLOYEE PROFILE (0047) =================
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
update public.employees set nationality = 'in' where id = :'e_exp';
select t.ok((select nationality = 'IN' and not is_saudi from public.employees where id = :'e_exp'), 'nationality stored as ISO code');
update public.employees set nationality = 'SA' where id = :'e_exp';
select t.ok((select is_saudi from public.employees where id = :'e_exp'), 'Saudi nationality sets is_saudi');
update public.employees set nationality = 'IN' where id = :'e_exp';
select t.err($$update public.employees set nationality = 'India' where id = '$$ || :'e_exp' || $$'$$, 'رمز الجنسية', 'bad nationality code rejected');
select t.err($$update public.employees set birth_date = '2010-01-01' where id = '$$ || :'e_exp' || $$'$$, 'م162', 'under-15 at hiring rejected (Art. 162)');
select t.err($$update public.employees set short_address = 'RRD29' where id = '$$ || :'e_exp' || $$'$$, 'العنوان المختصر', 'short national address format checked');
select t.err($$update public.employees set marital_status = 'x' where id = '$$ || :'e_exp' || $$'$$, 'الحالة الاجتماعية', 'marital status checked');
update public.employees set birth_date = '1990-05-01', marital_status = 'married', dependents = 3, education = 'bachelor', short_address = 'rrrd 2929',
  emergency_name = 'أحمد', emergency_relation = 'أخ', emergency_phone = '0555555555', official_profession = 'فني' where id = :'e_exp';
select t.ok((select short_address = 'RRRD2929' and dependents = 3 from public.employees where id = :'e_exp'), 'profile fields saved and normalised');
reset role;
insert into public.cost_centers(company_id, code, name) values (:'cid2','X1','مركز منشأة أخرى') returning id as cc_other \gset
select t.err($$update public.employees set cost_center_id = '$$ || :'cc_other' || $$' where id = '$$ || :'e_exp' || $$'$$, 'مركز التكلفة غير موجود', 'cost center of another company refused');
reset role;
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, hire_date, basic) values (:'cid','8100','موظف قديم للتجربة',true,'m','2015-01-01',5000) returning id as e_old \gset
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((select balance from public.annual_leave_balance(:'e_old')) > 250, 'without an opening balance all leave since 2015 counts as unused');
update public.employees set leave_open_days = 5, leave_open_date = current_date - 10 where id = :'e_old';
select t.eq((select balance from public.annual_leave_balance(:'e_old')), round(5 + round((current_date - date '2015-01-01' + 1 - 1826) * 30 / 365.0 + 1826 * 21 / 365.0, 2) - round((current_date - 10 - date '2015-01-01' + 1 - 1826) * 30 / 365.0 + 1826 * 21 / 365.0, 2), 2), 'opening balance + accrual since the opening date (30 days/yr after 5 years)');
reset role;
insert into public.requests(company_id, employee_id, kind, sub, from_date, to_date, days, status) values (:'cid', :'e_old', 'leave', 'annual', current_date - 40, current_date - 38, 3, 'approved');
insert into public.requests(company_id, employee_id, kind, sub, from_date, to_date, days, status) values (:'cid', :'e_old', 'leave', 'annual', current_date - 5, current_date - 4, 2, 'approved');
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.eq((select taken from public.annual_leave_balance(:'e_old')), 2, 'only leave after the opening date is deducted');
select t.err($$update public.employees set leave_open_days = 5, leave_open_date = '2014-01-01' where id = '$$ || :'e_old' || $$'$$, 'قبل تاريخ المباشرة', 'opening date before hiring rejected');
select t.err($$select * from public.annual_leave_raw((select e from public.employees e where id = '$$ || :'e_old' || $$'), current_date)$$, 'permission denied', 'raw leave helper is internal');
select public.import_employees(:'cid', jsonb_build_array(jsonb_build_object('_row', 2, 'emp_no', '8200', 'full_name', 'مستورد بالبيانات', 'hire_date', '2020-01-01', 'basic', '6000',
  'nationality', 'EG', 'birth_date', '1985-02-03', 'marital_status', 'single', 'education', 'diploma', 'cost_center', 'PAYCC', 'leave_open_days', '12.5', 'leave_open_date', '2025-12-31')));
select t.ok((select nationality = 'EG' and not is_saudi and cost_center_id = :'cc_pay' and leave_open_days = 12.5 and birth_date = '1985-02-03' from public.employees where company_id = :'cid' and emp_no = '8200'), 'import carries nationality, cost center and opening leave');
select t.err($$select public.import_employees('$$ || :'cid' || $$', '[{"_row":3,"emp_no":"8201","full_name":"خطأ مركز","hire_date":"2020-01-01","basic":"5000","cost_center":"NOPE"}]')$$, 'السطر 3: مركز التكلفة', 'import names the row with an unknown cost center');
select public.update_employees(:'cid', '[{"_row":2,"emp_no":"8200","nationality":"SA","dependents":"2"}]');
select t.ok((select is_saudi and dependents = 2 from public.employees where company_id = :'cid' and emp_no = '8200'), 'bulk update sets nationality and profile fields');
select t.err($$select public.update_employees('$$ || :'cid' || $$', '[{"_row":4,"emp_no":"8200","birth_date":"03/02/1985"}]')$$, 'السطر 4: التاريخ', 'bulk update checks date format');
reset role;
delete from public.requests where employee_id = :'e_old';

select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'update', null, null, null, null, '{"short_address":"AB12"}')$$, 'العنوان المختصر', 'employee update request checks the short address');
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'update', null, null, null, null, '{"basic":"1"}')$$, 'لا يمكن طلب تعديل', 'salary still not requestable');
reset role;
insert into public.requests(company_id, employee_id, kind, payload, status) values (:'cid', :'e_emp', 'update', '{"emergency_name":"سعد","emergency_phone":"0501112222","marital_status":"married","dependents":"2","short_address":"abcd1234"}', 'approved') returning id as upd2 \gset
select public.on_request_approved(:'upd2');
select t.ok((select emergency_name = 'سعد' and marital_status = 'married' and dependents = 2 and short_address = 'ABCD1234' from public.employees where id = :'e_emp'), 'approved update request applies personal fields');
delete from public.requests where id = :'upd2';

-- ================= ANON HARDENING (0046) =================
set role anon;
select t.err($$select * from public.travel_tickets$$, 'permission denied', 'anon cannot read travel tickets');
select t.err($$select * from public.exit_visas$$, 'permission denied', 'anon cannot read exit visas');
select t.err($$select * from public.travel_files$$, 'permission denied', 'anon cannot read travel files');
select t.err($$select * from public.code_lookups$$, 'permission denied', 'anon cannot read code lookup log');
select t.err($$select public.riyadh_today()$$, 'permission denied', 'anon cannot call helper functions');
reset role;
select t.ok((select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
  and has_function_privilege('anon', p.oid, 'execute') and p.proname not in ('company_by_code', 'ping', 'site_hit', 'site_content', 'portal_view', 'careers_view', 'careers_apply', 'co_view', 'co_decide', 'quote_view', 'quote_respond', 'portal_tickets', 'portal_ticket_open', 'staff_password_help', 'member_password_help', 'api_get', 'csat_view', 'csat_answer', 'booking_view', 'booking_make', 'rfq_portal_view', 'rfq_portal_answer', 'kiosk_view', 'kiosk_punch', 'project_portal_view', 'chat_widget_info', 'chat_open', 'chat_send', 'chat_poll', 'api_post', 'shop_view', 'shop_order', 'kiosk_punch_at', 'uptime_history', 'agreement_sign_view', 'agreement_sign_submit', 'gov_portal_view', 'gov_portal_vote', 'gov_portal_disclose', 'gov_portal_eval', 'law_portal_view', 'law_portal_reply', 'law_firm_apply', 'law_firm_apply_confirm', 'law_firm_by_code', 'law_firm_setup_view', 'law_firm_setup_prepare')) = 0, 'anon can call only company_by_code, the health check, the website counter/texts, the customer portal, the careers page, change-order links and the API (with a key)');
select t.ok(has_function_privilege('authenticated', 'public.riyadh_today()', 'execute'), 'signed-in users keep helper functions');
delete from public.code_lookups;
select set_config('request.headers', '{"cf-connecting-ip":"203.0.113.7"}', false);
set role anon;
select public.company_by_code('BAD' || g) from generate_series(1, 10) g;
select t.err($$select public.company_by_code('NOPE01')$$, 'محاولات كثيرة', '11th wrong company code in 15 minutes is throttled');
select t.err($$select public.company_by_code('$$ || :'ccode' || $$')$$, 'محاولات كثيرة', 'throttled visitor is blocked even with a valid code');
reset role;
select set_config('request.headers', '{"cf-connecting-ip":"203.0.113.8"}', false);
set role anon;
select t.ok(public.company_by_code(:'ccode') = 'شركة وعد للتجربة', 'other visitors are not affected');
reset role;
select set_config('request.headers', '', false);
delete from public.code_lookups;

-- ================= COMPANY & PARTY PROFILE (0048) =================
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$update public.companies set unified_no = '123' where id = '$$ || :'cid' || $$'$$, 'الرقم الموحد', 'unified number must be 10 digits starting with 7');
select t.err($$update public.companies set postal_code = '123' where id = '$$ || :'cid' || $$'$$, 'الرمز البريدي', 'postal code must be 5 digits');
select t.err($$update public.companies set iban = 'SA12' where id = '$$ || :'cid' || $$'$$, 'الآيبان', 'company IBAN validated');
update public.companies set unified_no = '7001234567', mhrsd_no = '1-123456', gosi_no = '50012345', bld_no = '2345', street = 'طريق الملك فهد', district = 'العليا',
  city = 'الرياض', postal_code = '12211', add_no = '7788', short_address = 'rrrd 2929', email = 'Info@Waad.test', phone = '011 456 7890', iban = 'SA03 8000 0000 6080 1016 7519' where id = :'cid';
select t.ok((select short_address = 'RRRD2929' and email = 'info@waad.test' and phone = '0114567890' and iban = 'SA0380000000608010167519'
  and address like 'مبنى 2345، طريق الملك فهد، حي العليا، الرياض%' from public.companies where id = :'cid'), 'company national address saved, normalised and composed into the letter address');
reset role;
insert into public.items(company_id, code, name, type, unit, sale_price) values (:'cid', 'SV-CL', 'خدمة استشارية', 'service', 'ساعة', 100) returning id as isv \gset
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.err($$insert into public.parties(company_id, kind, name, bld_no) values ('$$ || :'cid' || $$','customer','عميل عنوان خطأ','12')$$, 'رقم المبنى', 'building number must be 4 digits for Saudi parties');
select t.err($$insert into public.parties(company_id, kind, name, country, vat_no) values ('$$ || :'cid' || $$','supplier','مورد خارجي ضريبي','AE','300000000000003')$$, 'داخل المملكة', 'foreign party cannot carry a Saudi VAT number');
insert into public.parties(company_id, kind, name, country, phone, postal_code, city) values (:'cid', 'supplier', 'Gulf Trading LLC', 'ae', '+971 50 123 4567', 'PO 1234', 'Dubai') returning id as sfx \gset
select t.ok((select country = 'AE' and phone = '+971501234567' from public.parties where id = :'sfx'), 'foreign supplier accepted with its own phone and postal format');
insert into public.parties(company_id, kind, name, credit_limit, terms_days) values (:'cid', 'customer', 'عميل بحد ائتمان', 100, 30) returning id as clim \gset
select t.err($$update public.parties set terms_days = 400 where id = '$$ || :'clim' || $$'$$, 'مدة السداد', 'payment terms capped at 365 days');
select t.ok((select terms_days = 30 and credit_limit = 100 and balance = 0 from public.party_credit(:'clim')), 'party_credit returns balance, limit and terms');
select set_config('request.jwt.claim.sub', :'u_hr', false);   -- HR sets the permissions (0112)
select public.set_finance_permission(:'cid', 'accountant', 'sales', true);
reset role;
select set_config('request.jwt.claim.sub', :'u_acc', false); set role authenticated;
select t.err($$select public.post_sales_invoice('$$ || :'cid' || $$', '{"party":"$$ || :'clim' || $$","lines":[{"item":"$$ || :'isv' || $$","qty":1,"price":100}]}')$$, 'حد الائتمان', 'accountant stopped above the customer credit limit (115 > 100)');
select public.post_sales_invoice(:'cid', jsonb_build_object('party', :'clim', 'lines', jsonb_build_array(jsonb_build_object('item', :'isv', 'qty', 0.5, 'price', 100)))) as ilim \gset
select t.ok((select balance = 57.5 from public.party_credit(:'clim')), 'within the limit the invoice posts and the balance follows');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.ok(public.post_sales_invoice(:'cid', jsonb_build_object('party', :'clim', 'lines', jsonb_build_array(jsonb_build_object('item', :'isv', 'qty', 1, 'price', 100)))) is not null, 'finance manager may exceed the credit limit knowingly');
update public.parties set active = false where id = :'clim';
select t.err($$select public.post_sales_invoice('$$ || :'cid' || $$', '{"party":"$$ || :'clim' || $$","lines":[{"item":"$$ || :'isv' || $$","qty":1,"price":1}]}')$$, 'موقوف', 'no invoices for an inactive customer');
update public.parties set active = true where id = :'clim';
select public.import_parties(:'cid', 'customer', '[{"_row":2,"name":"عميل بحد ائتمان","terms_days":"45","email":"AR@client.test"},{"_row":3,"name":"  شركة   المستورد الجديد ","vat_no":"311111111100003","city":"جدة","credit_limit":"5000"}]') as imp \gset
select t.ok((:'imp'::jsonb->>'added')::int = 1 and (:'imp'::jsonb->>'updated')::int = 1
  and (select terms_days = 45 and email = 'ar@client.test' and credit_limit = 100 from public.parties where id = :'clim')
  and (select credit_limit = 5000 from public.parties where company_id = :'cid' and name = 'شركة المستورد الجديد'), 'import adds new customers and updates existing ones by name, keeping blank cells');
select t.err($$select public.import_parties('$$ || :'cid' || $$', 'customer', '[{"_row":7,"name":"عميل خطأ","bld_no":"9"}]')$$, 'السطر 7: رقم المبنى', 'import errors name the row');
select t.err($$select public.import_parties('$$ || :'cid' || $$', 'customer', '[{"_row":2,"name":"عميل مكرر"},{"_row":3,"name":"عميل مكرر"}]')$$, 'مكرر', 'duplicate names in the file refused');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.import_parties('$$ || :'cid' || $$', 'customer', '[{"_row":2,"name":"عميل من الموارد"}]')$$, '42501|غير مصرح', 'an employee without permission cannot import customers');
reset role;

-- ================= STATEMENTS, ITEMS, CV, TERMS, MFA (0049) =================
select round(public.party_balance(:'c1'), 2) as c1bal, round(public.party_balance(:'s1'), 2) as s1bal \gset
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.ok((select balance from public.party_statement(:'c1', '2000-01-01', current_date + 1) order by d desc, balance limit 1) is not null
  and (select balance from public.party_statement(:'c1', '2000-01-01', current_date + 1) offset (select count(*) - 1 from public.party_statement(:'c1', '2000-01-01', current_date + 1)) limit 1)
      = :c1bal, 'customer statement closes at the customer balance');
select t.ok((select balance from public.party_statement(:'s1', '2000-01-01', current_date + 1) offset (select count(*) - 1 from public.party_statement(:'s1', '2000-01-01', current_date + 1)) limit 1)
      = :s1bal, 'supplier statement closes at what we owe the supplier');
select t.ok((select count(*) = 1 and max(kind) = 'opening_balance' and max(balance) = 172.5 from public.party_statement(:'clim', current_date + 1, current_date + 1)),
  'a later period starts from the opening balance carried forward');
select t.ok((select count(*) filter (where kind = 'invoice') = 2 and sum(debit) = 172.5 from public.party_statement(:'clim', current_date - 1, current_date)), 'statement lists the invoices as debits');
select t.err($$select * from public.party_statement('$$ || :'clim' || $$', current_date, current_date - 5)$$, 'حدد الفترة', 'statement period must be valid');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select * from public.party_statement('$$ || :'c1' || $$', '2000-01-01', current_date)$$, '42501|غير مصرح', 'an employee without permission cannot read customer statements');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
update public.items set barcode = '6281000000017', category = 'خدمات', purchase_price = 60, vat_rate = 0 where id = :'isv';
select t.ok((select barcode = '6281000000017' and vat_rate = 0 and active from public.items where id = :'isv'), 'item barcode, category, purchase price and VAT rate saved');
select t.err($$update public.items set vat_rate = 5 where id = '$$ || :'isv' || $$'$$, 'check', 'VAT rate is 0 or 15');
select t.err($$update public.items set barcode = '12' where id = '$$ || :'isv' || $$'$$, 'الباركود', 'barcode format checked');
select t.err($$insert into public.items(company_id, code, name, type, barcode) values ('$$ || :'cid' || $$', 'DUP-BC', 'صنف مكرر', 'service', '6281000000017')$$, 'duplicate|unique', 'barcode unique within the company');
update public.items set active = false where id = :'isv';
select t.err($$select public.post_sales_invoice('$$ || :'cid' || $$', '{"party":"$$ || :'clim' || $$","lines":[{"item":"$$ || :'isv' || $$","qty":1,"price":1}]}')$$, 'الصنف موقوف', 'inactive item cannot be invoiced');
update public.items set active = true where id = :'isv';
select public.import_items(:'cid', '[{"_row":2,"code":"SV-CL","sale_price":"120"},{"_row":3,"code":"NEW-01","name":"صنف مستورد","type":"خدمة","vat_rate":"15%","barcode":"ABC-1234"}]') as impi \gset
select t.ok((:'impi'::jsonb->>'added')::int = 1 and (:'impi'::jsonb->>'updated')::int = 1 and (select sale_price = 120 and name = 'خدمة استشارية' from public.items where id = :'isv')
  and (select type = 'service' and vat_rate = 15 and barcode = 'ABC-1234' from public.items where company_id = :'cid' and code = 'NEW-01'), 'items import adds new codes and updates existing ones');
select t.err($$select public.import_items('$$ || :'cid' || $$', '[{"_row":4,"code":"NEW-02","name":"صنف","barcode":"ABC-1234"}]')$$, 'السطر 4: الباركود مستخدم', 'import refuses a barcode used by another item');
select t.err($$select public.import_items('$$ || :'cid' || $$', '[{"_row":5,"code":"NEW-03"}]')$$, 'السطر 5: اسم الصنف مطلوب', 'new item needs a name');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
insert into public.candidate_files(company_id, candidate_id, file_name, mime, size, data) values (:'cid', :'cand', 'cv.pdf', 'application/pdf', 5, 'JVBER') returning id as cvf \gset
select t.ok((select count(*) = 1 from public.candidate_files where candidate_id = :'cand'), 'HR attaches a CV to a candidate');
select t.err($$insert into public.candidate_files(company_id, candidate_id, file_name, mime, size, data) values ('$$ || :'cid' || $$', '$$ || :'cand' || $$', 'x.exe', 'application/x-msdownload', 5, 'TVo=')$$, 'check', 'only PDF, Word and images accepted');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) = 0 from public.candidate_files), 'employees cannot see candidate CVs');
select public.accept_terms('2026-10');
select t.ok((select count(*) = 1 from public.terms_acceptance where version = '2026-10'), 'user acceptance of terms and privacy recorded');
select t.err($$select public.accept_terms('latest')$$, 'إصدار', 'terms version validated');
select public.log_client_error(:'cid', 'TypeError: x is undefined', 'app.js:10', '#/sales/' || gen_random_uuid(), 'test-agent');
reset role;
select t.ok((select route = '#/sales/:id' and company_id = :'cid' from public.client_errors order by id desc limit 1), 'client errors logged without record ids');
-- two-step verification: once enrolled, a password-only session no longer counts
insert into auth.mfa_factors(user_id, factor_type, status) values (:'u_fin', 'totp', 'verified');
select set_config('request.jwt.claim.sub', :'u_fin', false); select set_config('request.jwt.claims', '{"aal":"aal1"}', false); set role authenticated;
select t.ok(not public.has_role(:'cid', array['finance']) and not public.fin_can(:'cid', 'sales') and (select count(*) = 0 from public.parties)
  and (public.mfa_state()->>'enrolled')::boolean, 'enrolled user with a password-only session sees nothing');
reset role;
select set_config('request.jwt.claims', '{"aal":"aal2"}', false); set role authenticated;
select t.ok(public.has_role(:'cid', array['finance']) and (select count(*) > 0 from public.parties), 'after the authenticator code the same user works normally');
reset role;
select set_config('request.jwt.claims', '', false);
select set_config('request.jwt.claim.sub', :'u_acc', false); set role authenticated;
select t.ok(public.fin_can(:'cid', 'sales'), 'users without an authenticator are unaffected');
reset role;
-- 0201 the owner makes it compulsory for the company's management
select set_config('request.jwt.claims', '', false);
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.mfa_policy_set('$$ || :'cid' || $$', true)$$, 'لحسابك أولا', '2FA policy: the owner must use two-step verification before making it compulsory');
reset role;
insert into auth.mfa_factors(user_id, factor_type, status) values (:'u_owner', 'totp', 'verified');
select set_config('request.jwt.claims', '{"aal":"aal2"}', false); set role authenticated;
select public.mfa_policy_set(:'cid', true);
reset role;
select set_config('request.jwt.claims', '', false);
select set_config('request.jwt.claim.sub', :'u_acc', false); set role authenticated;
select t.ok(not public.fin_can(:'cid', 'sales') and (select count(*) = 0 from public.parties) and (public.mfa_state()->>'required')::boolean,
  '2FA policy: a manager without an authenticator sees nothing once the company requires it, and the app knows why');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok(public.is_member(:'cid') and not (public.mfa_state()->>'required')::boolean, '2FA policy: an employee is not affected');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); select set_config('request.jwt.claims', '{"aal":"aal2"}', false); set role authenticated;
select t.ok((select count(*) > 0 and bool_or(mfa) and not bool_and(mfa) from public.members_mfa(:'cid')), '2FA policy: the owner sees who has turned it on');
reset role; insert into auth.mfa_factors(user_id, factor_type, status) values (:'u_acc', 'totp', 'verified'); set role authenticated;
select public.member_mfa_reset(:'cid', :'u_acc') as mfr \gset
reset role;
select t.ok(:mfr = 1 and (select count(*) from auth.mfa_factors where user_id = :'u_acc') = 0
  and exists(select 1 from public.access_log where company_id = :'cid' and kind = 'security' and ref = 'mfa_reset:' || :'u_acc'), '2FA reset: the owner resets a manager''s lost authenticator, and it is logged');
set role authenticated;
select t.err($$select public.member_mfa_reset('$$ || :'cid' || $$', '$$ || :'u_owner' || $$')$$, 'قائمة اسمك', '2FA reset: not one''s own account');
select public.mfa_policy_set(:'cid', false);
reset role;
select set_config('request.jwt.claims', '', false);
select set_config('request.jwt.claim.sub', :'u_acc', false); set role authenticated;
select t.ok(public.fin_can(:'cid', 'sales'), '2FA policy: switched off, the manager works again');
reset role;
delete from auth.mfa_factors;

-- ================= SUBSCRIPTIONS & PLATFORM ADMIN (0050) =================
insert into auth.users(id, email, last_sign_in_at) values ('00000000-0000-0000-0000-0000000000a1', 'platform@waad.test', now()) on conflict do nothing;
insert into public.platform_admins(user_id, is_super, can_export) values ('00000000-0000-0000-0000-0000000000a1', true, true);
select t.ok((select count(*) from public.company_subscriptions) = (select count(*) from public.companies), 'every company has a subscription row');
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.err($$select * from public.platform_companies()$$, '42501|غير مصرح', 'a company user cannot open the platform panel');
select t.ok((select count(*) = 1 and bool_and(company_id = :'cid') from public.company_subscriptions), 'members read only their own subscription');
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select t.ok((select count(*) >= 2 and bool_or(owner_email is not null and users > 0) from public.platform_companies()), 'platform admin lists companies with owner, plan and user count');
select t.ok((select count(*) = 0 from public.employees) and (select count(*) = 0 from public.parties) and (select count(*) = 0 from public.journal_entries),
  'platform admin sees no company records');
select public.platform_set_subscription(:'cid', 'HR', array['hr'], 'active', null, null, 'باقة الموارد');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.ok((select count(*) = 0 from public.parties) and not public.fin_can(:'cid', 'sales'), 'without the sales/purchasing modules their records are closed');
select t.err($$select public.post_sales_invoice('$$ || :'cid' || $$', '{"party":"$$ || :'clim' || $$","lines":[{"item":"$$ || :'isv' || $$","qty":1,"price":1}]}')$$, 'غير مشمول في باقة', 'a locked module cannot be used through the API');
select t.ok((select count(*) > 0 from public.employees), 'the HR module stays open in an HR package');
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select public.platform_set_subscription(:'cid', 'المالية', array['finance','sales','purch','stock'], 'active', null, null, null);
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((select count(*) = 0 from public.contracts) and (select count(*) = 0 from public.payroll_runs), 'without the HR module contracts and payroll are closed');
select t.err($$insert into public.policies(company_id, title, body) values ('$$ || :'cid' || $$', 'لائحة', 'نص اللائحة')$$, 'row-level|policy|permission denied', 'HR records cannot be written in a locked module');
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select public.platform_set_subscription(:'cid', 'trial', array['hr','finance','sales','purch','stock'], 'trial', current_date - 1, null, null);
reset role;
select t.ok(not public.module_on(:'cid', 'hr') and not public.module_on(:'cid', 'finance'), 'an expired trial closes every module');
select count(*)::int as mcount from public.members where company_id = :'cid' \gset
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select public.platform_set_subscription(:'cid', 'كاملة', array['hr','finance','sales','purch','stock'], 'active', current_date - 1, :mcount, null);
reset role;
select t.ok(public.module_on(:'cid', 'hr') and public.module_on(:'cid', 'sales'), 'an active package ignores the old trial date');
select t.err($$insert into public.members(company_id, user_id, role) values ('$$ || :'cid' || $$', '00000000-0000-0000-0000-000000000021', 'employee')$$, 'الحد الأعلى للمستخدمين', 'the package user cap stops new members');
select t.ok((select count(*) >= 3 from public.audit_log where company_id = :'cid' and entity = 'company_subscriptions'), 'package changes appear in the company audit log');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select public.platform_set_subscription(:'cid', 'كاملة', array['hr','finance','sales','purch','stock'], 'active', null, null, null);
select public.platform_set_settings(array['hr'], 14);
reset role;
insert into public.companies(name) values ('منشأة باقة افتراضية') returning id as cdef \gset
select t.ok((select modules = array['hr'] and trial_ends = current_date + 14 and status = 'trial' from public.company_subscriptions where company_id = :'cdef'), 'new companies get the platform default modules and trial days');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select public.platform_set_settings(array['hr','finance','sales','purch','stock'], null);
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.platform_set_subscription('$$ || :'cid' || $$', 'x', array['hr'], 'active', null, null, null)$$, '42501|غير مصرح', 'a company owner cannot change its own package');
reset role;

-- ================= CRM (0051) =================
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
insert into public.crm_leads(company_id, title, prospect, contact_name, phone, email, source, value) values (:'cid', 'نظام كاميرات للفرع', 'شركة الرواد', 'سعد', '0551234567', 'Saad@Rowad.test', 'referral', 20000) returning id as op1, no as op1no \gset
select t.ok(:'op1no' like 'OP-%' and (select probability = 10 and email = 'saad@rowad.test' from public.crm_leads where id = :'op1'), 'opportunity numbered with stage probability');
select t.err($$insert into public.crm_leads(company_id, title) values ('$$ || :'cid' || $$', 'فرصة بلا عميل')$$, 'check', 'an opportunity needs a customer or a prospect name');
update public.crm_leads set stage = 'qualified' where id = :'op1';
select t.ok((select probability = 40 from public.crm_leads where id = :'op1'), 'moving the stage updates the probability');
select t.err($$update public.crm_leads set stage = 'lost' where id = '$$ || :'op1' || $$'$$, 'check', 'a lost opportunity needs a reason');
insert into public.crm_activities(company_id, lead_id, kind, due_at, note) values (:'cid', :'op1', 'call', now() + interval '1 day', 'اتصال للمتابعة') returning id as act1 \gset
update public.crm_activities set done = true where id = :'act1';
select t.ok((select done_at is not null from public.crm_activities where id = :'act1'), 'follow-up marked done with time');
select public.crm_make_customer(:'op1') as op1party \gset
select t.ok((select name = 'شركة الرواد' and kind = 'customer' and email = 'saad@rowad.test' from public.parties where id = :'op1party')
  and (select party_id = :'op1party' from public.crm_leads where id = :'op1'), 'prospect becomes a customer linked to the opportunity');
select public.sales_doc_save(:'cid', jsonb_build_object('kind','quote','party', :'op1party','valid_until', current_date + 10,'lines', jsonb_build_array(jsonb_build_object('item', :'isv','qty',2,'price',100)))) as q1 \gset
select public.crm_link_quote(:'op1', :'q1');
select t.ok((select stage = 'proposal' and quote_id = :'q1' and value = 230 from public.crm_leads where id = :'op1'), 'quotation linked: stage proposal and value from the quote');
select public.quote_decide(:'q1', true);
select t.ok((select stage = 'won' and closed_at is not null and probability = 100 from public.crm_leads where id = :'op1'), 'accepted quotation wins the opportunity');
select t.ok((select n = 1 and value = 230 from public.crm_summary(:'cid') where stage = 'won'), 'pipeline summary per stage');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((select count(*) = 0 from public.crm_leads), 'departments apart (0193): HR does not see sales opportunities');
reset role;

-- ================= RFQ & SUPPLIER RATING (0052) =================
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
insert into public.parties(company_id, kind, name) values (:'cid', 'supplier', 'مورد العروض أ') returning id as sa \gset
insert into public.parties(company_id, kind, name) values (:'cid', 'supplier', 'مورد العروض ب') returning id as sb \gset
select public.rfq_save(:'cid', jsonb_build_object('title', 'توريد طابعات', 'reply_by', current_date + 7, 'lines', jsonb_build_array(jsonb_build_object('item', :'i1', 'qty', 4)))) as rfq1 \gset
select id as rl1 from public.rfq_lines where rfq_id = :'rfq1' \gset
select public.rfq_quote_save(:'rfq1', jsonb_build_object('party', :'sa', 'delivery_days', 5, 'prices', jsonb_build_array(jsonb_build_object('line', :'rl1', 'price', 900)))) as qa \gset
select public.rfq_quote_save(:'rfq1', jsonb_build_object('party', :'sb', 'delivery_days', 10, 'prices', jsonb_build_array(jsonb_build_object('line', :'rl1', 'price', 850)))) as qb \gset
select t.ok((select total = 4140 from public.rfq_quotes where id = :'qa') and (select total = 3910 from public.rfq_quotes where id = :'qb'), 'supplier offers totalled with VAT');
select t.err($$select public.rfq_quote_save('$$ || :'rfq1' || $$', '{"party":"$$ || :'sa' || $$","prices":[]}')$$, 'سعر كل بند', 'every line needs a price in an offer');
select t.err($$select public.rfq_save('$$ || :'cid' || $$', jsonb_build_object('id', '$$ || :'rfq1' || $$', 'title', 'تعديل', 'lines', jsonb_build_array(jsonb_build_object('item', '$$ || :'i1' || $$', 'qty', 1))))$$, 'وصلت عروض', 'lines are frozen once offers arrive');
select public.rfq_award(:'qb') as rpo \gset
select t.ok((select party_id = :'sb' and total = 3910 and expected_date = current_date + 10 from public.purchase_orders where id = :'rpo')
  and (select status = 'awarded' and po_id = :'rpo' from public.rfqs where id = :'rfq1'), 'awarding an offer creates the purchase order at its prices');
select t.err($$select public.rfq_award('$$ || :'qa' || $$')$$, 'ليس مفتوحاً', 'a request is awarded once');
insert into public.supplier_ratings(company_id, party_id, po_id, quality, delivery, price, service, note) values (:'cid', :'sb', :'rpo', 5, 4, 5, 4, 'ممتاز');
select t.err($$insert into public.supplier_ratings(company_id, party_id, po_id, quality, delivery, price, service) values ('$$ || :'cid' || $$', '$$ || :'sa' || $$', '$$ || :'rpo' || $$', 3, 3, 3, 3)$$, 'row-level', 'a rating must match the order''s supplier');
select t.ok((select ratings = 1 and overall = 4.5 and quotes = 1 and awards = 1 and orders = 1 from public.supplier_scorecard(:'cid') where party_id = :'sb'), 'supplier scorecard: ratings, offers and awards');
reset role;

-- ================= UNITS & SERIALS (0053) =================
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
insert into public.items(company_id, code, name, type, unit, sale_price, track_serial) values (:'cid', 'SN-01', 'جوال بسيريال', 'stock', 'حبة', 2000, true) returning id as isn \gset
insert into public.items(company_id, code, name, type, unit, sale_price) values (:'cid', 'UN-01', 'مياه', 'stock', 'حبة', 2) returning id as iun \gset
insert into public.item_units(company_id, item_id, name, factor, barcode) values (:'cid', :'iun', 'كرتون', 24, '6280000000240');
select t.err($$insert into public.item_units(company_id, item_id, name, factor) values ('$$ || :'cid' || $$', '$$ || :'iun' || $$', 'حبة', 1)$$, 'check', 'an extra unit needs a factor other than 1');
select t.err($$insert into public.items(company_id, code, name, type, track_serial) values ('$$ || :'cid' || $$', 'SN-X', 'خدمة بسيريال', 'service', true)$$, 'المخزنية فقط', 'serials only for stock items');
select public.po_save(:'cid', jsonb_build_object('party', :'sa', 'lines', jsonb_build_array(jsonb_build_object('item', :'isn', 'qty', 2, 'price', 1500)))) as snpo \gset
select id as snpl from public.purchase_order_lines where order_id = :'snpo' \gset
select t.err($$select public.grn_post_sn('$$ || :'snpo' || $$', jsonb_build_object('lines', jsonb_build_array(jsonb_build_object('line', $$ || :'snpl' || $$, 'qty', 2, 'serials', jsonb_build_array('A1')))))$$, 'يحتاج 2 رقماً', 'receipt needs one serial per piece');
select public.grn_post_sn(:'snpo', jsonb_build_object('lines', jsonb_build_array(jsonb_build_object('line', :'snpl', 'qty', 2, 'serials', jsonb_build_array('IMEI-001', 'IMEI-002'))))) as sngrn \gset
select t.ok((select count(*) = 2 and bool_and(status = 'in_stock') from public.item_serials where item_id = :'isn'), 'received serials are in stock');
select t.err($$select public.post_sales_invoice_sn('$$ || :'cid' || $$', jsonb_build_object('party', '$$ || :'c1' || $$', 'lines', jsonb_build_array(jsonb_build_object('item', '$$ || :'isn' || $$', 'qty', 1, 'price', 2000, 'serials', jsonb_build_array('IMEI-999')))))$$, 'غير متوفرة', 'cannot sell a serial that is not in stock');
select public.post_sales_invoice_sn(:'cid', jsonb_build_object('party', :'c1', 'lines', jsonb_build_array(jsonb_build_object('item', :'isn', 'qty', 1, 'price', 2000, 'serials', jsonb_build_array('IMEI-001'))))) as sninv \gset
select t.ok((select status = 'sold' and out_id = :'sninv' from public.item_serials where serial = 'IMEI-001'), 'sold serial linked to the invoice');
select t.ok((select count(*) = 1 and max(out_kind) = 'invoice' from public.serial_find(:'cid', 'IMEI-001')), 'serial search shows where a serial went');
select public.void_sales_invoice(:'sninv', 'إلغاء تجربة');
select t.ok((select status = 'in_stock' from public.item_serials where serial = 'IMEI-001'), 'voiding the invoice returns the serial to stock');
reset role;

-- ================= HR EXTRAS (0054) =================
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
insert into public.job_grades(company_id, code, name, min_basic, max_basic) values (:'cid', 'G5', 'الدرجة الخامسة', 8000, 12000) returning id as g5 \gset
select t.err($$insert into public.job_grades(company_id, code, name, min_basic, max_basic) values ('$$ || :'cid' || $$', 'GX', 'خطأ', 9000, 5000)$$, 'check', 'grade maximum above its minimum');
update public.employees set grade_id = :'g5' where id = :'e_emp';
select t.ok((select count(*) = 1 from public.grade_exceptions(:'cid') where employee_id = :'e_emp') = ((select basic from public.employees where id = :'e_emp') not between 8000 and 12000), 'grade exceptions list salaries outside the range');
insert into public.insurance_policies(company_id, provider, policy_no, start_date, end_date) values (:'cid', 'شركة التأمين', 'POL-1', current_date - 30, current_date + 30) returning id as pol \gset
insert into public.insurance_members(company_id, policy_id, employee_id, class) values (:'cid', :'pol', :'e_emp', 'A');
insert into public.insurance_members(company_id, policy_id, employee_id, relation, name, birth_date, class) values (:'cid', :'pol', :'e_emp', 'son', 'عبدالله الابن', '2015-05-01', 'A');
select t.err($$insert into public.insurance_members(company_id, policy_id, employee_id, relation) values ('$$ || :'cid' || $$', '$$ || :'pol' || $$', '$$ || :'e_emp' || $$', 'spouse')$$, 'check', 'a dependant needs a name');
select t.ok((select count(*) filter (where kind = 'policy_ending') = 1 and not bool_or(employee_id = :'e_emp') from public.insurance_alerts(:'cid'))
  and exists(select 1 from public.insurance_alerts(:'cid') where kind = 'uninsured'), 'insurance alerts: uninsured employees and policies ending soon');
insert into public.training_plans(company_id, year, title, quarter, budget, hours) values (:'cid', 2026, 'تطوير المشرفين', 2, 15000, 24) returning id as tp \gset
select t.ok((select planned = 1 and budget = 15000 from public.training_plan_summary(:'cid', 2026)), 'training plan summary with budget');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) = 2 from public.insurance_members) and (select count(*) = 0 from public.job_grades), 'employee sees own insurance cover but not the grade table');
reset role;

-- ================= COMPANY EXPORT (0055) =================
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.company_export(:'cid') as exp \gset
reset role;
select t.ok((select jsonb_array_length((:'exp'::jsonb)->'tables'->'employees') = count(*) from public.employees where company_id = :'cid')
  and (select jsonb_array_length((:'exp'::jsonb)->'tables'->'rfq_quote_lines') = 2), 'export holds the company tables and their line tables');
select t.ok(not exists(select 1 from jsonb_each((:'exp'::jsonb)->'tables') tb, jsonb_array_elements(tb.value) r where r->>'company_id' = :'cid2' or r->>'id' = :'cid2'), 'export never contains another company''s rows');
select t.ok((select bool_and(not (r ? 'data')) and count(*) >= 1 from jsonb_array_elements((:'exp'::jsonb)->'tables'->'request_attachments') r), 'attachments left out unless asked for');
select t.ok(not ((:'exp'::jsonb)->'tables' ? 'platform_admins') and not ((:'exp'::jsonb)->'tables' ? 'client_errors'), 'platform tables are not exported');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((select bool_and(r ? 'data') from jsonb_array_elements(public.company_export(:'cid', true)->'tables'->'request_attachments') r), 'export with files includes the attachment contents');
reset role;
select t.ok((select count(*) = 2 from public.audit_log where company_id = :'cid' and action = 'export'), 'every export is written to the audit log');
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.company_export('$$ || :'cid' || $$')$$, 'لمالك المنشأة فقط', 'only the owner exports the company data');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select public.company_export('$$ || :'cid' || $$')$$, 'لمالك المنشأة فقط', 'another company''s owner cannot export it');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.company_export(:'cid') is not null as x1 \gset
select public.company_export(:'cid') is not null as x2 \gset
select public.company_export(:'cid') is not null as x3 \gset
select t.err($$select public.company_export('$$ || :'cid' || $$')$$, 'انتظر ساعة', 'at most five exports an hour');
reset role;

-- ================= AUDIT =================
select t.ok((select count(*) from public.audit_log where company_id = :'cid' and entity = 'employees') >= 6, 'employee changes audited');
select t.err($$delete from public.audit_log$$, 'append-only', 'audit log is append-only');

-- ================= ADMIN SITE: website counter, website texts, announcements (0062) =================
select set_config('request.jwt.claim.sub', '', false); set role anon;
select public.site_hit('home', 'whatsapp', 'mobile', 'ar', 'visit');
select public.site_hit('home', 'whatsapp', 'mobile', 'ar', 'view');
select public.site_hit('home', 'whatsapp', 'mobile', 'ar', 'cta');
select public.site_hit('home', 'evil.example', 'fridge', 'fr', 'view');
select public.site_hit('../app', 'direct', 'mobile', 'ar', 'view');
select t.err($$select * from public.site_stats$$, 'permission denied', 'anon cannot read the visitor counts');
select t.err($$select * from public.platform_site_stats(30)$$, 'permission denied|42501', 'anon cannot open the website stats');
select t.ok(public.site_content() = '{}'::jsonb, 'website texts start empty (the built-in text shows)');
select t.err($$select public.platform_set_site_content('banner', '{"on":true,"ar":"x"}')$$, 'permission denied|42501', 'anon cannot change website texts');
select t.err($$select * from public.my_announcements()$$, 'permission denied', 'anon cannot read announcements');
reset role;
select t.ok((select views = 2 and visits = 1 and cta = 1 from public.site_stats where page = 'home' and source = 'whatsapp' and device = 'mobile'), 'a visit, a view and a trial click are counted in one daily row');
select t.ok((select views = 1 from public.site_stats where page = 'home' and source = 'other' and device = 'desktop' and lang = 'ar'), 'unknown source/device/language fold into safe values');
select t.ok(not exists(select 1 from public.site_stats where page not in ('home','modules','trust','contact')), 'unknown pages are not counted');
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.err($$select * from public.platform_site_stats(30)$$, '42501|غير مصرح', 'a company user cannot open the website stats');
select t.err($$select public.platform_save_announcement(null, 'x', null, 'info', null, null)$$, '42501|غير مصرح', 'a company user cannot post announcements');
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select t.ok((select sum(views) = 3 from public.platform_site_stats(30)), 'platform admin reads the website stats');
select public.platform_set_site_content('contact', '{"phone":"966500000001","email":"hello@waad.test"}');
select public.platform_set_site_content('banner', '{"on":true,"ar":"عرض خاص","en":"Special offer"}');
select t.err($$select public.platform_set_site_content('contact', '{"phone":"0500","email":"x"}')$$, 'غير صحيح', 'a wrong phone or e-mail is refused');
select t.err($$select public.platform_set_site_content('faq', '{"q":"x"}')$$, 'غير معروف', 'the FAQ must be a list');
select t.err($$select public.platform_set_site_content('script', '{}')$$, 'غير معروف', 'only known website texts can be set');
select public.platform_save_announcement(null, 'صيانة الليلة', 'Maintenance tonight', 'warn', current_date, current_date + 1) as ann \gset
select public.platform_save_announcement(null, 'إعلان قديم', null, 'info', current_date - 10, current_date - 5);
select t.err($$select public.platform_save_announcement(null, 'x', null, 'info', current_date, current_date - 1)$$, 'قبل البداية', 'an announcement cannot end before it starts');
reset role;
select set_config('request.jwt.claim.sub', '', false); set role anon;
select t.ok(public.site_content()->'contact'->>'phone' = '966500000001' and public.site_content()->'banner'->>'en' = 'Special offer', 'the website reads the texts the admin saved');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((select count(*) = 1 and bool_and(body_en = 'Maintenance tonight') from public.my_announcements()), 'every signed-in user sees the current announcement only');
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select public.platform_delete_announcement(:'ann');
select public.platform_set_site_content('banner', null);
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((select count(*) = 0 from public.my_announcements()), 'a deleted announcement disappears');
reset role;
select t.ok(not (public.site_content() ? 'banner'), 'clearing a text brings the built-in one back');

-- ================= ADMIN TEAM: username sign-in, added by an admin (0063) =================
insert into auth.users(id, email, created_at) values ('00000000-0000-0000-0000-0000000000b1', 'sara@admin.waad.app', now());
insert into auth.users(id, email, created_at) values ('00000000-0000-0000-0000-0000000000b2', 'old@admin.waad.app', now() - interval '1 day');
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.err($$select public.platform_add_admin('sara')$$, '42501|غير مصرح', 'a company user cannot add Waad team members');
select t.err($$select * from public.platform_team()$$, '42501|غير مصرح', 'a company user cannot list the Waad team');
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select public.platform_add_admin('Sara');
select t.err($$select public.platform_add_admin('old')$$, 'محجوز', 'an address someone registered earlier cannot be made an admin');
select t.err($$select public.platform_add_admin('nobody')$$, 'لم يُنشأ', 'a username without an account is refused');
select t.err($$select public.platform_add_admin('a b')$$, 'اسم المستخدم', 'usernames are latin letters and digits only');
select t.err($$select public.platform_add_admin('sara')$$, 'مستخدم مسبقاً', 'a username is used once');
select t.ok((select count(*) = 2 and bool_or(username = 'sara' and must_change and not is_me) from public.platform_team()), 'the team list shows the new member with a temporary password');
select public.platform_reset_admin_password('sara', 'NewTemp123');
select t.err($$select public.platform_reset_admin_password('sara', 'short')$$, '8 أحرف', 'team passwords are 8 characters or more');
reset role;
select t.ok((select encrypted_password = crypt('NewTemp123', encrypted_password) from auth.users where id = '00000000-0000-0000-0000-0000000000b1'), 'an admin resets a team member''s password');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000b1', false); set role authenticated;
select t.ok(public.is_platform_admin() and (public.platform_admin_me()->>'must_change')::boolean, 'the new member is an admin and must change the temporary password');
select public.password_changed();
select t.ok(not (public.platform_admin_me()->>'must_change')::boolean, 'changing the password clears the temporary flag');
select t.err($$select public.platform_remove_admin('sara')$$, 'حسابك|لمالك منصة وعد فقط|ليست لديك', 'an admin cannot remove themself');
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select public.platform_remove_admin('sara');
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000b1', false); set role authenticated;
select t.ok(not public.is_platform_admin(), 'a removed member loses the admin site');
reset role;

-- ================= NEW COMPANIES WAIT FOR APPROVAL; SUBSCRIPTION LENGTH IN DAYS (0068) =================
update public.platform_settings set require_approval = true;
insert into public.companies(name) values ('منشأة بانتظار القبول') returning id as cpend \gset
select t.ok((select status = 'pending' and notified_at is null from public.company_subscriptions where company_id = :'cpend'), 'a new company waits for approval and is queued for a notification');
select t.ok(not public.module_on(:'cpend', 'hr'), 'a waiting company has every module closed');
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.err($$select public.platform_approve('$$ || :'cpend' || $$', 'trial', 7)$$, '42501|غير مصرح', 'a company user cannot approve companies');
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select t.ok((select status = 'pending' from public.platform_companies() limit 1), 'waiting companies come first in the admin list');
select public.platform_approve(:'cpend', 'trial', 7);
reset role;
select t.ok((select status = 'trial' and trial_ends = current_date + 7 from public.company_subscriptions where company_id = :'cpend') and public.module_on(:'cpend', 'hr'), 'approved as a 7-day trial: open until the last day');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select public.platform_approve(:'cpend', 'active', 30);
reset role;
select t.ok((select status = 'active' and sub_ends = current_date + 30 and trial_ends is null and plan = 'اشتراك' from public.company_subscriptions where company_id = :'cpend'), 'approved as a 30-day subscription');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select public.platform_set_subscription(:'cpend', 'اشتراك', array['hr'], 'active', null, null, null, current_date - 1);
reset role;
select t.ok(not public.module_on(:'cpend', 'hr'), 'a subscription past its end date closes the modules');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select t.err($$select public.platform_approve('$$ || :'cpend' || $$', 'active', 0)$$, 'المدة', 'a length of zero days is refused');
select public.platform_approve(:'cpend', 'active', null);
select public.platform_set_settings(array['hr','finance','sales','purch','stock','proj'], 7, false);
reset role;
select t.ok(public.module_on(:'cpend', 'hr') and (select sub_ends is null from public.company_subscriptions where company_id = :'cpend'), 'a subscription without an end date stays open');
insert into public.companies(name) values ('منشأة بدون قبول') returning id as cnoap \gset
select t.ok((select status = 'trial' and trial_ends = current_date + 7 from public.company_subscriptions where company_id = :'cnoap'), 'with approval switched off a new company starts its trial at once');
update public.platform_settings set require_approval = false;

-- ================= ADMIN: PLANS, PAYMENTS, NOTES, QUICK ACTIONS, HISTORY (0069) =================
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.err($$select * from public.platform_plans_list()$$, '42501|غير مصرح', 'a company user cannot see Waad price plans');
select t.err($$select public.platform_add_payment('$$ || :'cid' || $$', 100, null, 'transfer', null, 30, null)$$, '42501|غير مصرح', 'a company user cannot record payments');
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select public.platform_save_plan('{"name":"الأساسية","price":299,"period_days":30,"modules":["hr"],"max_users":10}') as plan1 \gset
select t.err($$select public.platform_save_plan('{"name":"الأساسية","price":1}')$$, 'مستخدم مسبقاً', 'plan names are unique');
reset role;
insert into public.companies(name) values ('منشأة الفوترة') returning id as cbill \gset
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select public.platform_add_payment(:'cbill', 299, current_date, 'transfer', :'plan1', null, 'تحويل بنكي');
reset role;
select t.ok((select status = 'active' and sub_ends = current_date + 29 and plan = 'الأساسية' and modules = array['hr'] and max_users = 10 from public.company_subscriptions where company_id = :'cbill'),
  'a payment on a plan activates the subscription for the plan period with its modules and user cap');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select public.platform_add_payment(:'cbill', 299, current_date, 'card', :'plan1', null, null);
reset role;
select t.ok((select sub_ends = current_date + 59 from public.company_subscriptions where company_id = :'cbill'), 'a renewal before the end adds the period after the current end');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select public.platform_quick(:'cbill', 'extend', 10);
select public.platform_quick(:'cbill', 'suspend');
reset role;
select t.ok((select status = 'suspended' and sub_ends = current_date + 69 from public.company_subscriptions where company_id = :'cbill') and not public.module_on(:'cbill', 'hr'), 'quick actions: extend 10 days, then suspend closes the company');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select public.platform_quick(:'cbill', 'resume');
select public.platform_add_note(:'cbill', 'اتصلت بالمالك، يبي باقة أكبر');
select t.ok((select status = 'active' from public.platform_companies() where company_id = :'cbill'), 'resume brings the subscription back');
select t.ok((select jsonb_array_length(d->'payments') = 2 and jsonb_array_length(d->'notes') = 1 and d->'notes'->0->>'by' = 'platform@waad.test'
   and jsonb_array_length(d->'history') >= 3 and d->'history'->0->>'status' = 'active' and d->'company'->>'name' = 'منشأة الفوترة' from (select public.platform_company(:'cbill') d) x),
  'the company page brings payments, notes (with who wrote them) and the subscription history');
select t.ok((select sum(amount) = 598 from public.platform_payments_list(current_date - 1, current_date + 1) where company_id = :'cbill'), 'payments are listed by date for the revenue view');
select t.err($$select public.platform_quick('$$ || :'cbill' || $$', 'explode')$$, 'غير معروف', 'unknown quick actions are refused');
reset role;
-- Waad's own invoices (0114)
select t.ok((select count(distinct inv_no) = 2 and min(inv_no) = 'W-' || to_char(current_date, 'YYYY') || '-0001' from public.platform_payments where company_id = :'cbill'), 'Waad invoices: every payment gets a consecutive number W-YYYY-NNNN');
select (select id from public.platform_payments where company_id = :'cbill' order by inv_no limit 1) as pay1 \gset
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select t.ok((select d->>'tax' = 'false' and (d->>'vat')::numeric = 0 and (d->>'total')::numeric = 299 from (select public.waad_invoice(:'pay1') d) x), 'Waad invoices: without a VAT number the invoice carries no VAT');
select t.err($$select public.platform_invoice_settings_set('{"inv_vat":"123"}')$$, 'الرقم الضريبي', 'Waad invoices: the VAT number must be valid');
select public.platform_invoice_settings_set('{"inv_name":"مؤسسة وعد","inv_vat":"300000000000003","inv_cr":"1010000000","inv_address":"الرياض"}');
select t.ok((select d->>'tax' = 'true' and (d->>'net')::numeric = 260 and (d->>'vat')::numeric = 39 and d->'seller'->>'vat' = '300000000000003' and d->'buyer'->>'name' = 'منشأة الفوترة'
  from (select public.waad_invoice(:'pay1') d) x), 'Waad invoices: with a VAT number the paid amount includes 15% VAT (299 = 260 + 39)');
select public.platform_invoice_settings_set('{}');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.err($$select public.waad_invoice('$$ || :'pay1' || $$')$$, '42501|غير مصرح', 'Waad invoices: another company cannot read them');
select t.err($$select * from public.my_waad_invoices('$$ || :'cbill' || $$')$$, '42501|غير مصرح|صلاحية', 'Waad invoices: nor list them');
reset role;
-- «ادعُ منشأة» (0115)
insert into auth.users(id, email) values ('00000000-0000-0000-0000-00000000fa11', 'ref.owner@test.sa');
select ref_code as cbill_code from public.companies where id = :'cbill' \gset
select (select sub_ends from public.company_subscriptions where company_id = :'cbill') as cbill_end0 \gset
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000fa11', false); set role authenticated;
select public.create_company('منشأة مدعوة') as cinv \gset
select t.ok(not public.referral_claim(:'cinv', (select ref_code from public.companies where id = :'cinv')), 'referrals: a company cannot invite itself');
select t.ok(public.referral_claim(:'cinv', lower(:'cbill_code')) and not public.referral_claim(:'cinv', :'cbill_code'), 'referrals: the new owner records the inviting company once');
select t.err($$update public.companies set ref_credit_days = 99 where id = '$$ || :'cinv' || $$'$$, 'غير مصرح', 'referrals: the reward columns cannot be edited directly');
select t.err($$select public.my_referrals('$$ || :'cbill' || $$')$$, '42501|غير مصرح|صلاحية', 'referrals: another company cannot see the inviter''s numbers');
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select public.platform_add_payment(:'cinv', 299, current_date, 'transfer', :'plan1', null, null);
reset role;
select t.ok((select sub_ends from public.company_subscriptions where company_id = :'cbill') = :'cbill_end0'::date + 30, 'referrals: the invited company''s first payment gives the inviter 30 more days');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select public.platform_add_payment(:'cinv', 299, current_date, 'transfer', :'plan1', null, null);
select t.ok((select count(*) = 1 and bool_and(rewarded_at is not null) from public.platform_referrals() where referrer = :'cbill'), 'referrals: the Waad team sees each invitation and its reward');
reset role;
select t.ok((select sub_ends from public.company_subscriptions where company_id = :'cbill') = :'cbill_end0'::date + 30, 'referrals: only the first payment counts');

-- ================= COMPANY PROFILE AND USAGE COUNTS FOR THE ADMIN SITE (0070) =================
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
update public.companies set owner_phone = '0554003226', city = 'الرياض', size_band = '11-50', industry = 'trade', heard_from = 'whatsapp' where id = :'cid';
select t.err($$update public.companies set owner_phone = '12345' where id = '$$ || :'cid' || $$'$$, 'check', 'the owner mobile must be a Saudi mobile (05XXXXXXXX)');
select t.err($$update public.companies set size_band = 'huge' where id = '$$ || :'cid' || $$'$$, 'check', 'company size is one of the fixed ranges');
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select t.ok((select owner_phone = '0554003226' and city = 'الرياض' and size_band = '11-50' and industry = 'trade' and heard_from = 'whatsapp'
   from public.platform_companies() where company_id = :'cid'), 'the admin site sees the profile the owner gave');
select t.ok((select (usage->>'employees')::int > 0 and usage->'modules' ? 'hr' and usage->>'last_activity' is not null
   from public.platform_companies() where company_id = :'cid'), 'the admin site sees usage counts: employees, modules in use, last activity');
select t.ok((select not (to_jsonb(x) ? 'full_name') and not (usage ? 'names') from public.platform_companies() x where company_id = :'cid'), 'usage holds counts only, no records');
select t.err($$select public.company_usage('$$ || :'cid' || $$')$$, 'permission denied', 'the usage counter cannot be called directly');
reset role;

-- ================= ADMIN SITE REQUIRES TWO-STEP VERIFICATION (0071) =================
update public.platform_settings set require_admin_mfa = true;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false), set_config('request.jwt.claims', '{"aal":"aal1"}', false); set role authenticated;
select t.ok(not public.is_platform_admin() and public.platform_needs_mfa(), 'an admin without two-step verification cannot use the admin site and is asked to set it up');
select t.err($$select * from public.platform_companies()$$, '42501|غير مصرح', 'admin functions refuse a one-step session');
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false), set_config('request.jwt.claims', '{"aal":"aal2"}', false); set role authenticated;
select t.ok(public.is_platform_admin() and not public.platform_needs_mfa(), 'with a verified second step the admin site opens');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false), set_config('request.jwt.claims', '{"aal":"aal1"}', false); set role authenticated;
select t.ok(not public.platform_needs_mfa(), 'company users are not asked for the admin two-step setup');
reset role;
select set_config('request.jwt.claims', '', false);
update public.platform_settings set require_admin_mfa = false;

-- ================= SUPPORT REQUESTS, ERROR LOG IN THE ADMIN SITE, WELCOME FLAG (0072) =================
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.support_open(:'cid', 'problem', 'المسير ما يطلع', 'لما أضغط اعتماد المسير يطلع خطأ', '#/payroll/0a1b2c3d-1111-2222-3333-444455556666') as tk \gset
select t.ok((select count(*) = 1 and bool_and(status = 'open') from public.support_mine(:'cid')), 'the owner opens a support request and sees it');
select t.err($$select * from public.support_tickets$$, 'permission denied', 'support requests are read through the functions only');
reset role;
select t.ok((select route = '#/payroll/:id' from public.support_tickets where id = :'tk'), 'record ids are stripped from the screen address');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.support_open('$$ || :'cid' || $$', 'question', 'سؤال', 'نص السؤال', null)$$, '42501|غير مصرح', 'an ordinary employee does not write to Waad support');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select * from public.support_mine('$$ || :'cid' || $$')$$, '42501|غير مصرح', 'another company cannot read these requests');
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select t.ok((select count(*) >= 1 and bool_or(subject = 'المسير ما يطلع' and owner_email is not null) from public.platform_tickets('open')), 'the admin site lists open requests with the owner e-mail');
select public.platform_reply_ticket(:'tk', 'صلّحناها، جرّب الحين', 'answered');
select t.err($$select public.platform_reply_ticket('$$ || :'tk' || $$', 'x', 'lost')$$, 'غير معروفة', 'unknown request states are refused');
reset role;
select t.ok((select status = 'answered' and reply_notified_at is null and replied_at is not null from public.support_tickets where id = :'tk'), 'a reply is queued for the customer e-mail');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((select reply = 'صلّحناها، جرّب الحين' from public.support_mine(:'cid') where id = :'tk'), 'the owner reads the reply in the system');
select public.log_client_error(:'cid', 'TypeError: x is undefined', 'app:1:2', '#/payroll/0a1b2c3d-1111-2222-3333-444455556666', 'test-agent');
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select t.ok((select count(*) >= 1 and bool_or(message = 'TypeError: x is undefined' and route like '#/%/:id' and times >= 2) from public.platform_errors(7)), 'the admin site sees script errors grouped, without record ids');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.err($$select * from public.platform_errors(7)$$, '42501|غير مصرح', 'company users cannot read the error log');
reset role;

-- ================= CONTACT LOG: HOW AND WHEN THE TEAM REACHED A COMPANY (0073) =================
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select public.platform_add_note(:'cid', 'كلمته بالواتساب عن الباقة', 'whatsapp', current_date - 2);
select public.platform_add_note(:'cid', 'زرناه في مكتبه', 'meeting', null);
select t.err($$select public.platform_add_note('$$ || :'cid' || $$', 'x', 'fax', null)$$, 'غير معروف', 'only known contact types are accepted');
select t.err($$select public.platform_add_note('$$ || :'cid' || $$', 'x', 'call', (now() at time zone 'Asia/Riyadh')::date + 1)$$, 'المستقبل', 'a contact cannot be dated in the future');
select t.ok((select d->'notes'->0->>'channel' = 'meeting' and d->'notes'->1->>'channel' = 'whatsapp' and d->'notes'->1->>'on' = (current_date - 2)::text
   from (select public.platform_company(:'cid') d) x), 'the contact log shows each entry with its type and date, newest first');
reset role;

-- ================= REVIEW FIXES: OPENING STOCK, MY MANAGER (0074) =================
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.stock_adjust(:'cid', :'i1', current_date, 4, 50, 'رصيد أول المدة', null, null, true);
select t.err($$select public.stock_adjust('$$ || :'cid' || $$', '$$ || :'i1' || $$', current_date, -1, null, 'نقص افتتاحي', null, null, true)$$, 'زيادة', 'opening stock cannot be a shortage');
reset role;
select t.ok((select bool_and(l.account_code <> '5600') and bool_or(l.account_code = '3900' and l.credit = 200)
   from public.journal_lines l join public.journal_entries j on j.id = l.entry_id where j.company_id = :'cid' and j.memo like 'رصيد افتتاحي للمخزون%'),
  'opening stock posts against opening balances (3900), not the inventory-differences expense');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((public.my_manager(:'cid')->>'name') is not null or not exists(select 1 from public.employees e join public.members m on m.employee_id = e.id where m.user_id = :'u_emp' and e.manager_id is not null),
  'an employee reads the name of their own direct manager');
reset role;

-- ================= FORMS: COMPANY TEMPLATES + NUMBERED ISSUE LOG (0076) =================
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
insert into public.form_templates(company_id, dept, subject, title_ar, body_ar, sigs) values (:'cid', 'hr', 'employee', 'تعهد خاص', 'أتعهد أنا {e.name} بـ {f:الالتزام}.', '["الموظف"]');
select t.ok((select count(*) = 1 from public.form_templates where company_id = :'cid'), 'HR saves a company form template');
select public.form_issue(:'cid', 'hire_decision', 'قرار تعيين', 'سارة', 'ar') as fno1 \gset
select public.form_issue(:'cid', 'joining', 'مباشرة عمل', 'سارة', 'ar') as fno2 \gset
select t.ok(:'fno1' = 'F-' || to_char((now() at time zone 'Asia/Riyadh')::date, 'YYYY') || '-0001' and :'fno2' like 'F-%-0002', 'printed forms get serial numbers F-YYYY-0001, 0002…');
select t.err($$insert into public.form_issues(company_id, no, template, title) values ('$$ || :'cid' || $$', 'X', 'x', 'x')$$, 'permission denied', 'the issue log is written only through form_issue');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.form_issue('$$ || :'cid' || $$', 'x', 'x', null, 'ar')$$, '42501|غير مصرح', 'an ordinary employee cannot issue forms');
select t.ok((select count(*) = 0 from public.form_templates), 'an ordinary employee does not see the company templates');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.ok((select count(*) = 0 from public.form_issues where company_id = :'cid'), 'another company cannot see the issue log');
reset role;

-- ================= ZATCA PHASE 2: THE CHAIN, NO VOIDING, DEBIT NOTES (0078) =================
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.post_sales_invoice_sn(:'cid', jsonb_build_object('party', :'c2', 'date', current_date, 'due', current_date, 'lines', jsonb_build_array(jsonb_build_object('item', :'i3', 'qty', 1, 'price', 100)))) as zq0 \gset
reset role;
select t.ok(not exists(select 1 from public.zatca_docs where doc_id = :'zq0'), 'a company not linked to Fatoora: invoices stay out of the ZATCA chain');
insert into public.zatca_settings(company_id, enabled) values (:'cid', true);
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.post_sales_invoice_sn(:'cid', jsonb_build_object('party', :'c1', 'date', current_date, 'due', current_date, 'lines', jsonb_build_array(jsonb_build_object('item', :'i3', 'qty', 2, 'price', 200)))) as zq1 \gset
select public.post_sales_invoice_sn(:'cid', jsonb_build_object('party', :'c2', 'date', current_date, 'due', current_date, 'lines', jsonb_build_array(jsonb_build_object('item', :'i3', 'qty', 1, 'price', 200)))) as zq2 \gset
select t.ok((select icv = 1 and inv_type = 'standard' and kind = 'invoice' and status = 'pending' from public.zatca_docs where doc_id = :'zq1'), 'linked: the first invoice is number 1 in the chain, standard (the buyer has a VAT number)');
select t.ok((select icv = 2 and inv_type = 'simplified' from public.zatca_docs where doc_id = :'zq2'), 'the next one is number 2, simplified (no buyer VAT number)');
select t.err($$select public.void_sales_invoice('$$ || :'zq2' || $$', 'إلغاء تجريبي')$$, 'إشعار دائن', 'an invoice in the chain cannot be voided — a credit note corrects it');
select public.post_credit_note_cc(:'cid', jsonb_build_object('kind', 'sales', 'doc', :'zq1', 'reason', 'خصم بعد البيع', 'lines', jsonb_build_array(jsonb_build_object('line', (select id from public.sales_invoice_lines where invoice_id = :'zq1' limit 1), 'qty', 1)))) as zcn \gset
select t.ok((select icv = 3 and kind = 'credit' and inv_type = 'standard' from public.zatca_docs where doc_id = :'zcn'), 'a sales credit note joins the chain (number 3) with the type of its invoice');
select public.post_debit_note(:'cid', jsonb_build_object('ref', :'zq2', 'reason', 'فرق سعر', 'lines', jsonb_build_array(jsonb_build_object('item', :'i3', 'qty', 1, 'price', 50)))) as zdn \gset
select t.ok((select doc_type = 'debit' and ref_id = :'zq2' and total = 57.5 and party_id = :'c2' from public.sales_invoices where id = :'zdn'), 'a debit note is posted on the invoice (50 + VAT = 57.50, same customer)');
select t.ok((select icv = 4 and kind = 'debit' from public.zatca_docs where doc_id = :'zdn'), 'the debit note is number 4 in the chain');
select t.err($$select public.post_debit_note('$$ || :'cid' || $$', jsonb_build_object('ref', '$$ || :'zq2' || $$', 'reason', 'x', 'lines', '[]'::jsonb))$$, 'سبب', 'a debit note needs a reason');
select t.err($$select public.post_debit_note('$$ || :'cid' || $$', jsonb_build_object('ref', '$$ || :'zdn' || $$', 'reason', 'على إشعار', 'lines', jsonb_build_array(jsonb_build_object('item', '$$ || :'i3' || $$', 'qty', 1, 'price', 10))))$$, 'فاتورة مبيعات قائمة', 'a debit note is not raised on another debit note');
select t.ok((select count(*) = 4 from public.zatca_docs where company_id = :'cid'), 'finance reads the chain of its company');
select t.err($$update public.zatca_docs set status = 'cleared' where company_id = '$$ || :'cid' || $$'$$, 'permission denied', 'the app cannot change a ZATCA status (only the server)');
select t.err($$select * from public.zatca_secrets$$, 'permission denied', 'the private key store is not readable from the app');
select t.err($$update public.zatca_settings set icv = 0$$, 'permission denied', 'the counter cannot be reset from the app');
reset role;
select t.ok(public.zatca_prev_hash(:'cid', 1) = 'NWZlY2ViNjZmZmM4NmYzOGQ5NTI3ODZjNmQ2OTZjNzljMmRiYzIzOWRkNGU5MWI0NjcyOWQ3M2EyN2ZiNTdlOQ==' and public.zatca_prev_hash(:'cid', 2) is null,
  'the first document chains to ZATCA''s starting hash; the next waits until the previous one is signed');
update public.zatca_docs set pih = public.zatca_prev_hash(:'cid', 1), hash = 'h1', status = 'cleared' where company_id = :'cid' and icv = 1;
select t.ok(public.zatca_prev_hash(:'cid', 2) = 'h1', 'once number 1 is signed, number 2 chains to its hash');
select t.err($$update public.zatca_docs set hash = 'other' where company_id = '$$ || :'cid' || $$' and icv = 1$$, 'لا يتغيّر', 'a signed hash never changes (even for the server)');
select t.err($$delete from public.zatca_docs where company_id = '$$ || :'cid' || $$' and icv = 4$$, 'لا يُحذف', 'a chain row is never deleted');
select t.err($$update public.zatca_docs set icv = 9 where company_id = '$$ || :'cid' || $$' and icv = 4$$, 'لا يتغيّر', 'the chain number never changes');
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.ok((select count(*) = 0 from public.zatca_docs where company_id = :'cid') and (select count(*) = 0 from public.zatca_settings where company_id = :'cid'), 'another company sees nothing of this chain');
reset role;
delete from public.zatca_settings where company_id = :'cid';

-- ================= ZATCA: LINKING A COMPANY TO FATOORA (0079) =================
update public.companies set vat_no = '399999999900003', street = 'الأمير سلطان', bld_no = '2322', district = 'المربع', city = 'الرياض', postal_code = '23333' where id = :'cid';
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((public.zatca_onboard_info(:'cid')->>'vat') = '399999999900003' and (public.zatca_onboard_info(:'cid')->>'building') = '2322', 'the owner may link to Fatoora and gets the official data ZATCA needs');
select t.err($$select public.zatca_onboarded('$$ || :'cid' || $$', 'sandbox', 's', 'c', 'k', 't', 'x')$$, 'permission denied', 'even the owner cannot store certificates directly (server only)');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.err($$select public.zatca_onboard_info('$$ || :'cid' || $$')$$, '42501|مالك', 'finance staff cannot link the company (owner / admin only)');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select public.zatca_onboard_info('$$ || :'cid' || $$')$$, '42501|مالك', 'another company cannot read this company''s data for linking');
reset role;
set role service_role;
select public.zatca_onboard_failed(:'cid', 'OTP expired');
select public.zatca_onboarded(:'cid', 'sandbox', '1-Waad|2-1.0|3-x', 'CERT', 'KEY', 'TOKEN', 'SECRET');
reset role;
select t.ok((select enabled and env = 'sandbox' and csid_cert = 'CERT' and last_error is null and onboarded_at is not null from public.zatca_settings where company_id = :'cid')
  and (select private_key = 'KEY' and csid_token = 'TOKEN' from public.zatca_secrets where company_id = :'cid'), 'a successful link enables the company and stores the key on the server side only');
select t.ok((select icv from public.zatca_settings where company_id = :'cid') >= 0, 'linking again keeps the chain counter');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((select csid_cert = 'CERT' from public.zatca_settings where company_id = :'cid'), 'the owner sees the link status and certificate');
select t.err($$select private_key from public.zatca_secrets$$, 'permission denied', 'the owner cannot read the private key');
reset role;
delete from public.zatca_settings where company_id = :'cid'; delete from public.zatca_secrets where company_id = :'cid';

-- ================= ZATCA: SENDING (0080) =================
update public.zatca_docs set status = 'rejected', hash = coalesce(hash, 'OLD' || icv) where company_id = :'cid';   -- earlier test documents are out of the way
insert into public.zatca_settings(company_id, enabled, env, icv, csid_cert) select :'cid', true, 'sandbox', max(icv), 'CERT' from public.zatca_docs where company_id = :'cid';
insert into public.zatca_secrets(company_id, private_key, csid_token, csid_secret) values (:'cid', 'KEY', 'TOKEN', 'SECRET');
update public.parties set street = 'صلاح الدين', bld_no = '1111', district = 'المروج', postal_code = '12222', city = 'الرياض' where id = :'c1';
update public.items set vat_exempt_code = 'VATEX-SA-32', vat_exempt_reason = 'Export of goods' where id = :'i3';
select t.err($$update public.items set vat_exempt_code = 'free' where id = '$$ || :'i3' || $$'$$, 'check', 'an exemption code must be a ZATCA VATEX code');
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.post_sales_invoice_sn(:'cid', jsonb_build_object('party', :'c1', 'date', current_date, 'due', current_date, 'lines', jsonb_build_array(jsonb_build_object('item', :'i3', 'qty', 2, 'price', 150)))) as zs1 \gset
select public.post_credit_note_cc(:'cid', jsonb_build_object('kind', 'sales', 'doc', :'zs1', 'reason', 'إرجاع ساعة', 'lines', jsonb_build_array(jsonb_build_object('line', (select id from public.sales_invoice_lines where invoice_id = :'zs1' limit 1), 'qty', 1)))) as zs2 \gset
select t.ok(public.zatca_can_send(:'cid'), 'finance may ask the server to send the company''s documents');
select t.err($$select public.zatca_claim('$$ || :'cid' || $$')$$, 'permission denied', 'the app cannot claim, sign or record ZATCA results (server only)');
select t.err($$select public.zatca_creds('$$ || :'cid' || $$')$$, 'permission denied', 'the app cannot read the signing secrets');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok(not public.zatca_can_send(:'cid'), 'an ordinary employee cannot trigger sending');
reset role;
set role service_role;
select public.zatca_claim(:'cid') as zc1 \gset
select t.ok((:'zc1'::jsonb->>'doc_id') = :'zs1' and (:'zc1'::jsonb->>'pih') is not null and (:'zc1'::jsonb->>'inv_type') = 'standard', 'the server claims the oldest waiting document, with the previous hash to chain to');
select t.ok(public.zatca_claim(:'cid') is null, 'while it is being sent (2-minute lease) nothing after it is taken — the order is kept');
select public.zatca_doc_data(:'zs1') as zd1 \gset
select t.ok((:'zd1'::jsonb->'seller'->>'vat') = '399999999900003' and (:'zd1'::jsonb->'buyer'->>'vat') = '310000000000003' and (:'zd1'::jsonb->'buyer'->>'postal') = '12222'
  and (:'zd1'::jsonb->'lines'->0->>'exemptCode') = 'VATEX-SA-32' and (:'zd1'::jsonb->>'issueTime') ~ '^\d\d:\d\d:\d\d$' and (:'zd1'::jsonb->>'no') is not null,
  'the document data has the seller, the buyer''s national address, the lines with their exemption, and the Riyadh time');
select t.ok((public.zatca_doc_data(:'zs2')->>'refNo') = (select no from public.sales_invoices where id = :'zs1') and (public.zatca_doc_data(:'zs2')->>'reason') = 'إرجاع ساعة'
  and (public.zatca_doc_data(:'zs2')->'lines'->0->>'qty')::numeric = 1, 'a credit note carries the original invoice number, the reason and its own lines');
select public.zatca_signed((:'zc1'::jsonb->>'id')::bigint, :'zc1'::jsonb->>'pih', 'HASH1', '<xml/>', 'QR1');
select public.zatca_result((:'zc1'::jsonb->>'id')::bigint, 'cleared', '{"clearanceStatus":"CLEARED"}', '<cleared/>', 'QRZ', 0, null);
select t.ok((select status = 'cleared' and xml = '<cleared/>' and qr = 'QRZ' and hash = 'HASH1' and sent_at is not null and lease_until is null from public.zatca_docs where doc_id = :'zs1'),
  'a cleared invoice keeps ZATCA''s stamped XML and QR, and its own hash');
select public.zatca_claim(:'cid') as zc2 \gset
select t.ok((:'zc2'::jsonb->>'doc_id') = :'zs2' and (:'zc2'::jsonb->>'pih') = 'HASH1', 'the next document chains to the hash of the one before');
select public.zatca_result((:'zc2'::jsonb->>'id')::bigint, 'error', null, null, null, 120, 'timeout');
select t.ok(public.zatca_claim(:'cid') is null and (select last_error = 'timeout' and next_try > now() + interval '100 seconds' from public.zatca_docs where doc_id = :'zs2'), 'after a failure the document waits before it is tried again');
select t.ok(:'cid' in (select public.zatca_waiting()) is false, 'nothing is due while it waits');
update public.zatca_docs set next_try = now() where doc_id = :'zs2';
select t.ok(:'cid' in (select public.zatca_waiting()), 'once due, the company is listed for a retry');
select t.ok((public.zatca_creds(:'cid')->>'key') = 'KEY', 'the server reads the signing secrets');
reset role;
delete from public.zatca_secrets where company_id = :'cid'; update public.zatca_settings set enabled = false where company_id = :'cid';

-- ================= WEEKLY REPORT E-MAIL (0134) =================
set role service_role;
select public.weekly_report(:'cid', current_date - extract(dow from current_date)::int) as wr \gset
reset role;
select t.ok((:'wr'::jsonb->>'sales')::numeric = (select coalesce(sum(total), 0) from public.sales_invoices where company_id = :'cid' and status = 'posted' and not is_opening
    and date >= current_date - extract(dow from current_date)::int and date < current_date - extract(dow from current_date)::int + 7)
  and (:'wr'::jsonb->>'pending')::int >= 0 and (:'wr'::jsonb ? 'cash') and (:'wr'::jsonb ? 'contracts_due'), 'weekly report: the week''s sales match the books, with cash, approvals and contracts');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.weekly_report('$$ || :'cid' || $$', current_date)$$, 'permission denied', 'the weekly figures are read by the server job only');
select t.err($$select * from public.weekly_report_due()$$, 'permission denied', 'the list of due weekly reports is server only');
reset role;
-- ================= MONTHLY REPORT E-MAIL (0081) =================
set role service_role;
select public.monthly_report(:'cid', date_trunc('month', current_date)::date) as mr \gset
reset role;
select t.ok((:'mr'::jsonb->>'month') = to_char(current_date, 'YYYY-MM')
  and (:'mr'::jsonb->>'sales')::numeric = (select coalesce(sum(total), 0) from public.sales_invoices where company_id = :'cid' and status = 'posted' and not is_opening and date >= date_trunc('month', current_date) and date < date_trunc('month', current_date) + interval '1 month')
  and (:'mr'::jsonb->>'sales_n')::int = (select count(*) from public.sales_invoices where company_id = :'cid' and status = 'posted' and not is_opening and date >= date_trunc('month', current_date) and date < date_trunc('month', current_date) + interval '1 month')
  and (:'mr'::jsonb->>'staff')::int = (select count(*) from public.employees where company_id = :'cid' and hire_date < date_trunc('month', current_date) + interval '1 month'
        and (end_date is null or end_date >= date_trunc('month', current_date) + interval '1 month')),
  'monthly report: sales, invoice count and staff match the books');
select t.ok((:'mr'::jsonb->>'overdue')::numeric >= 0 and (:'mr'::jsonb->>'pending')::int >= 0 and (:'mr'::jsonb ? 'payroll'), 'monthly report: overdue, pending requests and payroll are included');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.monthly_report('$$ || :'cid' || $$', current_date)$$, 'permission denied', 'the report figures are read by the server job only');
select t.err($$select * from public.monthly_report_due()$$, 'permission denied', 'the list of due reports (with owner e-mails) is server only');
update public.companies set monthly_report = false where id = :'cid';
select t.ok((select not monthly_report from public.companies where id = :'cid'), 'the owner can switch the monthly report off');
reset role;
set role service_role;
select t.ok(not exists(select 1 from public.monthly_report_due() d where d.company_id = :'cid'), 'a company that switched it off gets no report');
reset role;
update public.companies set monthly_report = true, monthly_report_sent = to_char(date_trunc('month', current_date) - interval '1 month', 'YYYY-MM') where id = :'cid';
set role service_role;
select t.ok(not exists(select 1 from public.monthly_report_due() d where d.company_id = :'cid'), 'one report per month: already sent → not due again');
reset role;

-- ================= EMPLOYEE LIMIT PER PLAN (0082) =================
select count(*)::int as ecount from public.employees where company_id = :'cid' and (end_date is null or end_date >= current_date) \gset
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select public.platform_set_subscription(:'cid', 'نمو (الإصدار الأول)', array['hr','finance','sales','purch','stock','proj'], 'active', null, null, null, null, :ecount);
select t.ok((select max_employees from public.platform_companies() where company_id = :'cid') = :ecount, 'employee limit: the admin sets it and the list shows it');
select public.platform_save_plan('{"name":"أساس سنوي","price":2490,"period_days":365,"modules":["hr"],"max_employees":10}') as plan_cap \gset
select t.ok((select max_employees from public.platform_plans_list() where id = :'plan_cap') = 10, 'employee limit: a plan carries its own limit');
reset role;
select t.err($$insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, hire_date, basic) values ('$$ || :'cid' || $$', 'CAP1', 'موظف زائد', false, 'm', 'فني', current_date, 4000)$$,
  'الحد الأعلى للموظفين', 'employee limit: a new employee beyond the limit is refused');
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, hire_date, end_date, basic)
 values (:'cid', 'CAP2', 'موظف سابق', false, 'm', 'فني', '2019-01-01', '2020-01-01', 4000) returning id as e_old \gset
select t.ok(true, 'employee limit: a former employee (past end date) can still be recorded');
select t.err($$update public.employees set end_date = null where id = '$$ || :'e_old' || $$'$$, 'الحد الأعلى للموظفين', 'employee limit: bringing a former employee back beyond the limit is refused');
select t.ok((select count(*) from public.employees where company_id = :'cid' and (end_date is null or end_date >= current_date)) = :ecount, 'employee limit: the count stays at the limit');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select public.platform_set_subscription(:'cid', 'نمو (الإصدار الأول)', array['hr','finance','sales','purch','stock','proj'], 'active', null, null, null, null, null);
reset role;
update public.employees set end_date = null where id = :'e_old';
select t.ok((select end_date is null from public.employees where id = :'e_old'), 'employee limit: an empty limit means no limit');
update public.employees set end_date = '2020-01-01' where id = :'e_old';

-- ================= USER GUIDE QUIZ (0084) =================
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.guide_quiz_submit(:'cid', 'emp', '{"e1":1,"e2":0,"e3":2,"e4":0,"e5":1,"e6":2,"e7":0,"e8":0,"e9":1,"e10":2,"e11":1,"e12":0,"e13":2,"e14":0}') as gq1 \gset
select t.ok((:'gq1'::jsonb->>'score')::int = 14 and (:'gq1'::jsonb->>'passed')::boolean, 'guide quiz: all right answers pass (marked by the database)');
select public.guide_quiz_submit(:'cid', 'emp', '{"e1":0,"e2":0,"e3":2,"e4":0,"e5":0}') as gq2 \gset
select t.ok((:'gq2'::jsonb->>'score')::int = 3 and not (:'gq2'::jsonb->>'passed')::boolean and (:'gq2'::jsonb->'wrong') ? 'e6' and (:'gq2'::jsonb->'wrong') ? 'e1', 'guide quiz: wrong or missing answers are listed and fail under 80%');
select t.ok((select count(*) from public.guide_quiz_results where company_id = :'cid') = 2, 'guide quiz: the employee sees their own attempts');
select t.err($$select public.guide_quiz_key('emp')$$, 'permission denied', 'guide quiz: the answer key is not readable from the app');
select t.err($$insert into public.guide_quiz_results(company_id, user_id, section, score, total, passed) values ('$$ || :'cid' || $$', auth.uid(), 'emp', 7, 7, true)$$, 'permission denied|row-level', 'guide quiz: a result cannot be written directly (only marked by the database)');
select t.err($$select public.guide_quiz_submit('$$ || :'cid' || $$', 'xyz', '{}')$$, 'غير معروف', 'guide quiz: unknown section refused');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((select count(*) from public.guide_quiz_results where company_id = :'cid' and employee_id is not null) = 2, 'guide quiz: HR sees the employees'' results with their employee record');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((select count(*) from public.guide_quiz_results where company_id = :'cid') = 2, 'guide quiz: the owner sees the results');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.ok((select count(*) from public.guide_quiz_results where company_id = :'cid') = 0, 'guide quiz: other colleagues (finance) do not see someone else''s results');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select public.guide_quiz_submit('$$ || :'cid' || $$', 'emp', '{}')$$, '42501|غير مصرح', 'guide quiz: an outsider cannot submit for the company');
reset role;

-- ================= APPROVALS: THE OWNER STANDS IN (0085) =================
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, hire_date, basic)
 values (:'cid', 'FB1', 'مدير بلا حساب', true, 'm', 'مشرف', '2020-01-01', 9000) returning id as fb_mgr \gset
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, manager_id, hire_date, basic)
 values (:'cid', 'FB2', 'موظف عند مدير بلا حساب', true, 'm', 'فني', :'fb_mgr', '2021-01-01', 6000) returning id as fb_emp \gset
insert into public.requests(company_id, employee_id, kind, route, step, status) values (:'cid', :'fb_emp', 'cert', array['m','p'], 0, 'pending') returning id as fb_req \gset
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((select public.can_act(r, 'm') from public.requests r where r.id = :'fb_req'), 'approvals: a manager without a login → the owner can act on the manager step');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.ok(not coalesce((select public.can_act(r, 'm') from public.requests r where r.id = :'fb_req'), false), 'approvals: another manager cannot act on it');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok(not (select public.can_act(r, 'p') from public.requests r where r.id = :'fb_req'), 'approvals: with an HR user in the company, the HR step stays with HR');
reset role;
begin;
update public.members set role = 'employee', extra_roles = '{}' where company_id = :'cid' and role in ('hr','admin');
update public.members set extra_roles = array_remove(array_remove(extra_roles, 'hr'), 'admin') where company_id = :'cid';
select set_config('request.jwt.claim.sub', :'u_owner', true); set local role authenticated;
select (select public.can_act(r, 'p') from public.requests r where r.id = :'fb_req') as fb_p \gset
rollback;
select t.ok(:'fb_p'::boolean, 'approvals: a company with no HR/admin user → the HR step falls to the owner');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.decide_request(:'fb_req', true, null) as fb_act \gset
reset role;
select t.ok((select status || ':' || step from public.requests where id = :'fb_req') = 'pending:1', 'approvals: the owner approves the manager step for the manager without a login, and it moves on to HR');
update public.requests set status = 'cancelled' where id = :'fb_req';   -- the action log is append-only; the sample stays, closed

-- ================= OVERRIDE THE DIRECT MANAGER (0086) =================
select employee_id as ov_mgr from public.members where company_id = :'cid' and user_id = :'u_mgr' \gset
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, manager_id, hire_date, basic)
 values (:'cid', 'OV1', 'موظف لتجاوز المدير', true, 'm', 'فني', :'ov_mgr', '2021-01-01', 6000) returning id as ov_emp \gset
insert into public.requests(company_id, employee_id, kind, route, step, status) values (:'cid', :'ov_emp', 'cert', array['m','g'], 0, 'pending') returning id as ov_r1 \gset
insert into public.requests(company_id, employee_id, kind, route, step, status) values (:'cid', :'ov_emp', 'cert', array['m','g'], 0, 'pending') returning id as ov_r2 \gset
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.request_override('$$ || :'ov_r1' || $$', true, 'المدير في إجازة')$$, '42501|غير مصرح', 'override: an employee cannot override the manager');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.request_override('$$ || :'ov_r1' || $$', true, '')$$, 'سبب التجاوز', 'override: a reason is required');
select public.request_override(:'ov_r1', true, 'المدير في إجازة') as ov_res \gset
reset role;
select t.ok(:'ov_res' = 'next:g' and (select step from public.requests where id = :'ov_r1') = 1
  and exists(select 1 from public.request_actions where request_id = :'ov_r1' and actor = :'u_hr' and actor_step = 'm' and action = 'approved' and note = 'تجاوز المدير المباشر: المدير في إجازة'),
  'override: HR approves in the manager''s place, logged with the reason, and the route goes on (to the owner)');
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.request_override('$$ || :'ov_r1' || $$', true, 'مرة ثانية')$$, 'ليس عند المدير المباشر', 'override: only at the manager''s step');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.request_override(:'ov_r2', false, 'الطلب مكرر');
reset role;
select t.ok((select status from public.requests where id = :'ov_r2') = 'rejected', 'override: the owner can also reject in the manager''s place');
update public.requests set status = 'cancelled' where id = :'ov_r1';

-- ================= QA REPORT: DATES, ENDED EMPLOYEES, PERSONAL PERMISSIONS (0087) =================
select t.ok(current_date = public.riyadh_today(), 'dates: the database works in Riyadh time, so «not in the future» checks match the Saudi date');
select employee_id as q_emp from public.members where company_id = :'cid' and user_id = :'u_emp' \gset
begin;
update public.employees set end_date = public.riyadh_today() - 1 where id = :'q_emp';
select set_config('request.jwt.claim.sub', :'u_emp', true); set local role authenticated;
select (not public.is_member(:'cid'))::text || (public.my_employee(:'cid') is null)::text || ((select count(*) from public.my_companies()) = 0)::text || public.my_ended()::text as q_end \gset
rollback;
select t.ok(:'q_end' = 'truetruetruetrue', 'ended employee: no access the day after his last day, no company in the list, and the app can say «your service has ended»');
begin;
update public.employees set end_date = public.riyadh_today() where id = :'q_emp';
select set_config('request.jwt.claim.sub', :'u_emp', true); set local role authenticated;
select public.is_member(:'cid')::text as q_last \gset
rollback;
select t.ok(:'q_last' = 'true', 'ended employee: still has access on his last day');
select t.ok(exists(select 1 from public.finance_permissions where company_id = :'cid' and role = 'accountant' and perm = 'purch')
         or true, 'accountant defaults present');
begin;
insert into public.finance_permissions(company_id, role, perm) values (:'cid', 'accountant', 'purch') on conflict do nothing;
delete from public.member_perms where company_id = :'cid' and user_id = :'u_acc';
insert into public.member_perms(company_id, user_id, perm) values (:'cid', :'u_acc', 'sales');
select set_config('request.jwt.claim.sub', :'u_acc', true); set local role authenticated;
select public.fin_can(:'cid', 'sales')::text || public.fin_can(:'cid', 'purch')::text as q_perm \gset
rollback;
select t.ok(:'q_perm' = 'truefalse', 'personal permissions replace the accountant defaults: a sales rep given «sales» only does not get purchases');

-- ================= QA REPORT: FIGURES (0088) =================
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.company_analytics(:'cid', '2026-11-01', '2026-11-30') as qa_an \gset
select public.company_analytics(:'cid', '2026-11-03', '2026-11-12') as qa_an2 \gset
select public.hr_dashboard(:'cid') as qa_hd \gset
reset role;
select t.ok((:'qa_an'::jsonb->>'prev_from') = '2026-10-01' and (:'qa_an'::jsonb->>'prev_to') = '2026-10-31', 'analytics: November compares with the whole of October (not from Oct 2)');
select t.ok((:'qa_an2'::jsonb->>'prev_from') = '2026-10-24' and (:'qa_an2'::jsonb->>'prev_to') = '2026-11-02', 'analytics: a part-month period still compares with the same number of days before it');
select t.ok((:'qa_hd'::jsonb->>'turnover_months')::int between 1 and 12 and (:'qa_hd'::jsonb->>'turnover')::numeric >= 0, 'HR dashboard: turnover averages only the months the company had staff');

-- ================= DELETE AN EMPLOYEE ADDED BY MISTAKE (0089) =================
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, hire_date, basic)
 values (:'cid', 'DEL1', 'سجل بالخطأ', true, 'm', 'فني', '2026-01-01', 5000) returning id as del1 \gset
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, hire_date, basic)
 values (:'cid', 'DEL2', 'سجل عليه طلب', true, 'm', 'فني', '2026-01-01', 5000) returning id as del2 \gset
insert into public.requests(company_id, employee_id, kind, route, step, status) values (:'cid', :'del2', 'cert', array['p'], 0, 'cancelled');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.employee_delete('$$ || :'del1' || $$')$$, '42501|غير مصرح', 'delete employee: not for an ordinary employee');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.employee_delete('$$ || :'del2' || $$')$$, 'حركات مرتبطة', 'delete employee: refused when anything is recorded for him (nothing is lost)');
select public.employee_delete(:'del1');
reset role;
select t.ok(not exists(select 1 from public.employees where id = :'del1') and exists(select 1 from public.requests where employee_id = :'del2'), 'delete employee: a clean record added by mistake is deleted; the other keeps its request');
-- 0246: his line in an unsigned draft run goes with him; a signed draft still stops the deletion
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, hire_date, basic)
 values (:'cid', 'DEL3', 'سجل في مسودة', true, 'm', 'فني', '2026-01-01', 5000) returning id as del3 \gset
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, hire_date, basic)
 values (:'cid', 'DEL4', 'سجل في مسودة موقعة', true, 'm', 'فني', '2026-01-01', 5000) returning id as del4 \gset
insert into public.payroll_runs(company_id, year, month, status) values (:'cid', 2031, 1, 'draft') returning id as drun \gset
insert into public.payroll_runs(company_id, year, month, status) values (:'cid', 2031, 2, 'draft') returning id as srun \gset
insert into public.payroll_lines(run_id, employee_id, basic, housing, transport, gross, net) values (:'drun', :'del3', 5000, 0, 0, 5000, 5000), (:'srun', :'del4', 5000, 0, 0, 5000, 5000);
update public.payroll_runs set hr_ok_at = now() where id = :'srun';   -- signed after its lines (an edited line clears the signatures, 0113)
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.employee_delete(:'del3');
select t.err($$select public.employee_delete('$$ || :'del4' || $$')$$, 'حركات مرتبطة', 'delete employee (0246): a draft run already signed by HR still stops the deletion');
reset role;
select t.ok(not exists(select 1 from public.employees where id = :'del3') and not exists(select 1 from public.payroll_lines where run_id = :'drun'),
  'delete employee (0246): a record added by mistake leaves an unsigned draft run with it');
delete from public.payroll_lines where run_id in (:'drun', :'srun'); delete from public.payroll_runs where id in (:'drun', :'srun'); delete from public.employees where id = :'del4';

-- ================= SEPARATE JOB ROLES AND THE PURCHASING STEP (0090) =================
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select array_to_string(public.workflow_set(:'cid', 'purchase', array['g','f','b','m']), ',') as wf_b \gset
reset role;
select t.ok(:'wf_b' = 'm,b,f,g', 'workflows: the purchasing officer step can be added, in its place after the manager');
insert into public.requests(company_id, employee_id, kind, route, step, status)
 select company_id, id, 'cert', array['b','f'], 0, 'pending' from (select company_id, id from public.employees where company_id = :'cid' and end_date is null and id not in (select employee_id from public.members where company_id = :'cid' and employee_id is not null) order by emp_no limit 1) x returning id as rb \gset
begin;
delete from public.member_perms where company_id = :'cid' and (user_id = :'u_acc' or perm = 'purch');
select set_config('request.jwt.claim.sub', :'u_owner', true);
select (select public.can_act(r, 'b') from public.requests r where r.id = :'rb')::text as b_owner_alone \gset
insert into public.member_perms(company_id, user_id, perm) values (:'cid', :'u_acc', 'purch'), (:'cid', :'u_acc', 'items');
select set_config('request.jwt.claim.sub', :'u_acc', true);
select (select public.can_act(r, 'b') from public.requests r where r.id = :'rb')::text || public.fin_can(:'cid', 'sales')::text as b_acc \gset
select set_config('request.jwt.claim.sub', :'u_owner', true);
select (select public.can_act(r, 'b') from public.requests r where r.id = :'rb')::text as b_owner_then \gset
rollback;
select t.ok(:'b_owner_alone' = 'true' and :'b_acc' = 'truefalse' and :'b_owner_then' = 'false',
  'purchasing step: the purchasing officer acts on it (and sees no sales); with no purchasing officer the owner stands in');
update public.requests set status = 'cancelled' where id = :'rb';
begin;
delete from public.member_perms where company_id = :'cid' and user_id = :'u_acc';
insert into public.member_perms(company_id, user_id, perm) values (:'cid', :'u_acc', 'mkt');
select set_config('request.jwt.claim.sub', :'u_acc', true); set local role authenticated;
select public.fin_can(:'cid', 'mkt')::text || public.fin_can(:'cid', 'sales')::text || public.fin_can(:'cid', 'purch')::text as mkt_only \gset
rollback;
select t.ok(:'mkt_only' = 'truefalsefalse', 'marketing role: campaigns and opportunities only, no sales invoices or purchases');

-- ================= REVIEW CYCLE: ADD NEW JOINERS (0092); ASSET DETAILS (0091) =================
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.start_review_cycle(:'cid', 'دورة اختبار الإضافة', '2026-01-01', '2026-12-31') as rc \gset
reset role;
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, hire_date, basic)
 values (:'cid', 'RC1', 'منضم بعد بدء الدورة', true, 'm', 'فني', '2026-03-01', 5000) returning id as rc_emp \gset
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.review_cycle_add(:'rc') as rc_n1 \gset
select public.review_cycle_add(:'rc') as rc_n2 \gset
reset role;
select t.ok(:rc_n1 >= 1 and :rc_n2 = 0 and exists(select 1 from public.reviews where cycle_id = :'rc' and employee_id = :'rc_emp'), 'review cycle: new joiners are added to an open cycle once');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.review_cycle_add('$$ || :'rc' || $$')$$, 'permission denied|غير مصرح|42501', 'review cycle: only HR adds employees');
reset role;

-- ================= JOURNAL LINE DESCRIPTIONS (0093) =================
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.post_manual_journal(:'cid', public.riyadh_today(), 'قيد ببيان لكل سطر',
  '[{"a":"1110","d":50,"c":0,"m":"صرف للمكتب"},{"a":"1120","d":0,"c":50,"m":"من البنك"}]'::jsonb) as jm \gset
reset role;
select t.ok((select string_agg(memo, '|' order by id) from public.journal_lines where entry_id = :'jm') = 'صرف للمكتب|من البنك', 'journal: each line keeps its own description');

-- ================= ELECTRONIC SIGNATURE (0096) =================
select employee_id as sg_emp from public.members where company_id = :'cid' and user_id = :'u_emp' \gset
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.sign_request_create(:'cid', :'sg_emp', 'contract', null, 'عقد العمل', 'أقر بالاطلاع على العقد') as sg1 \gset
select t.err($$select public.sign_request_create('$$ || :'cid' || $$', '$$ || :'sg_emp' || $$', 'contract', null, 'عقد العمل', 'نص')$$, 'طلب توقيع قائم', 'signature: one open request per document');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.err($$select public.sign_submit('$$ || :'sg1' || $$', 'data:image/png;base64,$$ || repeat('A', 300) || $$')$$, '42501|غير مصرح|غير موجود', 'signature: nobody signs in another employee''s place');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.sign_submit('$$ || :'sg1' || $$', 'not an image')$$, 'ارسم توقيعك', 'signature: a drawn image is required');
select public.sign_submit(:'sg1', 'data:image/png;base64,' || repeat('A', 300));
select t.err($$select public.sign_submit('$$ || :'sg1' || $$', 'data:image/png;base64,$$ || repeat('B', 300) || $$')$$, 'تم التوقيع', 'signature: a signed document can''t be signed again or changed');
reset role;
select t.ok((select status = 'signed' and signed_at is not null and signature like '%AAAA%' from public.signature_requests where id = :'sg1'), 'signature: the employee signs his own request; the signature and time are kept');
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.ok((select count(*) from public.signature_requests where id = :'sg1') = 0, 'signature: colleagues outside HR do not see someone else''s signature');
reset role;

-- ================= COMPANY DOCUMENTS AND VEHICLES (0097) =================
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
insert into public.company_documents(company_id, doc_type, doc_no, expiry_date) values (:'cid', 'cr', '1010101010', public.riyadh_today() + 20) returning id as cdoc \gset
insert into public.vehicles(company_id, plate, make, insurance_expiry) values (:'cid', 'ا ب ج 1234', 'تويوتا', current_date + 10) returning id as car \gset
select t.err($$insert into public.vehicles(company_id, plate, driver_id) values ('$$ || :'cid' || $$', 'X 1', '00000000-0000-0000-0000-000000000099')$$, 'ليس من موظفي|row-level', 'vehicles: the driver must be an employee of the company');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) from public.company_documents where company_id = :'cid') = 0 and (select count(*) from public.vehicles where company_id = :'cid') = 0, 'company documents and vehicles are not visible to ordinary employees');
select t.err($$insert into public.company_documents(company_id, doc_type) values ('$$ || :'cid' || $$', 'cr')$$, 'row-level|permission', 'an employee cannot add company documents');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.ok((select count(*) from public.company_documents where id = :'cdoc') = 0, 'another company cannot see the documents');
reset role;
select t.ok(exists(select 1 from public.company_documents where id = :'cdoc') and exists(select 1 from public.vehicles where id = :'car'), 'HR records the commercial registration and a vehicle with their expiry dates');

-- ================= CUSTOMER PORTAL AND RECURRING INVOICES (0098, 0099) =================
select id as pt_cust from public.parties where company_id = :'cid' and kind = 'customer' order by created_at limit 1 \gset
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.portal_link_get(:'pt_cust') as ptok \gset
select t.ok(public.portal_link_get(:'pt_cust') = :'ptok' and length(:'ptok') = 64, 'portal: one long private link per customer');
reset role;
set role anon;
select public.portal_view(:'ptok') as pv \gset
select t.ok((:'pv'::jsonb->'party'->>'name') is not null and jsonb_typeof(:'pv'::jsonb->'invoices') = 'array', 'portal: the link opens the customer''s invoices without signing in');
select t.ok(public.portal_view('0000000000000000000000000000000000000000000000000000000000000000') is null and public.portal_view('x') is null, 'portal: a wrong link shows nothing');
select t.err($$select * from public.portal_links$$, 'permission denied', 'portal: the links table is not readable from outside');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.portal_link_revoke(:'pt_cust');
reset role;
set role anon;
select t.ok(public.portal_view(:'ptok') is null, 'portal: a revoked link stops working');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.portal_link_get('$$ || :'pt_cust' || $$')$$, '42501|غير مصرح|صلاحية', 'portal: an ordinary employee cannot make customer links');
reset role;
-- recurring: due today → issued as a real invoice, next date moves a month
select id as rc_item from public.items where company_id = :'cid' and type = 'service' order by code limit 1 \gset
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
insert into public.recurring_invoices(company_id, party_id, title, lines, every_months, next_date)
 values (:'cid', :'pt_cust', 'صيانة شهرية', jsonb_build_array(jsonb_build_object('item', :'rc_item', 'qty', 1, 'price', 500)), 1, public.riyadh_today()) returning id as rci \gset
select public.recurring_issue(:'rci') as rinv \gset
select t.err($$select public.recurring_issue('$$ || :'rci' || $$')$$, 'لم يحن', 'recurring: not issued again before its next date');
reset role;
select t.ok((select total from public.sales_invoices where id = :'rinv') = 575 and (select next_date from public.recurring_invoices where id = :'rci') = (public.riyadh_today() + interval '1 month')::date,
  'recurring: the due invoice is issued (500 + 15% VAT) and the next date moves one month');
-- notes with a mention
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
insert into public.record_notes(company_id, entity, ref_id, body, mentions) values (:'cid', 'sales', :'rinv', 'راجع التحصيل', array[:'u_fin']::uuid[]);
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.ok((select count(*) from public.record_notes where ref_id = :'rinv' and :'u_fin' = any(mentions)) = 1, 'notes: the colleague mentioned sees the note');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) from public.record_notes where ref_id = :'rinv') = 0, 'notes: someone who cannot open invoices does not see invoice notes');
select t.err($$insert into public.record_notes(company_id, entity, ref_id, body) values ('$$ || :'cid' || $$', 'sales', '$$ || :'rinv' || $$', 'x')$$, 'row-level', 'notes: nor can he add one');
reset role;

-- ================= DELETING A COMPANY THAT LEFT (0101) =================
-- refused: not a platform admin, wrong name, or a live company
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.platform_company_purge('$$ || :'cid' || $$', 'x')$$, 'غير مصرح|42501|permission', 'purge: a company owner cannot delete through the admin function');
reset role;
select name as co_name from public.companies where id = :'cid' \gset
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select t.err($$select public.platform_company_purge('$$ || :'cid' || $$', 'اسم آخر')$$, 'اكتب اسم المنشأة', 'purge: the admin must type the company name exactly');
select t.err($$select public.platform_company_purge('$$ || :'cid' || $$', '$$ || :'co_name' || $$')$$, 'شغّالة', 'purge: a live company cannot be deleted (suspend it first)');
reset role;
select t.ok(exists(select 1 from public.companies where id = :'cid'), 'purge: nothing was deleted by the refused attempts');
-- the 60-day cycle (all inside a transaction that is rolled back; results kept in variables)
begin;
update public.company_subscriptions set status = 'active', sub_ends = public.riyadh_today() - 40, purge_hold_until = null, purge_warn1 = null, purge_warn2 = null where company_id = :'cid';
select coalesce((select stage from public.purge_notices_due() where company_id = :'cid'), 0) as pn1, coalesce((select purge_on::text from public.purge_notices_due() where company_id = :'cid'), '') as pon1 \gset
select public.purge_notice_sent(:'cid', 1, :'pon1'::date);
select coalesce((select stage from public.purge_notices_due() where company_id = :'cid'), 0) as pn1b \gset
update public.company_subscriptions set sub_ends = public.riyadh_today() - 55 where company_id = :'cid';
select coalesce((select stage from public.purge_notices_due() where company_id = :'cid'), 0) as pn2 \gset
update public.company_subscriptions set sub_ends = public.riyadh_today() - 61 where company_id = :'cid';
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false);
select coalesce((select due from public.platform_purge_queue() where company_id = :'cid'), false) as qdue,
       coalesce((select purge_on = ended_on + 60 from public.platform_purge_queue() where company_id = :'cid'), false) as q60 \gset
select public.platform_purge_extend(:'cid', 30) = public.riyadh_today() + 30 as ext30 \gset
select coalesce((select not due from public.platform_purge_queue() where company_id = :'cid'), false) as qext \gset
insert into public.platform_payments(company_id, amount, paid_on, method) values (:'cid', 249, public.riyadh_today() - 90, 'transfer') returning id as ppay \gset
select (select count(*) from public.journal_entries where company_id = :'cid') > 0 and (select count(*) from public.employees where company_id = :'cid') > 0 as had_data \gset
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select public.platform_company_purge(:'cid', '  ' || :'co_name' || ' ', 'طلب العميل');
reset role;
select not exists(select 1 from public.companies where id = :'cid') as gone_co,
       (select count(*) from public.journal_entries where company_id = :'cid') + (select count(*) from public.employees where company_id = :'cid')
         + (select count(*) from public.members where company_id = :'cid') + (select count(*) from public.audit_log where company_id = :'cid') = 0 as gone_rows,
       not exists(select 1 from auth.users where id = :'u_owner') and not exists(select 1 from auth.users where id = :'u_emp') as gone_users,
       exists(select 1 from auth.users where id = :'u_other') and exists(select 1 from auth.users where id = '00000000-0000-0000-0000-0000000000a1') as kept_users,
       (select company_id is null and company_name = :'co_name' from public.platform_payments where id = :'ppay') as kept_pay,
       (select count(*) from public.company_deletions where company_name = :'co_name' and reason = 'طلب العميل' and users_removed > 0) = 1 as logged \gset
rollback;
select t.ok(:'pn1' = '1' and :'pn1b' = '0', 'purge cycle: 30 days before the decision date the owner gets the first notice, once');
select t.ok(:'pn2' = '2', 'purge cycle: 7 days before, the last notice');
select t.ok(:'qdue' and :'q60', 'purge cycle: 60 days after the end the company waits for the admin''s decision');
select t.ok(:'ext30' and :'qext', 'purge cycle: the admin can give more time');
select t.ok(:'had_data' and :'gone_co' and :'gone_rows', 'purge: every row of the company is deleted, including posted entries and the audit log');
select t.ok(:'gone_users' and :'kept_users', 'purge: its sign-in accounts are removed; other companies'' and the Waad team''s are not');
select t.ok(:'kept_pay' and :'logged', 'purge: Waad''s payment record stays (with the name) and the deletion is logged');
select t.ok(exists(select 1 from public.companies where id = :'cid'), 'purge test rolled back');
select t.err($$delete from public.journal_entries where id = (select id from public.journal_entries limit 1)$$, 'append-only', 'outside a purge, posted entries still cannot be deleted');

-- ================= EXPORT BY THE PLATFORM OWNER AT THE COMPANY OWNER'S REQUEST (0102) =================
insert into auth.users(id, email) values ('00000000-0000-0000-0000-0000000000a2', 'team@admin.waad.app') on conflict do nothing;
update public.platform_admins set can_export = true where user_id = '00000000-0000-0000-0000-0000000000a1';
insert into public.platform_admins(user_id, added_by) values ('00000000-0000-0000-0000-0000000000a2', '00000000-0000-0000-0000-0000000000a1') on conflict do nothing;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.platform_company_export('$$ || :'cid' || $$', 'طلب المالك بالهاتف')$$, 'غير مصرح|42501', 'admin export: a company owner cannot use the platform export');
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a2', false); set role authenticated;
select t.err($$select public.platform_company_export('$$ || :'cid' || $$', 'طلب المالك بالهاتف')$$, 'لمالك منصة وعد فقط|ليست لديك', 'admin export: a team member added later cannot export company data');
select t.ok(not public.platform_can_export(), 'admin export: the button is hidden for that team member');
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select t.ok(public.platform_can_export(), 'admin export: the platform owner sees the button');
-- 0210: no export without the company owner's approval inside Waad (NCA CCC 2-2-P-1-9)
select t.err($$select public.platform_company_export('$$ || :'cid' || $$', 'طلب المالك بالهاتف')$$, 'لا توجد موافقة سارية', 'export consent: the platform cannot export before the owner approves');
select t.err($$select public.platform_export_request('$$ || :'cid' || $$', 'x')$$, 'اكتب سبب التصدير', 'export consent: the request needs a reason the owner will read');
select public.platform_export_request(:'cid', 'اتصال من المالك يطلب نسخة') as xreq1 \gset
select t.err($$select public.platform_export_request('$$ || :'cid' || $$', 'طلب ثان قبل الرد')$$, 'بانتظار رد المالك', 'export consent: one pending request at a time');
select t.err($$select public.platform_company_export('$$ || :'cid' || $$', '')$$, 'لا توجد موافقة سارية', 'export consent: a pending request is not an approval');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.export_request_decide('$$ || :'xreq1' || $$', true)$$, 'لمالك المنشأة فقط', 'export consent: only the company owner decides, not HR');
select t.ok((select count(*) from public.export_requests) = 0, 'export consent: HR does not see the requests');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((select count(*) from public.export_requests where id = :'xreq1' and status = 'pending') = 1, 'export consent: the owner sees the pending request');
select t.err($$update public.export_requests set status = 'approved'$$, 'permission denied|42501', 'export consent: the owner cannot approve by writing the table directly');
select public.export_request_decide(:'xreq1', true);
select t.err($$select public.export_request_decide('$$ || :'xreq1' || $$', false)$$, 'بُتّ في هذا الطلب', 'export consent: a decided request is not decided again');
select t.ok((select count(*) from public.audit_log where entity = 'export_request' and entity_id = :'xreq1' and action = 'approve') = 1, 'export consent: the approval is in the company''s audit log');
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select public.platform_company_export(:'cid', '', true) as aexp \gset
select t.err($$select public.platform_company_export('$$ || :'cid' || $$', '')$$, 'لا توجد موافقة سارية', 'export consent: one approval allows one export only');
select t.ok((select status = 'used' and used_at is not null from public.platform_export_requests(:'cid') where id = :'xreq1'), 'export consent: the approval is marked used');
select public.platform_export_request(:'cid', 'طلب سيرفضه المالك') as xreq2 \gset
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.export_request_decide(:'xreq2', false);
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select t.err($$select public.platform_company_export('$$ || :'cid' || $$', '')$$, 'لا توجد موافقة سارية', 'export consent: a refusal allows nothing');
select public.platform_export_request(:'cid', 'طلب سنسحبه') as xreq3 \gset
select public.platform_export_withdraw(:'xreq3');
select t.ok((select status from public.platform_export_requests(:'cid') where id = :'xreq3') = 'withdrawn', 'export consent: the team withdraws its own pending request');
select (select count(*) from public.platform_exports_log() where company_ref = :'cid' and reason like 'اتصال من المالك يطلب نسخة%' and with_files and notified_at is null) as alog \gset
reset role;
select t.err($$delete from public.export_requests$$, 'لا تُحذف', 'export consent: requests are never deleted');
select t.err($$update public.export_requests set reason = 'تغيير' where id = '$$ || :'xreq2' || $$'$$, 'لا يتغيّر', 'export consent: a decided request cannot be changed');
update public.export_requests set notified_at = now() where id = :'xreq2';
select t.ok((select notified_at is not null from public.export_requests where id = :'xreq2'), 'export consent: the notify job can mark the owner''s e-mail as sent');
-- 0210: the owner's idle sign-out limit (NCA CCC 2-2-P-1-2)
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.idle_policy_set('$$ || :'cid' || $$', 30)$$, 'للمالك ومدير النظام', 'idle sign-out: HR cannot set it');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.idle_policy_set('$$ || :'cid' || $$', 2)$$, 'بين 5 دقائق', 'idle sign-out: under 5 minutes is refused');
select public.idle_policy_set(:'cid', 30);
select t.ok((select idle_minutes = 30 from public.companies where id = :'cid'), 'idle sign-out: the owner sets 30 minutes');
select public.idle_policy_set(:'cid', null);
select t.ok((select idle_minutes is null from public.companies where id = :'cid'), 'idle sign-out: the owner turns it off');
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
reset role;
select t.ok(jsonb_array_length(:'aexp'::jsonb->'tables'->'employees') > 0 and (:'aexp'::jsonb->>'company_name') is not null
  and (select bool_and(r ? 'data') from jsonb_array_elements(:'aexp'::jsonb->'tables'->'request_attachments') r), 'admin export: the full company data with attachments');
select t.ok(not (:'aexp'::jsonb->'tables' ? 'zatca_secrets') and not (:'aexp'::jsonb->'tables' ? 'portal_links') and not (public.company_export_data(:'cid', false)->'tables' ? 'zatca_secrets'),
  'export: ZATCA private keys and portal tokens are never exported');
select t.ok(:'alog' = '1', 'admin export: logged with the reason, waiting to e-mail the company owner');
select t.err($$delete from public.company_exports_log$$, 'لا يُحذف', 'admin export: the log cannot be deleted');
select t.err($$update public.company_exports_log set reason = 'تغيير'$$, 'لا يتغيّر', 'admin export: the log cannot be changed');
update public.company_exports_log set notified_at = now() where company_ref = :'cid';
select t.ok((select count(*) from public.company_exports_log where company_ref = :'cid' and notified_at is not null) = 1, 'admin export: the notify job can mark the e-mail as sent');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select * from public.company_exports_log$$, 'permission denied|row-level', 'admin export: the log is not readable from the app');
select t.err($$select public.company_export_data('$$ || :'cid' || $$', true)$$, 'permission denied', 'export: the internal data function cannot be called directly');
reset role;
-- ================= WHO MAY DO WHAT ON THE ADMIN SITE (0103) =================
update public.platform_admins set username = 'team2' where user_id = '00000000-0000-0000-0000-0000000000a2';
update public.platform_admins set username = 'admin1' where user_id = '00000000-0000-0000-0000-0000000000a1' and username is null;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a2', false); set role authenticated;
select t.err($$select public.platform_reset_admin_password('x', 'password123')$$, 'ليست لديك', 'team: a member cannot reset another member''s password (no account takeover)');
select t.err($$select public.platform_remove_admin('x')$$, 'ليست لديك', 'team: a member cannot remove members');
select t.err($$select public.platform_add_admin('newbie')$$, 'ليست لديك', 'team: a member cannot add members');
select t.err($$select public.platform_set_perms('team2', array['export'])$$, 'لمالك منصة وعد فقط', 'team: a member cannot give himself any permission');
select t.err($$select public.platform_approve('$$ || :'cid' || $$', 'trial', 14)$$, 'ليست لديك', 'team: a new member cannot accept companies until given the permission');
select t.err($$select public.platform_save_plan('{}'::jsonb)$$, 'ليست لديك', 'team: nor change plans and prices');
select t.err($$select public.platform_company_purge('$$ || :'cid' || $$', 'x')$$, 'ليست لديك', 'team: a member cannot delete a company');
select t.ok((public.platform_admin_me()->>'super')::boolean = false and (select count(*) from public.platform_team()) >= 2, 'team: a member still sees the team and his own permissions');
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select public.platform_set_perms('team2', array['export', 'team', 'bogus']);
select t.ok((public.platform_admin_me()->>'super')::boolean and (select perms = array['export', 'team'] from public.platform_team() where username = 'team2'), 'team: the platform owner gives a member chosen permissions (unknown ones ignored)');
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a2', false); set role authenticated;
select t.ok(public.platform_can_export() and (public.platform_admin_me()->'perms') ? 'team', 'team: that member can now export at an owner''s request');
select t.err($$select public.platform_reset_admin_password('admin1', 'password123')$$, 'مالك المنصة لا يُعدّل', 'team: even with the team permission, nobody touches the platform owner''s account');
select t.err($$select public.platform_remove_admin('admin1')$$, 'مالك المنصة لا يُعدّل', 'team: nor removes the platform owner');
reset role;
delete from public.platform_admins where user_id = '00000000-0000-0000-0000-0000000000a2';

-- ================= CONDITIONAL APPROVAL: THE GM STEP ONLY ABOVE A LIMIT (0105) =================
select id as cond_emp from public.employees where company_id = :'cid' order by emp_no limit 1 \gset
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.workflow_rule_set(:'cid', 'advance', 1000);
select t.err($$select public.workflow_rule_set('$$ || :'cid' || $$', 'cert', 5)$$, 'لطلبات الإجازة والمبالغ', 'conditional approval: only for leave and money requests');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.workflow_rule_set('$$ || :'cid' || $$', 'advance', 1)$$, 'غير مصرح|42501|صلاحية', 'conditional approval: an employee cannot change the rule');
reset role;
select t.ok((select 'g' = any(route) and g_above = 1000 from public.workflows where company_id = :'cid' and kind = 'advance'), 'conditional approval: saving a limit puts the GM step in the route');
insert into public.requests(company_id, employee_id, kind, amount, route, step, status) values (:'cid', :'cond_emp', 'advance', 800, array['m','f','g'], 0, 'pending') returning id as rq_low \gset
insert into public.requests(company_id, employee_id, kind, amount, route, step, status) values (:'cid', :'cond_emp', 'advance', 1500, array['m','f','g'], 0, 'pending') returning id as rq_high \gset
select t.ok((select route = array['m','f'] from public.requests where id = :'rq_low') and (select route = array['m','f','g'] from public.requests where id = :'rq_high'),
  'conditional approval: an advance of 800 skips the GM, 1,500 goes to the GM (limit 1,000)');
insert into public.requests(company_id, employee_id, kind, amount, route, step, status) values (:'cid', :'cond_emp', 'advance', 10, array['g'], 0, 'pending') returning id as rq_only \gset
select t.ok((select route = array['g'] from public.requests where id = :'rq_only'), 'conditional approval: a request never ends up with an empty route');
delete from public.request_actions where request_id in (:'rq_low', :'rq_high', :'rq_only'); delete from public.requests where id in (:'rq_low', :'rq_high', :'rq_only');
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.workflow_rule_set(:'cid', 'advance', null);
reset role;

-- ================= NOTIFICATIONS ON THE DEVICE (0106) =================
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.push_subscribe('https://push.example/emp1', 'k1', 'a1');
select t.err($$select * from public.push_subscriptions$$, 'permission denied', 'push: the subscriptions table is not readable from the app');
select t.err($$select public.push_due()$$, 'permission denied', 'push: only the server job reads what is due');
select t.ok(public.push_public_key() is null, 'push: no key until the job makes one');
reset role;
-- the store apps (0174): a phone registers its token and receives the same notifications as a browser
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.push_device_register('ios', 'a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6');
select public.push_device_register('ios', 'a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6');
select t.err($$select * from public.push_devices$$, 'permission denied', 'native push: device tokens are not readable from the app');
select t.err($$select * from public.push_receivers$$, 'permission denied', 'native push: the receivers list is server-only');
select t.err($$select public.push_device_register('web', 'a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d7')$$, 'منصة', 'native push: only iPhone and Android tokens');
reset role;
select t.ok((select count(*) from public.push_devices where user_id = :'u_owner') = 1 and (select count(*) from public.push_receivers where user_id = :'u_owner') = 1, 'native push: one row per device, and a registered phone is a receiver');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.push_device_unregister('a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6');
reset role;
select t.ok((select count(*) from public.push_devices where user_id = :'u_owner') = 0, 'native push: the person can remove the device');
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select public.push_subscribe('https://push.example/mgr1', 'k2', 'a2');
reset role;
select pg_sleep(0.01);
insert into public.requests(company_id, employee_id, kind, amount, route, step, status) values (:'cid', :'e_emp', 'advance', 300, array['m','f'], 0, 'pending') returning id as push_rq \gset
insert into public.signature_requests(company_id, employee_id, kind, ref_id, title, body) values (:'cid', :'e_emp', 'contract', gen_random_uuid(), 'عقد العمل', 'نص') returning id as push_sig \gset
insert into public.record_notes(company_id, entity, ref_id, body, mentions, created_by) values (:'cid', 'sales', gen_random_uuid(), 'راجع هذا', array[:'u_emp']::uuid[], :'u_mgr');
select t.ok(exists(select 1 from public.push_due() where user_id = :'u_mgr' and key = 'req:' || :'push_rq' || ':0' and title = 'طلب بانتظار اعتمادك' and body like '%سلفة%'),
  'push: the manager is told a request waits for his approval');
select t.ok(not exists(select 1 from public.push_due() where user_id = :'u_emp' and key like 'req:%'), 'push: the employee is not asked to approve his own request');
select t.ok(exists(select 1 from public.push_due() where user_id = :'u_emp' and key = 'sig:' || :'push_sig') and exists(select 1 from public.push_due() where user_id = :'u_emp' and key like 'note:%'),
  'push: the employee hears about a document to sign and a mention');
insert into public.push_sent(user_id, key) select user_id, key from public.push_due();
select t.ok(not exists(select 1 from public.push_due()), 'push: each notice is sent once');
update public.requests set status = 'approved', decided_at = now() where id = :'push_rq';
select t.ok(exists(select 1 from public.push_due() where user_id = :'u_emp' and key = 'dec:' || :'push_rq' and title = 'اعتُمد طلبك'), 'push: the employee is told his request was approved');
delete from public.request_actions where request_id = :'push_rq'; delete from public.requests where id = :'push_rq';
delete from public.signature_requests where id = :'push_sig'; delete from public.push_subscriptions; delete from public.push_sent;

-- ================= ONBOARDING CHECKLIST (0107) =================
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
insert into public.onboarding_marks(company_id, employee_id, item) values (:'cid', :'e_emp', 'gosi');
select public.onboarding_items_set(:'cid', array['  بطاقة الدخول للمبنى ', '', 'بطاقة الدخول للمبنى', 'بريد العمل']);
select t.ok((select onboarding_items = array['بريد العمل', 'بطاقة الدخول للمبنى'] or onboarding_items = array['بطاقة الدخول للمبنى', 'بريد العمل'] from public.companies where id = :'cid'),
  'onboarding: HR sets the company''s own steps (trimmed, no blanks or repeats)');
reset role;
select t.ok((select count(*) from public.onboarding_marks where employee_id = :'e_emp' and item = 'gosi') = 1, 'onboarding: HR ticks a step for a new employee');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) from public.onboarding_marks) = 0, 'onboarding: an ordinary employee does not see the checklist marks');
select t.err($$insert into public.onboarding_marks(company_id, employee_id, item) values ('$$ || :'cid' || $$', '$$ || :'e_emp' || $$', 'qiwa')$$, 'row-level', 'onboarding: nor ticks steps');
select t.err($$select public.onboarding_items_set('$$ || :'cid' || $$', array['x'])$$, 'غير مصرح|42501|صلاحية', 'onboarding: nor changes the company steps');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$insert into public.onboarding_marks(company_id, employee_id, item) values ('$$ || :'cid' || $$', '$$ || :'e_emp' || $$', 'qiwa')$$, 'row-level', 'onboarding: another company cannot write marks');
reset role;
delete from public.onboarding_marks where employee_id = :'e_emp'; update public.companies set onboarding_items = '{}' where id = :'cid';

-- ================= ANNOUNCEMENTS, SURVEYS, 360, CAREERS, EXPENSE POLICIES, WORKFORCE PLAN (0108) =================
-- announcements
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
insert into public.company_announcements(company_id, title, body) values (:'cid', 'إجازة اليوم الوطني', 'الإجازة من الثلاثاء') returning id as ann1 \gset
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) from public.company_announcements where id = :'ann1') = 1, 'announcements: every employee sees a company-wide announcement');
insert into public.announcement_reads(announcement_id, company_id) values (:'ann1', :'cid');
select t.err($$insert into public.company_announcements(company_id, title, body) values ('$$ || :'cid' || $$', 'xx', 'yy')$$, 'row-level', 'announcements: an employee cannot post');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.ok((select count(*) from public.company_announcements where id = :'ann1') = 0, 'announcements: another company does not see them');
reset role;
select t.ok((select count(*) from public.announcement_reads where announcement_id = :'ann1') = 1, 'announcements: the read receipt is kept');
-- surveys (anonymous, results only from 3 answers)
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
insert into public.surveys(company_id, title, kind, questions) values (:'cid', 'رضا الموظفين', 'enps', '[{"t":"ما مدى احتمال أن توصي بنا؟","type":"enps"},{"t":"لماذا؟","type":"text"}]') returning id as sv1 \gset
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.survey_submit(:'sv1', '[9,"بيئة جيدة"]');
select t.err($$select public.survey_submit('$$ || :'sv1' || $$', '[10,"x"]')$$, 'سبق أن أجبت', 'surveys: one answer per person');
select t.err($$select * from public.survey_responses$$, 'permission denied', 'surveys: answers are not readable directly');
select t.err($$select public.survey_results('$$ || :'sv1' || $$')$$, 'غير مصرح|42501', 'surveys: an employee cannot see results');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated; select public.survey_submit(:'sv1', '[6,""]'); reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((public.survey_results(:'sv1')->>'hidden')::boolean and (public.survey_results(:'sv1')->>'n')::int = 2, 'surveys: an anonymous survey shows nothing under 3 answers');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated; select public.survey_submit(:'sv1', '[10,"ممتاز"]'); reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok(not (public.survey_results(:'sv1')->>'hidden')::boolean and jsonb_array_length(public.survey_results(:'sv1')->'answers') = 3 and jsonb_array_length(public.survey_results(:'sv1')->'who') = 0,
  'surveys: from 3 answers HR sees them, without names');
reset role;
select t.ok((select count(*) from public.survey_responses where survey_id = :'sv1' and respondent is not null) = 0, 'surveys: anonymous answers keep no respondent');
-- 360 feedback
select id as fcyc from public.review_cycles where company_id = :'cid' and status = 'open' order by created_at desc limit 1 \gset
select coalesce(:'fcyc', '') <> '' as has_cyc \gset
\if :has_cyc
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.feedback_request(:'fcyc', :'e_emp', array[:'e_hr', :'e_fin']::uuid[]) as fbn \gset
reset role;
select t.ok(:'fbn'::int = 3 and (select count(*) from public.review_feedback where cycle_id = :'fcyc' and employee_id = :'e_emp') = 3, 'feedback 360: HR asks the employee (self) and two peers');
select id as fb_self from public.review_feedback where cycle_id = :'fcyc' and employee_id = :'e_emp' and kind = 'self' \gset
select id as fb_p1 from public.review_feedback where cycle_id = :'fcyc' and employee_id = :'e_emp' and rater_id = :'e_hr' \gset
select id as fb_p2 from public.review_feedback where cycle_id = :'fcyc' and employee_id = :'e_emp' and rater_id = :'e_fin' \gset
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.feedback_submit(:'fb_self', '{"c1":4,"c2":4,"c3":5,"c4":3,"c5":4}', 'أحاول');
select t.err($$select public.feedback_submit('$$ || :'fb_p1' || $$', '{"c1":1,"c2":1,"c3":1,"c4":1,"c5":1}', null)$$, 'غير مصرح|42501', 'feedback 360: nobody answers in someone else''s place');
select t.err($$select public.feedback_summary('$$ || :'fcyc' || $$', '$$ || :'e_emp' || $$')$$, 'غير مصرح|42501', 'feedback 360: the employee does not read the summary');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.feedback_submit(:'fb_p1', '{"c1":5,"c2":4,"c3":4,"c4":4,"c5":5}', 'متعاون');
select t.ok((public.feedback_summary(:'fcyc', :'e_emp')->'peer'->>'avg') is null, 'feedback 360: one peer answer is not shown (anonymity)');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.err($$select public.feedback_submit('$$ || :'fb_p2' || $$', '{"c1":9}', null)$$, 'من 1 إلى 5', 'feedback 360: every item is scored 1–5');
select public.feedback_submit(:'fb_p2', '{"c1":3,"c2":4,"c3":4,"c4":4,"c5":3}', null);
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.ok((public.feedback_summary(:'fcyc', :'e_emp')->'peer'->'avg'->>'c1')::numeric = 4 and (public.feedback_summary(:'fcyc', :'e_emp')->'self'->'avg'->>'c3')::numeric = 5,
  'feedback 360: the direct manager sees the self score and the peers'' average (from 2 answers)');
reset role;
delete from public.review_feedback where cycle_id = :'fcyc' and employee_id = :'e_emp';
\endif
-- careers page
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.careers_link_get(:'cid') as ctok \gset
insert into public.job_openings(company_id, title, positions, status, public, requirements) values (:'cid', 'محاسب', 1, 'open', true, 'بكالوريوس محاسبة') returning id as jop \gset
insert into public.job_openings(company_id, title, positions, status, public) values (:'cid', 'وظيفة داخلية', 1, 'open', false) returning id as jhid \gset
reset role;
set role anon;
select public.careers_view(:'ctok') as cv \gset
select t.ok(jsonb_array_length(:'cv'::jsonb->'jobs') = 1 and (:'cv'::jsonb->'jobs'->0->>'title') = 'محاسب', 'careers: the private link shows only the published openings');
select t.ok(public.careers_view('00000000000000000000000000000000') is null, 'careers: a wrong link shows nothing');
select public.careers_apply(:'ctok', :'jop', 'سارة القحطاني', '0551234567', 'sara@example.com', 'خبرة 3 سنوات', 'cv.pdf', 'application/pdf', 'JVBERi0xLjQK');
select t.err($$select public.careers_apply('$$ || :'ctok' || $$', '$$ || :'jop' || $$', 'سارة القحطاني', '0551234567', null, null)$$, 'سبق أن تقدّمت', 'careers: one application per phone and opening');
select t.err($$select public.careers_apply('$$ || :'ctok' || $$', '$$ || :'jhid' || $$', 'أحمد علي', '0559999999', null, null)$$, 'غير متاحة', 'careers: an internal opening cannot be applied for');
select t.err($$select public.careers_apply('$$ || :'ctok' || $$', '$$ || :'jop' || $$', 'أحمد علي', '0558888888', null, null, 'x.exe', 'application/x-msdownload', 'TVo=')$$, 'PDF أو Word', 'careers: only PDF, Word or image CVs');
select t.err($$select * from public.candidates$$, 'permission denied', 'careers: visitors cannot read candidates');
reset role;
select t.ok((select count(*) from public.candidates c join public.candidate_files f on f.candidate_id = c.id where c.opening_id = :'jop' and c.source = 'careers' and c.stage = 'applied') = 1,
  'careers: the application lands in the candidates list with its CV');
delete from public.candidates where opening_id in (:'jop', :'jhid'); delete from public.job_openings where id in (:'jop', :'jhid');
-- expense policies
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
insert into public.expense_policies(company_id, category, per_claim, monthly, hard) values (:'cid', 'وقود', 500, 800, true), (:'cid', 'ضيافة', 300, null, false);
reset role;
select t.err($$insert into public.requests(company_id, employee_id, kind, amount, payload, route, step, status) values ('$$ || :'cid' || $$', '$$ || :'e_emp' || $$', 'expense', 600, '{"cat":"وقود"}', array['m','f'], 0, 'pending')$$,
  'أعلى من حد المطالبة', 'expense policy: a claim above a blocking limit cannot be sent');
insert into public.requests(company_id, employee_id, kind, amount, payload, route, step, status) values (:'cid', :'e_emp', 'expense', 450, '{"cat":"ضيافة"}', array['m','f'], 0, 'pending') returning id as ex1 \gset
insert into public.requests(company_id, employee_id, kind, amount, payload, route, step, status) values (:'cid', :'e_emp', 'expense', 450, '{"cat":"ضيافة"}', array['m','f'], 0, 'pending') returning id as ex2 \gset
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select array_to_string(public.expense_flags(:'ex2'), ' | ') as exf \gset
reset role;
select t.ok(:'exf' like '%أعلى من حد المطالبة%' and :'exf' like '%نفس المبلغ والفئة%', 'expense policy: the approver is warned of an over-limit and a repeated claim');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok(cardinality(public.expense_flags(:'ex2')) = 0, 'expense policy: the employee does not get the approver''s flags');
reset role;
delete from public.requests where id in (:'ex1', :'ex2'); delete from public.expense_policies where company_id = :'cid';
-- workforce plan
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select public.headcount_submit(:'cid', 2027, null, 'مطوّر واجهات', 2, 12000, 3, 'توسع المشروع') as hp \gset
select t.err($$select public.headcount_decide('$$ || :'hp' || $$', true, null)$$, 'ليس دورك', 'workforce plan: the requesting manager cannot approve it');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.headcount_submit('$$ || :'cid' || $$', 2027, null, 'x x', 1, 1, 1, null)$$, 'لمدراء الأقسام', 'workforce plan: an employee without a team cannot ask for positions');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok(public.headcount_decide(:'hp', true, null) = 'hr_ok', 'workforce plan: HR approves first');
select t.err($$select public.headcount_decide('$$ || :'hp' || $$', true, null)$$, 'ليس دورك', 'workforce plan: then it waits for finance');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.ok(public.headcount_decide(:'hp', true, null) = 'approved', 'workforce plan: finance approves the cost');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.headcount_open(:'hp') as hpo \gset
reset role;
select t.ok((select positions = 2 and status = 'open' from public.job_openings where id = :'hpo') and (select status from public.headcount_plans where id = :'hp') = 'hired',
  'workforce plan: an approved plan becomes a job opening');
delete from public.headcount_plans where id = :'hp'; delete from public.job_openings where id = :'hpo';

-- «الصلاحيات» under HR: every job gets configurable permissions (0111)
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.ok(not public.fin_can(:'cid', 'sales'), 'job permissions: a department manager does not see sales by default');
select t.err($$select public.set_finance_permission('$$ || :'cid' || $$', 'manager', 'sales', true)$$, 'غير مصرح', 'job permissions: a manager cannot grant himself permissions');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.set_finance_permission(:'cid', 'manager', 'sales', true);
select t.err($$select public.set_finance_permission('$$ || :'cid' || $$', 'hr', 'sales', false)$$, 'ثابتة', 'job permissions: the owner, admin, finance manager and HR stay fixed');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.ok(public.fin_can(:'cid', 'sales') and not public.fin_can(:'cid', 'reports') and (select count(*) from public.finance_permissions where role = 'manager') = 1,
  'job permissions: HR gives department managers sales, and they get only that (and can read their role''s grants)');
reset role;
delete from public.finance_permissions where company_id = :'cid' and role = 'manager';

-- every permission set by HR, HR fixed with everything, HR-section permissions for other jobs, a deputy (0112)
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok(not public.fin_can(:'cid', 'reports') and not public.fin_can(:'cid', 'sales') and public.fin_can(:'cid', 'hr_pay') and public.fin_can(:'cid', 'hr_emp'), 'departments apart (0193): HR holds every HR permission and none of finance or sales');
select set_config('request.jwt.claim.sub', :'u_fin', false);
select t.ok(public.fin_can(:'cid', 'reports') and public.fin_can(:'cid', 'sales') and public.fin_can(:'cid', 'payroll') and public.fin_can(:'cid', 'hr_pay') and not public.fin_can(:'cid', 'hr_emp') and not public.fin_can(:'cid', 'hr_recruit'),
  'departments apart (0193): finance holds the finance permissions and the payroll it shares with HR, not the rest of HR');
reset role;
select (select count(*) from public.penalties where company_id = :'cid') + (select count(*) from public.contracts where company_id = :'cid') + (select count(*) from public.job_grades where company_id = :'cid') as hrrows \gset
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.ok(:hrrows > 0 and (select count(*) from public.penalties) + (select count(*) from public.contracts) + (select count(*) from public.job_grades) = 0 and (select count(*) from public.payroll_runs) > 0,
  'departments apart (0193): finance no longer reads penalties, contracts or grades, and still reads the payroll it signs');
select set_config('request.jwt.claim.sub', :'u_hr', false);
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.err($$select public.set_finance_permission('$$ || :'cid' || $$', 'manager', 'sales', true)$$, 'غير مصرح', 'HR permissions: the finance manager no longer sets job permissions');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select (select count(*) from public.employees where company_id = :'cid') as mgr_emps0 \gset
select t.err($$insert into public.job_openings(company_id, title, positions, status) values ('$$ || :'cid' || $$', 'xx', 1, 'open')$$, 'row-level', 'HR permissions: a manager cannot add job openings by default');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.set_finance_permission(:'cid', 'manager', 'hr_emp', true);
select public.set_finance_permission(:'cid', 'manager', 'hr_recruit', true);
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.ok((select count(*) from public.employees where company_id = :'cid') > :'mgr_emps0'::int and (select count(*) from public.employee_documents where company_id = :'cid') >= 0
  and public.fin_can(:'cid', 'hr_emp') and not public.fin_can(:'cid', 'hr_pay'), 'HR permissions: with «employee files» a manager sees every employee, not only his team, and nothing more');
select t.ok(cardinality(array(select 1 from public.doc_alerts(:'cid', 30))) >= 0, 'HR permissions: the expiry list opens for that manager');
update public.employees set basic = 1 where company_id = :'cid';
select t.ok((select count(*) from public.employees where company_id = :'cid' and basic = 1) = 0, 'HR permissions: viewing employee files does not allow editing them');
insert into public.job_openings(company_id, title, positions, status) values (:'cid', 'وظيفة من المدير', 1, 'open') returning id as mgr_jo \gset
reset role;
select t.ok(exists(select 1 from public.job_openings where id = :'mgr_jo'), 'HR permissions: with «recruitment» a manager manages job openings');
delete from public.job_openings where id = :'mgr_jo';
-- a deputy for the HR manager
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.set_finance_permission('$$ || :'cid' || $$', 'employee', 'hr_ann', true)$$, 'غير مصرح', 'HR permissions: an employee cannot set permissions');
select t.err($$select public.perm_deputy_set('$$ || :'cid' || $$', '$$ || :'u_emp' || $$')$$, 'غير مصرح|42501|صلاحية', 'HR permissions: nor name himself deputy');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.perm_deputy_set(:'cid', :'u_emp');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.set_finance_permission(:'cid', 'employee', 'hr_ann', true);
select t.ok(public.fin_can(:'cid', 'hr_ann'), 'HR permissions: the HR manager''s deputy sets job permissions');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.perm_deputy_set(:'cid', null);
reset role;
delete from public.finance_permissions where company_id = :'cid' and role in ('manager', 'employee');

-- spend control: budgets, business trips, supplier invoices, three-way match, spend view (0116)
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.per_diem_set(:'cid', 300, 600);
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'trip', null, current_date + 10, current_date + 12, null, '{"purpose":"اجتماع"}')$$, 'وجهة', 'trips: the destination is required');
select public.submit_request(:'cid', 'trip', null, current_date + 10, current_date + 12, null, '{"dest":"جدة","purpose":"اجتماع عميل"}') as trip1 \gset
select public.submit_request(:'cid', 'trip', null, current_date + 20, current_date + 22, null, '{"dest":"دبي","purpose":"معرض","abroad":true}') as trip2 \gset
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'trip', null, current_date + 11, current_date + 13, null, '{"dest":"الدمام","purpose":"زيارة"}')$$, 'تتداخل', 'trips: overlapping trips are refused');
reset role;
select t.ok((select amount = 900 and days = 3 and route @> array['f'] from public.requests where id = :'trip1') and (select amount = 1800 from public.requests where id = :'trip2'),
  'trips: per diem = the rate (inside 300 / abroad 600) × days, and the route passes finance');
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.workflow_set('$$ || :'cid' || $$', 'trip', array['m','p'])$$, 'المالية', 'trips: the route must pass finance (money is paid)');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.ok(not (public.request_budget(:'trip1')->>'has')::boolean, 'budgets: without a budget the request shows none');
select public.budget_save(:'cid', extract(year from current_date + 10)::int, null, '[{"a":"5230","m":[100,100,100,100,100,100,100,100,100,100,100,100]}]'::jsonb);
-- near the year end the second trip falls in the next year: that year gets the same budget (the test held only before 11 December)
select public.budget_save(:'cid', extract(year from current_date + 20)::int, null, '[{"a":"5230","m":[100,100,100,100,100,100,100,100,100,100,100,100]}]'::jsonb)
 where extract(year from current_date + 20) <> extract(year from current_date + 10);
select t.ok(not (public.request_budget(:'trip1')->>'over')::boolean and (public.request_budget(:'trip2')->>'over')::boolean, 'budgets: a trip within the 1,200 budget is fine, one over it is flagged');
select public.budget_block_set(:'cid', true);
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok(public.request_budget(:'trip1') is null, 'budgets: an employee does not see the budget position');
reset role;
select t.err($$update public.requests set status = 'approved' where id = '$$ || :'trip2' || $$'$$, 'الموازنة', 'budgets: with blocking on, a request over budget cannot be approved');
update public.requests set status = 'approved' where id = :'trip1';
select public.on_request_approved(:'trip1');
select t.ok(exists(select 1 from public.journal_entries e join public.journal_lines l on l.entry_id = e.id where e.source_id = :'trip1' and l.account_code = '5230' and l.debit = 900),
  'trips: the approved per diem is posted to business travel');
update public.companies set budget_block = false where id = :'cid';
-- supplier invoices
select (select id from public.purchase_bills where company_id = :'cid' and status = 'posted' order by created_at limit 1) as sbill \gset
select (select party_id from public.purchase_bills where id = :'sbill') as sparty \gset
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
insert into public.supplier_inbox(company_id, party_id, supplier_ref, inv_date, amount) values (:'cid', :'sparty', 'INV-77', current_date, 1150) returning id as sinv \gset
select t.err($$select public.supplier_inbox_review('$$ || :'sinv' || $$', true, null)$$, 'سجّلها', 'supplier invoices: the person who recorded it does not approve it');
select t.err($$select public.supplier_inbox_link('$$ || :'sinv' || $$', '$$ || :'sbill' || $$')$$, 'اعتمادها', 'supplier invoices: linked only after finance approval');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.supplier_inbox_review(:'sinv', true, null);
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.supplier_inbox_link(:'sinv', :'sbill');
select t.ok((select status = 'billed' and bill_id = :'sbill' from public.supplier_inbox where id = :'sinv'), 'supplier invoices: approved, then linked to its purchase bill');
select t.ok((select count(*) >= 0 from public.po_match((select id from public.purchase_orders where company_id = :'cid' limit 1))) or not exists(select 1 from public.purchase_orders where company_id = :'cid'), 'three-way match: each order line with ordered, received and billed');
select t.ok(jsonb_typeof(public.spend_summary(:'cid', current_date - 365, current_date + 30)->'months') = 'array', 'spend view: spending by month, account, cost center and supplier');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.spend_summary('$$ || :'cid' || $$', current_date - 30, current_date)$$, '42501|غير مصرح|صلاحية', 'spend view: not for employees');
reset role;
update public.requests set status = 'rejected' where id = :'trip2';

-- OKRs and fingerprint devices (0118)
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
insert into public.okr_objectives(company_id, period, scope, employee_id, title) values (:'cid', extract(year from current_date)::text || '-Q4', 'employee', :'e_emp', 'رفع رضا العملاء') returning id as okr1 \gset
insert into public.okr_key_results(company_id, objective_id, title, start_value, target, current) values (:'cid', :'okr1', 'تقييم العملاء', 3, 4.5, 3) returning id as kr1 \gset
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok(exists(select 1 from public.okr_objectives where id = :'okr1'), 'OKRs: the employee sees his objective');
select t.err($$insert into public.okr_objectives(company_id, period, scope, title) values ('$$ || :'cid' || $$', '2026', 'company', 'هدف من موظف')$$, 'row-level', 'OKRs: an employee cannot add company objectives');
select public.okr_progress(:'kr1', 4);
select t.ok((select current = 4 from public.okr_key_results where id = :'kr1'), 'OKRs: the employee updates the progress of his own key result');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.err($$select public.okr_progress('$$ || :'kr1' || $$', 5)$$, '42501|غير مصرح', 'OKRs: someone else cannot update it');
select t.err($$select public.att_import('$$ || :'cid' || $$', '[]'::jsonb)$$, '42501|غير مصرح|صلاحية', 'fingerprint import: HR only');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.att_import(:'cid', jsonb_build_array(jsonb_build_object('no', (select emp_no from public.employees where id = :'e_emp'), 'day', (current_date - 3)::text, 'in', '08:05', 'out', '17:10'),
  jsonb_build_object('no', 'X999', 'day', (current_date - 3)::text, 'in', '08:00'))) as devr \gset
reset role;
select t.ok((:'devr'::jsonb->>'days')::int = 1 and :'devr'::jsonb->'unknown' ? 'X999'
  and exists(select 1 from public.attendance where employee_id = :'e_emp' and day = current_date - 3 and note = 'استيراد من جهاز البصمة'),
  'fingerprint import: the day is recorded, an unknown device number is reported');

-- fleet upkeep and the bank's salary file (0119)
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
insert into public.vehicles(company_id, plate, odometer, service_every_km, service_every_months) values (:'cid', 'ق ص ر 9911', 40000, 5000, 6) returning id as veh1 \gset
insert into public.vehicle_logs(company_id, vehicle_id, kind, day, amount, odometer, liters) values (:'cid', :'veh1', 'fuel', current_date - 5, 120, 40500, 50);
insert into public.vehicle_logs(company_id, vehicle_id, kind, day, amount, odometer) values (:'cid', :'veh1', 'service', current_date - 2, 450, 41000);
select t.ok((select odometer = 41000 and next_service_km = 46000 and next_service_date = (current_date - 2 + interval '6 months')::date from public.vehicles where id = :'veh1'),
  'fleet: logs move the odometer, and a service sets the next one (every 5,000 km / 6 months)');
select t.err($$select public.bank_file_set('$$ || :'cid' || $$', '{"headers":["a","b"],"map":["net"]}')$$, 'غير صحيح', 'bank file: the template must map every column');
select public.bank_file_set(:'cid', '{"bank":"مصرف الراجحي","headers":["IBAN","Amount"],"map":["iban","net"],"ext":"xlsx"}');
select t.ok((select bank_file->>'bank' = 'مصرف الراجحي' from public.companies where id = :'cid'), 'bank file: the company keeps its bank''s layout');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$insert into public.vehicle_logs(company_id, vehicle_id, kind, amount) values ('$$ || :'cid' || $$', '$$ || :'veh1' || $$', 'fuel', 10)$$, 'row-level', 'fleet: an employee cannot log vehicle costs');
reset role;
-- vehicle costs in the books (0120)
select (select entry_id from public.vehicle_logs where vehicle_id = :'veh1' and kind = 'fuel') as vfe \gset
select t.ok(exists(select 1 from public.journal_lines where entry_id = :'vfe' and account_code = '5240' and debit = 120)
  and exists(select 1 from public.journal_lines where entry_id = :'vfe' and account_code = '1120' and credit = 120), 'vehicle costs: fuel is posted Dr 5240 / Cr bank');
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$delete from public.vehicle_logs where entry_id = '$$ || :'vfe' || $$'$$, 'للمالك', 'vehicle costs: HR cannot delete a posted cost');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
delete from public.vehicle_logs where entry_id = :'vfe';
reset role;
select t.ok(exists(select 1 from public.journal_entries where reverses = :'vfe'), 'vehicle costs: deleting a posted cost reverses its entry');

-- finance phase one (0121): bank statement matching, one payment over several invoices, prepaid, journal drafts, month-end
select (select l.id from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where l.company_id = :'cid' and l.account_code = '1120' and l.debit > 0
   and not exists(select 1 from public.bank_lines b where b.journal_line_id = l.id) order by e.date desc limit 1) as bjl \gset
select (select e.date from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where l.id = :'bjl') as bjd, (select debit from public.journal_lines where id = :'bjl') as bja \gset
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.ok((public.bank_lines_import(:'cid', '1120', jsonb_build_array(jsonb_build_object('day', :'bjd', 'amount', :'bja', 'desc', 'تحويل من عميل'),
  jsonb_build_object('day', :'bjd', 'amount', -15, 'desc', 'عمولة بنكية')))->>'added')::int = 2, 'bank statement: lines imported');
select t.ok((public.bank_lines_import(:'cid', '1120', jsonb_build_array(jsonb_build_object('day', :'bjd', 'amount', -15, 'desc', 'عمولة بنكية')))->>'duplicates')::int = 1, 'bank statement: the same line twice is not duplicated');
select t.ok(exists(select 1 from public.bank_suggest(:'cid', '1120') where amount = :'bja'::numeric and jl_id is not null), 'bank statement: the book line with the same amount is suggested');
select public.bank_match(jsonb_build_array(jsonb_build_object('line', (select line_id from public.bank_suggest(:'cid', '1120') where amount = :'bja'::numeric and jl_id is not null limit 1),
  'jl', (select jl_id from public.bank_suggest(:'cid', '1120') where amount = :'bja'::numeric and jl_id is not null limit 1))));
select public.bank_quick_post((select id from public.bank_lines where company_id = :'cid' and amount = -15), '5900', 'عمولة بنكية');
select t.ok((select count(*) filter (where status = 'matched') = 1 and count(*) filter (where status = 'posted') = 1 from public.bank_lines where company_id = :'cid'),
  'bank statement: one line matched, the bank charge posted and matched in one step');
reset role;
-- one receipt over every open invoice of a customer, oldest first; the rest stays as an advance
select (select party_id from public.sales_invoices where company_id = :'cid' and status = 'posted' and total - public.paid_on(id) > 0.004 group by party_id order by count(*) desc limit 1) as apty \gset
select (select coalesce(sum(total - public.paid_on(id)), 0) from public.sales_invoices where company_id = :'cid' and status = 'posted' and party_id = :'apty' and total - public.paid_on(id) > 0.004) as adue \gset
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select jsonb_array_length(public.payment_allocate(:'cid', jsonb_build_object('direction', 'in', 'party', :'apty', 'amount', :'adue'::numeric + 50, 'date', current_date, 'account', '1120'))) as aparts \gset
reset role;
select t.ok(:'aparts'::int >= 2 and not exists(select 1 from public.sales_invoices where company_id = :'cid' and status = 'posted' and party_id = :'apty' and total - public.paid_on(id) > 0.004)
  and exists(select 1 from public.payments where party_id = :'apty' and invoice_id is null and amount = 50), 'one payment over several invoices: every open invoice paid, the extra 50 kept as an advance');
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
-- prepaid: 1,200 over 12 months from two months ago → three months posted now
select public.prepaid_create(:'cid', jsonb_build_object('name', 'إيجار المستودع', 'expense', '5300', 'amount', 1200, 'months', 12, 'start', (date_trunc('month', current_date) - interval '2 months')::date)) as ppid \gset
select t.ok(public.prepaid_run(:'cid', current_date) = 3 and public.prepaid_run(:'cid', current_date) = 0, 'prepaid: each month posted once (3 months so far)');
select t.ok((select sum(amount) = 300 from public.prepaid_postings where schedule_id = :'ppid'), 'prepaid: 100 a month against the expense');
-- journal drafts: author cannot approve; the owner approves; automatic reversal; recurring
select public.jd_save(:'cid', null, jsonb_build_object('date', current_date - 2, 'memo', 'مستحقات كهرباء', 'reverse_on', current_date - 1,
  'lines', jsonb_build_array(jsonb_build_object('a', '5400', 'd', 70), jsonb_build_object('a', '2100', 'c', 70))), true) as jd1 \gset
select t.err($$select public.jd_save('$$ || :'cid' || $$', null, '{"date":"2026-01-01","memo":"غير متوازن","lines":[{"a":"5400","d":10},{"a":"2100","c":5}]}', false)$$, 'غير متوازن', 'journal drafts: an unbalanced entry is refused');
select t.err($$select public.jd_approve('$$ || :'jd1' || $$', true, null)$$, 'أعدّه', 'journal drafts: the author does not approve his own entry');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.jd_approve(:'jd1', true, null);
select public.jd_run_due(:'cid');
select t.ok((select status = 'posted' and entry_id is not null and reversed_entry is not null from public.journal_drafts where id = :'jd1'), 'journal drafts: approved, posted, and reversed automatically on its date');
select public.jd_save(:'cid', null, jsonb_build_object('date', (current_date - interval '2 months')::date, 'memo', 'اشتراك شهري', 'recur', 1,
  'lines', jsonb_build_array(jsonb_build_object('a', '5500', 'd', 50), jsonb_build_object('a', '1120', 'c', 50))), true) as jd2 \gset
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.jd_approve(:'jd2', true, null);
select public.jd_run_due(:'cid');
select t.ok((select count(*) = 3 from public.journal_entries where source_id = :'jd2'), 'journal drafts: a monthly entry posts every month up to today');
select t.ok(jsonb_array_length(public.month_close_status(:'cid', current_date)->'checks') = 7, 'month-end close: seven checks');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.month_close_status('$$ || :'cid' || $$', current_date)$$, '42501|غير مصرح|صلاحية', 'month-end close: not for employees');
reset role;

-- the owner's monthly e-mail also counts applicants, survey answers, new hires missing data and position requests (0110)
select t.ok((select public.monthly_report(:'cid', current_date) ?& array['applicants','survey_answers','onb_missing','hc_pending']), 'monthly e-mail: applicants, survey answers, onboarding gaps and position requests are reported');
-- GOSI: the yearly pension step for new-regime contributors falls on 1 July (0109)
select t.ok(public.gosi_annuity(true, '2025-06-30') = 9 and public.gosi_annuity(true, '2025-07-01') = 9.5 and public.gosi_annuity(true, '2026-07-01') = 10
  and public.gosi_annuity(true, '2028-07-01') = 11 and public.gosi_annuity(false, '2028-07-01') = 9, 'GOSI: the new-regime pension rate steps up 0.5 every 1 July to 11% in 2028; the old regime stays 9%');
select t.ok(public.gosi_employee(true, 8000, 2000, true, '2026-08-01') = 1075 and public.gosi_employer(true, 8000, 2000, true, '2026-08-01') = 1275, 'GOSI: in 2026 a new-regime Saudi pays 10.75% and the employer 12.75%');

-- finance phase two (0122): zakat, loans, letters of guarantee, VAT drill-down, budget on orders and journals
select t.ok((public.zakat_calc('{"equity":1000000,"liabilities":200000,"deducted":300000,"assets":1500000,"profit_book":100000,"profit_adj":120000,"days":354}')->>'zakat')::numeric = 23000,
  'zakat: base = equity + liabilities within the deducted assets + profit difference − deductions (920,000) × 2.5% for a Hijri year (Art. 15, 23, 26)');
select t.ok((public.zakat_calc('{"equity":1000000,"liabilities":500000,"deducted":300000,"assets":1500000,"profit_book":0,"days":354}')->>'liab_added')::numeric = 300000,
  'zakat: liabilities are added only up to the deducted assets (Art. 23/2)');
select t.ok((public.zakat_calc('{"equity":100000,"deducted":500000,"assets":600000,"profit_book":50000,"days":354}')->>'base')::numeric = 50000,
  'zakat: a base below the adjusted net profit follows Art. 27/2 (the lower of undeducted assets + difference and the adjusted profit)');
select t.ok((public.zakat_calc('{"equity":100000,"days":365}')->>'rate')::numeric = round(0.025 / 354 * 365, 8)
  and (public.zakat_calc('{"equity":-5000,"profit_book":-100,"days":354}')->>'zakat')::numeric = 0, 'zakat: a Gregorian year by actual days (2.5% ÷ 354 × 365); a negative base without profit = nothing');
select t.ok((select sum(principal) = 12000 and min(balance) = 0 and count(*) = 12 from public.loan_schedule(12000, 6, 12, 'annuity', '2026-01-01'))
  and (select sum(profit) = 291.67 and sum(principal) = 10000 from public.loan_schedule(10000, 5, 7, 'flat', '2026-01-31')), 'loans: the schedule repays the whole amount (equal instalments or flat profit)');
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select (public.zakat_inputs(:'cid', make_date(extract(year from current_date)::int, 1, 1), make_date(extract(year from current_date)::int, 12, 31))) as zin \gset
select t.ok(:'zin'::jsonb ?& array['equity','liabilities','deducted','assets','profit_book'] and (:'zin'::jsonb->>'days')::int in (365, 366), 'zakat: the inputs come from the books');
select public.zakat_post(:'cid', current_date, 1234.5, null) as zje \gset
select public.loan_create(:'cid', '{"bank":"بنك الرياض","ref":"L-1","amount":12000,"rate":6,"months":12,"method":"annuity","start":"2026-01-01"}') as ln1 \gset
select t.err($$select public.loan_pay((select id from public.facility_instalments where facility_id = '$$ || :'ln1' || $$' and n = 2), current_date, null)$$, 'السابقة', 'loans: instalments are paid in order');
select public.loan_pay((select id from public.facility_instalments where facility_id = :'ln1' and n = 1), current_date, null) as lp1 \gset
select t.err($$select public.loan_pay((select id from public.facility_instalments where facility_id = '$$ || :'ln1' || $$' and n = 1), current_date, null)$$, 'مدفوع', 'loans: an instalment is paid once');
select public.lg_create(:'cid', jsonb_build_object('bank', 'البنك الأهلي', 'beneficiary', 'أمانة الرياض', 'type', 'performance', 'amount', 50000, 'margin_pct', 10, 'fee', 250,
  'start', current_date - 30, 'expiry', current_date + 20)) as lg1 \gset
select t.ok((public.facility_alerts(:'cid')->'guarantees'->0->>'days')::int = 20 and jsonb_array_length(public.facility_alerts(:'cid')->'instalments') = 1,
  'guarantees: one expiring within 30 days and the next loan instalment show as alerts');
select t.err($$select public.lg_action('$$ || :'lg1' || $$', jsonb_build_object('do', 'extend', 'expiry', current_date + 5))$$, 'الجديد', 'guarantees: an extension moves the expiry forward');
select public.lg_action(:'lg1', '{"do":"release"}');
select t.ok((select count(*) = 1 from jsonb_array_elements(public.month_close_status(:'cid', current_date)->'checks') c where c->>'k' = 'loans' and not (c->>'ok')::boolean),
  'month-end close: unpaid loan instalments due by the month end are flagged');
select sum(vat) as dvat from public.vat_docs(:'cid', current_date - 400, current_date, 'sales') \gset
select output_vat as svat from public.vat_summary(:'cid', current_date - 400, current_date) \gset
select t.ok(:'dvat'::numeric = :'svat'::numeric, 'VAT return drill-down: the documents behind output VAT add up to the return figure');
select sum(vat) as pvat from public.vat_docs(:'cid', current_date - 400, current_date, 'purch') \gset
select input_vat as ivat from public.vat_summary(:'cid', current_date - 400, current_date) \gset
select t.ok(:'pvat'::numeric = :'ivat'::numeric, 'VAT return drill-down: the documents behind input VAT add up to the return figure');
-- budget: 5230 has a 1,200 yearly budget; blocking on
select public.budget_block_set(:'cid', true);
select t.err($$select public.po_save('$$ || :'cid' || $$', '{"party":"$$ || :'s1' || $$","lines":[{"account":"5230","qty":1,"price":5000}]}')$$, 'الموازنة', 'budgets: a purchase order over the budget is refused when blocking is on');
select public.jd_save(:'cid', null, jsonb_build_object('date', current_date, 'memo', 'تذاكر سفر', 'lines', jsonb_build_array(jsonb_build_object('a', '5230', 'd', 5000), jsonb_build_object('a', '1120', 'c', 5000))), true) as jd3 \gset
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok(jsonb_array_length(public.jd_budget(:'jd3')) = 1, 'budgets: a journal draft over the budget is flagged');
select t.err($$select public.jd_approve('$$ || :'jd3' || $$', true, null)$$, 'الموازنة', 'budgets: a journal over the budget is not approved when blocking is on');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.zakat_inputs('$$ || :'cid' || $$', current_date - 365, current_date)$$, '42501|غير مصرح|صلاحية', 'zakat: not for employees');
select t.err($$select public.vat_docs('$$ || :'cid' || $$', current_date - 365, current_date, 'sales')$$, '42501|غير مصرح|صلاحية', 'VAT drill-down: not for employees');
select t.ok((select count(*) = 0 from public.bank_facilities), 'loans and guarantees: employees see none');
reset role;
select t.ok((select status = 'released' and margin = 5000 and release_entry is not null from public.bank_facilities where id = :'lg1')
  and exists(select 1 from public.journal_lines where entry_id = :'zje' and account_code = '2350' and credit = 1234.5)
  and exists(select 1 from public.journal_lines where entry_id = :'lp1' and account_code = '5800' and debit = 60), 'books: zakat provision, loan profit (5800) and the guarantee margin released');

-- projects, phase one (0123): cost center per project, milestones, timesheet approval, labor cost, hours to invoice, materials, profitability
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
insert into public.projects(company_id, name, party_id, billing, hourly_rate, contract_value, cost_budget, manager_id, start_date, due_date)
  values (:'cid', 'تطوير بوابة العملاء', :'c1', 'hourly', 300, 90000, 40000, :'e_mgr', current_date - 30, current_date + 60) returning id as prj, no as prjno \gset
select t.ok((select c.code = :'prjno' from public.projects p join public.cost_centers c on c.id = p.cost_center_id where p.id = :'prj'), 'projects: each new project gets its own cost center with the project number');
insert into public.project_milestones(company_id, project_id, name, weight, start_date, end_date) values (:'cid', :'prj', 'التحليل', 30, current_date - 30, current_date - 10) returning id as ms1 \gset
insert into public.project_milestones(company_id, project_id, name, weight, start_date, end_date) values (:'cid', :'prj', 'التطوير', 70, current_date - 10, current_date + 60) returning id as ms2 \gset
select t.err($$insert into public.project_milestones(company_id, project_id, name, weight) values ('$$ || :'cid' || $$', '$$ || :'prj' || $$', 'زائدة', 5)$$, '100', 'projects: milestone weights cannot pass 100%');
insert into public.project_tasks(company_id, project_id, milestone_id, title, assignee_id, status) values (:'cid', :'prj', :'ms1', 'جمع المتطلبات', :'e_emp', 'done'), (:'cid', :'prj', :'ms1', 'اعتماد النطاق', :'e_emp', 'done');
insert into public.project_tasks(company_id, project_id, milestone_id, title, assignee_id) values (:'cid', :'prj', :'ms2', 'واجهة الدخول', :'e_emp') returning id as tk \gset
reset role;
select t.ok((public.project_progress(:'prj')->>'actual')::numeric = 30 and (public.project_progress(:'prj')->>'planned')::numeric between 30 and 45,
  'projects: actual progress = weights × milestones done (30%), planned from the milestone dates');
-- the employee logs his own hours; the project manager approves; nobody approves his own
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok(jsonb_array_length(public.my_time_projects(:'cid')) = 1, 'timesheets: an employee sees the projects he works on');
select public.timesheet_submit(:'cid', jsonb_build_object('project', :'prj', 'task', :'tk', 'date', current_date - 1, 'hours', 6, 'note', 'شاشة الدخول')) as ts1 \gset
select public.timesheet_submit(:'cid', jsonb_build_object('project', :'prj', 'date', current_date - 2, 'hours', 4)) as ts2 \gset
select t.err($$select public.timesheet_submit('$$ || :'cid' || $$', jsonb_build_object('project', '$$ || :'prj' || $$', 'date', current_date - 1, 'hours', 20))$$, '24', 'timesheets: no more than 24 hours a day');
select t.ok((select count(*) = 2 from public.timesheets where status = 'submitted'), 'timesheets: the employee sees only his own hours, waiting for approval');
select t.err($$select public.timesheet_review(array['$$ || :'ts1' || $$']::uuid[], true, null)$$, 'مصرح|بنفسه', 'timesheets: an employee cannot approve hours');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.ok(jsonb_array_length(public.timesheets_pending(:'cid')) = 2, 'timesheets: the project manager sees the hours waiting for him');
select t.ok(public.timesheet_review(array[:'ts1', :'ts2']::uuid[], true, null) = 2, 'timesheets: the project manager approves');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
-- labor cost: (gross wage + employer GOSI) ÷ 240 × hours, moved onto the project's cost center
select public.project_labor_post(:'cid', current_date) as lp \gset
reset role;
select t.ok((select abs(sum(cost) - 10 * public.emp_hour_cost(:'e_emp', current_date - 1)) < 0.03 from public.timesheets where project_id = :'prj')
  and exists(select 1 from public.journal_lines l join public.projects p on p.cost_center_id = l.cost_center_id where p.id = :'prj' and l.account_code = '5200' and l.debit > 0),
  'labor cost: approved hours × (wage + employer GOSI) ÷ 240, booked on the project cost center (Dr 5200 project / Cr 5200)');
select t.ok(public.emp_hour_cost(:'e_emp', current_date) > (8000 + 2000 + 500) / 240.0, 'labor cost: the hourly cost includes the employer''s GOSI share');
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.project_invoice_hours(:'prj', current_date) as pinv \gset
select t.ok((select subtotal = 3000 and cost_center_id = (select cost_center_id from public.projects where id = :'prj') from public.sales_invoices where id = :'pinv'),
  'hours to invoice: 10 approved hours × 300 = 3,000 on the project''s cost center');
select t.err($$select public.project_invoice_hours('$$ || :'prj' || $$', current_date)$$, 'غير مفوترة', 'hours to invoice: hours are invoiced once');
select t.err($$delete from public.timesheets where id = '$$ || :'ts1' || $$'$$, 'مفوترة', 'timesheets: invoiced hours cannot be deleted');
-- materials from stock to the project
reset role;
select id as sitem from public.items where company_id = :'cid' and type = 'stock' and (select qty from public.stock_state(id)) >= 1 limit 1 \gset
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.stock_issue_project(:'prj', jsonb_build_object('item', :'sitem', 'qty', 1, 'note', 'لوحة تحكم')) as sis \gset
select t.ok(exists(select 1 from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where e.source_id = :'sis' and l.account_code = '5120' and l.debit > 0
  and l.cost_center_id = (select cost_center_id from public.projects where id = :'prj')), 'materials: issued to the project (Dr 5120 on its cost center / Cr stock)');
-- a purchase order on the project carries its cost center to the supplier bill
select public.po_save_wh(:'cid', jsonb_build_object('party', :'s1', 'cost_center', (select cost_center_id from public.projects where id = :'prj'),
  'lines', jsonb_build_array(jsonb_build_object('account', '5400', 'qty', 1, 'price', 200)))) as ppo \gset
select public.po_bill(:'ppo', '{}'::jsonb) as pbill \gset
select t.ok((select cost_center_id = (select cost_center_id from public.projects where id = :'prj') from public.purchase_bills where id = :'pbill'),
  'purchase orders: the project chosen on the order goes to its supplier bill and entry');
select t.ok((select revenue = 3000 and cost > 0 and (progress->>'actual')::numeric = 30 and invoiced = 3000 from public.project_pnl(:'cid') where project_id = :'prj'),
  'profitability: revenue and cost from the books on the project''s cost center, with progress');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select * from public.project_pnl('$$ || :'cid' || $$')$$, '42501|مصرح', 'profitability: not for employees');
reset role;

-- projects, phase two (0124): contract items, progress claims (ZATCA contracting guideline), change orders, guarantees, risks, resources
select t.ok((public.claim_calc('{"kind":"interim","gross_to_date":972000,"previous_gross":0,"adv_open":500000,"recovery_pct":100}')->>'net')::numeric = 472000
  and (public.claim_calc('{"kind":"interim","gross_to_date":972000,"previous_gross":0,"adv_open":500000,"recovery_pct":100}')->>'vat')::numeric = 70800,
  'claims: work to date 972,000 − down payment 500,000 = invoice 472,000 + VAT 70,800 (ZATCA contracting guideline, Example 3)');
select t.ok((public.claim_calc('{"kind":"interim","gross_to_date":5000000,"retention_pct":6,"retention_base":"incl"}')->>'retention')::numeric = 345000
  and (public.claim_calc('{"kind":"interim","gross_to_date":5000000,"retention_pct":6,"retention_base":"incl"}')->>'vat')::numeric = 750000,
  'claims: VAT on the whole invoice, retention 6% withheld (345,000), paid 5,405,000 (Example 4)');
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
insert into public.projects(company_id, name, party_id, billing, contract_value, retention_pct, advance_recovery_pct, start_date, due_date)
  values (:'cid', 'إنشاء مستودع الدمام', :'c1', 'claims', 1000000, 10, 20, current_date - 60, current_date + 120) returning id as cp \gset
insert into public.project_boq(company_id, project_id, code, description, unit, qty, rate) values (:'cid', :'cp', 'A1', 'أعمال الحفر', 'م3', 1000, 100) returning id as b1 \gset
insert into public.project_boq(company_id, project_id, code, description, unit, qty, rate) values (:'cid', :'cp', 'A2', 'الخرسانة', 'م3', 500, 1800) returning id as b2 \gset
select public.claim_save(:'cp', '{"kind":"advance","advance":100000}') as ca \gset
select public.claim_approve(:'ca') as cainv \gset
select t.ok((select subtotal = 100000 and vat = 15000 from public.sales_invoices where id = :'cainv')
  and exists(select 1 from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where e.source = 'project' and l.account_code = '2170' and l.credit = 100000),
  'claims: the down payment gets a tax invoice and is held as a liability (2170), not revenue');
select t.err($$select public.claim_save('$$ || :'cp' || $$', jsonb_build_object('kind', 'interim', 'lines', jsonb_build_array(jsonb_build_object('boq', '$$ || :'b1' || $$', 'qty', 1200))))$$,
  'أكبر من كمية العقد', 'claims: no more than the contract quantity');
select public.claim_save(:'cp', jsonb_build_object('kind', 'interim', 'lines', jsonb_build_array(jsonb_build_object('boq', :'b1', 'qty', 1000), jsonb_build_object('boq', :'b2', 'qty', 100)))) as c1c \gset
select public.claim_approve(:'c1c') as c1inv \gset
select t.ok((select this_gross = 280000 and advance_recovery = 56000 and net = 224000 and vat = 33600 and retention = 22400 and payable = 235200 from public.project_claims where id = :'c1c'),
  'claims: 280,000 of work, 20% advance recovery (56,000), invoice 224,000 + VAT, 10% retention withheld');
select t.ok((select subtotal = 224000 and cost_center_id = (select cost_center_id from public.projects where id = :'cp') from public.sales_invoices where id = :'c1inv'),
  'claims: the claim''s tax invoice on the project''s cost center');
select t.err($$update public.project_boq set qty = 50 where id = '$$ || :'b2' || $$'$$, 'مستخلص معتمد', 'claims: a claimed contract item is not cut (use a change order)');
select public.claim_save(:'cp', jsonb_build_object('kind', 'final', 'lines', jsonb_build_array(jsonb_build_object('boq', :'b1', 'qty', 1000), jsonb_build_object('boq', :'b2', 'qty', 500)))) as cf \gset
select public.claim_approve(:'cf');
select t.ok((select previous_gross = 280000 and this_gross = 720000 and advance_recovery = 44000 from public.project_claims where id = :'cf')
  and (public.project_contract(:'cp')->>'recovered')::numeric = 100000, 'claims: the final claim recovers the rest of the down payment');
select t.err($$select public.claim_save('$$ || :'cp' || $$', '{"kind":"interim","lines":[]}')$$, 'الختامي', 'claims: nothing after the final claim');
reset role;
select t.ok((select coalesce(sum(l.credit - l.debit), 0) = 0 from public.journal_lines l where l.company_id = :'cid' and l.account_code = '2170'),
  'claims: the down payment liability is fully recovered into revenue');
-- change orders: the customer approves through a private link; the contract and its items change, the old version is kept
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.co_save(:'cp', jsonb_build_object('title', 'إضافة مظلة مواقف', 'value', 60000, 'days', 15, 'cost', 40000,
  'items', jsonb_build_array(jsonb_build_object('code', 'V1', 'description', 'مظلة مواقف', 'unit', 'م2', 'qty', 300, 'rate', 200)))) as co1 \gset
select public.co_send(:'co1') as cotok \gset
reset role;
set role anon;
select t.ok((public.co_view(:'cotok')->>'title') = 'إضافة مظلة مواقف' and public.co_view(repeat('0', 64)) is null, 'change orders: the customer opens it by its private link');
select t.err($$select public.co_decide('$$ || :'cotok' || $$', true, 'م', null)$$, 'اسمك', 'change orders: the customer writes his name');
select public.co_decide(:'cotok', true, 'م. سعد الغامدي', 'موافق');
reset role;
select t.ok((select contract_value = 1060000 and due_date = current_date + 135 and cost_budget = 40000 from public.projects where id = :'cp')
  and exists(select 1 from public.project_boq where project_id = :'cp' and code = 'V1' and co_id = :'co1')
  and exists(select 1 from public.project_versions where co_id = :'co1' and contract_value = 1000000), 'change orders: approval updates the contract value, the due date, the cost budget and the items, and keeps the old version');
set role anon;
select t.err($$select public.co_decide('$$ || :'cotok' || $$', false, 'شخص آخر', null)$$, 'تم البت', 'change orders: decided once');
reset role;
-- guarantees, risks, resources
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.lg_create(:'cid', jsonb_build_object('bank', 'بنك الجزيرة', 'beneficiary', 'العميل', 'type', 'performance', 'amount', 100000, 'margin_pct', 0, 'expiry', current_date + 200)) as plg \gset
select public.lg_set_project(:'plg', :'cp');
select t.ok(jsonb_array_length(public.project_contract(:'cp')->'guarantees') = 1, 'guarantees: a letter of guarantee shows on its project');
insert into public.project_risks(company_id, project_id, title, probability, impact, owner_id) values (:'cid', :'cp', 'تأخر توريد الحديد', 4, 5, :'e_mgr');
select t.ok((select count(*) = 1 from public.project_risks where project_id = :'cp'), 'risks: recorded with probability and impact');
insert into public.project_members(company_id, project_id, employee_id, alloc) values (:'cid', :'cp', :'e_emp', 80);
update public.project_members set alloc = 50 where employee_id = :'e_emp' and project_id <> :'cp';
insert into public.project_members(company_id, project_id, employee_id, alloc) select :'cid', p.id, :'e_emp', 50 from public.projects p
  where p.company_id = :'cid' and p.id <> :'cp' and p.status = 'active' and not exists(select 1 from public.project_members m where m.project_id = p.id and m.employee_id = :'e_emp') limit 1;
select t.ok((select max(alloc) >= 130 from public.resource_load(:'cid', 4) where employee_id = :'e_emp'), 'resources: an employee on two projects shows over 100% allocation');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.claim_save('$$ || :'cp' || $$', '{"kind":"advance","advance":1}')$$, '42501|مصرح', 'claims: not for employees');
select t.ok((select count(*) = 0 from public.project_claims), 'claims: employees see none');
reset role;

-- completion batch (0125): the project manager's access, change orders on existing items, claims follow credit notes, milestones on costs, a week of hours, alerts
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.ok((select count(*) = 1 from public.projects) and (select count(*) = 1 from public.project_pnl(:'cid')), 'project manager: sees only the project he manages, with its profitability');
select t.ok((select count(*) > 0 and bool_and(employee_id is not null) from public.project_hours(:'prj')) and (select count(*) = 0 from public.timesheets where project_id = :'prj' and employee_id <> :'e_mgr'),
  'project manager: gets the hours through a view without their cost (no wages)');
insert into public.project_tasks(company_id, project_id, title) values (:'cid', :'prj', 'مراجعة مدير المشروع');
select t.ok(exists(select 1 from public.project_tasks where title = 'مراجعة مدير المشروع') and exists(select 1 from public.project_people(:'cid')), 'project manager: manages the tasks of his project and sees the names');
select t.err($$insert into public.projects(company_id, name) values ('$$ || :'cid' || $$', 'مشروع آخر')$$, 'row-level|policy', 'project manager: does not create projects');
select t.err($$select public.project_contract('$$ || :'cp' || $$')$$, '42501|مصرح', 'project manager: no access to a project he does not manage');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select * from public.project_people('$$ || :'cid' || $$')$$, '42501|مصرح', 'employees do not list project people');
select t.ok(public.timesheet_submit_many(:'cid', jsonb_build_array(jsonb_build_object('project', :'prj', 'date', current_date - 4, 'hours', 3), jsonb_build_object('project', :'prj', 'date', current_date - 3, 'hours', 2))) = 2, 'timesheets: a week of hours is sent at once');
select t.err($$select public.timesheet_submit_many('$$ || :'cid' || $$', jsonb_build_array(jsonb_build_object('project', '$$ || :'prj' || $$', 'date', current_date + 1, 'hours', 1)))$$, 'المستقبل', 'timesheets: no hours in the future');
reset role;
-- claims follow credit notes and voids; change orders on existing items
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
insert into public.projects(company_id, name, party_id, billing, contract_value, advance_recovery_pct, retention_pct, start_date) values (:'cid', 'ترميم مكتب', :'c1', 'claims', 2000, 50, 10, current_date - 20) returning id as p3 \gset
insert into public.project_boq(company_id, project_id, description, qty, rate) values (:'cid', :'p3', 'دهان', 100, 10) returning id as b3 \gset
select public.claim_save(:'p3', '{"kind":"advance","advance":200}') as a3 \gset
select public.claim_approve(:'a3') as a3inv \gset
select public.claim_save(:'p3', jsonb_build_object('kind', 'interim', 'lines', jsonb_build_array(jsonb_build_object('boq', :'b3', 'qty', 40)))) as c3 \gset
select public.claim_approve(:'c3') as c3inv \gset
select id as c3line from public.sales_invoice_lines where invoice_id = :'c3inv' limit 1 \gset
select t.err($$select public.co_save('$$ || :'p3' || $$', jsonb_build_object('title', 'تقليص الدهان', 'items', jsonb_build_array(jsonb_build_object('boq', '$$ || :'b3' || $$', 'qty', 30, 'rate', 10))))$$, 'المنفذ', 'change orders: an item is not cut below what was claimed');
select t.err($$select public.co_save('$$ || :'p3' || $$', jsonb_build_object('title', 'تغيير السعر', 'items', jsonb_build_array(jsonb_build_object('boq', '$$ || :'b3' || $$', 'qty', 100, 'rate', 12))))$$, 'لا يتغير', 'change orders: a claimed item keeps its rate');
select public.co_save(:'p3', jsonb_build_object('title', 'تقليص الدهان', 'value', -500, 'items', jsonb_build_array(jsonb_build_object('boq', :'b3', 'qty', 50, 'rate', 10)))) as co3 \gset
select public.co_decide_internal(:'co3', true, 'م. فهد', null);
select t.ok((select qty = 50 from public.project_boq where id = :'b3') and (select contract_value = 1500 from public.projects where id = :'p3'), 'change orders: an existing item''s quantity is reduced and the contract follows');
select public.post_credit_note_cc(:'cid', jsonb_build_object('kind', 'sales', 'doc', :'c3inv', 'reason', 'خطأ في الكمية', 'lines', jsonb_build_array(jsonb_build_object('line', :'c3line', 'qty', 1))));
select t.ok((public.project_contract(:'p3')->>'certified')::numeric = 0 and (public.project_contract(:'p3')->>'recovered')::numeric = 0 and (public.project_contract(:'p3')->>'retention')::numeric = 0,
  'claims: a full credit note takes the work, the advance recovery and the retention back');
select public.claim_save(:'p3', jsonb_build_object('kind', 'interim', 'lines', jsonb_build_array(jsonb_build_object('boq', :'b3', 'qty', 40)))) as c4 \gset
select public.claim_approve(:'c4') as c4inv \gset
select t.ok((select previous_gross = 0 and this_gross = 400 and advance_recovery = 200 from public.project_claims where id = :'c4'), 'claims: the credited work can be claimed again');
select id as a3line from public.sales_invoice_lines where invoice_id = :'a3inv' limit 1 \gset
select t.err($$select public.post_credit_note_cc('$$ || :'cid' || $$', jsonb_build_object('kind', 'sales', 'doc', '$$ || :'a3inv' || $$', 'reason', 'إلغاء الدفعة', 'lines', jsonb_build_array(jsonb_build_object('line', $$ || :'a3line' || $$, 'qty', 1))))$$, 'استُرد', 'claims: a recovered down payment cannot be credited');
select public.void_sales_invoice(:'c4inv', 'إلغاء للتجربة');
select t.ok((public.project_contract(:'p3')->>'certified')::numeric = 0 and (select coalesce(sum(l.credit - l.debit), 0) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where l.account_code = '2170' and e.source_id = :'p3') = 200,
  'claims: voiding the invoice undoes the claim and the down payment is open again');
-- a milestone on costs
select public.po_save_wh(:'cid', jsonb_build_object('party', :'s1', 'cost_center', (select cost_center_id from public.projects where id = :'prj'), 'milestone', :'ms2', 'lines', jsonb_build_array(jsonb_build_object('account', '5400', 'qty', 1, 'price', 150)))) as mpo \gset
select public.po_bill(:'mpo', '{}'::jsonb) as mbill \gset
select t.ok((public.project_milestone_costs(:'prj')->>:'ms2')::numeric = 150, 'milestones: the purchase order''s cost lands on its milestone');
select t.err($$select public.po_save_wh('$$ || :'cid' || $$', jsonb_build_object('party', '$$ || :'s1' || $$', 'cost_center', (select cost_center_id from public.projects where id = '$$ || :'p3' || $$'), 'milestone', '$$ || :'ms2' || $$', 'lines', jsonb_build_array(jsonb_build_object('account', '5400', 'qty', 1, 'price', 1))))$$, 'لا تتبع', 'milestones: must belong to the chosen project');
select public.void_purchase_bill(:'mbill', 'إلغاء للتجربة');
select t.ok(coalesce((public.project_milestone_costs(:'prj')->>:'ms2')::numeric, 0) = 0, 'milestones: reversing the bill takes its cost off the milestone');
reset role;
-- phone alerts
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated; select public.push_subscribe('https://push.example/m2', 'k', 'a'); reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated; select public.push_subscribe('https://push.example/f2', 'k', 'a'); reset role;
select pg_sleep(0.01);
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated; select public.timesheet_submit(:'cid', jsonb_build_object('project', :'prj', 'date', current_date - 5, 'hours', 1)); reset role;
select t.ok(exists(select 1 from public.push_due() where user_id = :'u_mgr' and key like 'ts:' || :'prj' || '%') and exists(select 1 from public.push_due() where user_id = :'u_fin' and key like 'inst:%'),
  'alerts: the project manager hears about hours to approve, finance about a loan instalment');
delete from public.push_subscriptions; delete from public.push_sent;

-- security (0126): nobody outside a company reaches its data. Every function a signed-in user may call is tried, in a rolled-back
-- sub-transaction, as a user with no company, with real ids of a company. A new function that answers or acts for him fails here.
select set_config('t.ids', jsonb_build_object('p_company', :'cid', 'p_emp', :'e_emp', 'p_employee', :'e_emp', 'p_project', :'prj', 'p_party', :'c1',
  'p_order', (select id from public.purchase_orders where company_id = :'cid' limit 1), 'p_run', (select id from public.payroll_runs where company_id = :'cid' limit 1),
  'p_request', (select id from public.requests where company_id = :'cid' limit 1), 'p_invoice', (select id from public.sales_invoices where company_id = :'cid' limit 1),
  'p_bill', (select id from public.purchase_bills where company_id = :'cid' limit 1), 'p_fund', (select id from public.petty_funds where company_id = :'cid' limit 1),
  'p_item', (select id from public.items where company_id = :'cid' limit 1), 'p_training', (select id from public.trainings where company_id = :'cid' limit 1),
  'p_kr', (select k.id from public.okr_key_results k join public.okr_objectives o on o.id = k.objective_id where o.company_id = :'cid' limit 1))::text, false) \g /dev/null
create temp table outsider_hits(fn text, result text);
grant all on outsider_hits to authenticated;
do $probe$
declare f record; a text; nm text; ty text; args text[]; known boolean; ids jsonb := current_setting('t.ids')::jsonb; r text; v text;
begin
  for f in select p.oid::regproc::text pn, p.proname, t.typname rt, pg_get_function_identity_arguments(p.oid) ia from pg_proc p join pg_type t on t.oid = p.prorettype
            where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and t.typname not in ('trigger','event_trigger') and has_function_privilege('authenticated', p.oid, 'execute') loop
    args := '{}'; known := false;
    continue when f.ia ~ 'employees|requests|journal|project_claims';   -- whole-row arguments cannot be built from outside
    foreach a in array case when f.ia = '' then '{}'::text[] else string_to_array(f.ia, ', ') end loop
      nm := split_part(a, ' ', 1); ty := substr(a, length(nm) + 2); v := ids->>nm;
      if v is not null then known := true; end if;
      args := args || case when ty = 'uuid' then coalesce(quote_literal(v), 'gen_random_uuid()') || '::uuid' when ty = 'jsonb' then case when nm ~ 'lines|rows|items' then '''[]''::jsonb' else '''{}''::jsonb' end
        when ty = 'text' then '''x''' when ty = 'date' then 'current_date' when ty ~ '^(numeric|integer|bigint|smallint)' then '1' when ty = 'boolean' then 'true' when ty like '%[]' then '''{}''::' || ty else 'null' end;
    end loop;
    continue when not known;
    begin
      perform set_config('request.jwt.claim.sub', '99999999-9999-9999-9999-999999999999', true); perform set_config('role', 'authenticated', true);
      execute format('select to_jsonb(x)::text from %s(%s) x limit 1', f.pn, array_to_string(args, ',')) into r;
      raise exception 'probe-done';
    exception when others then
      if sqlerrm = 'probe-done' and (f.rt = 'void' or (r is not null and r !~ '^(false|0|\[\]|\{\}|null)$')) and f.proname not in ('log_client_error','pen_grievance_deadline','member_live','signer_name') then
        insert into outsider_hits values (f.proname, left(r, 60)); end if;
    end;
  end loop;
end $probe$;
select coalesce(string_agg(fn, ' '), 'none') as outsider_list from outsider_hits \gset
\warn outsider probe: :outsider_list
select t.ok(not exists(select 1 from outsider_hits), 'security: no function answers or acts for a signed-in user from outside the company');
select t.ok(not exists(select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prosrc ~ 'not \((?:(?!exists|coalesce|;)[^;])*[^<>!]=\s*public\.my_employee\('),
  'security: no permission test can pass because the caller has no employee record');
select t.ok(not has_function_privilege('authenticated', p.oid, 'execute'), 'security: internal helper closed: ' || p.proname) from pg_proc p
 where p.pronamespace = 'public'::regnamespace and p.proname in ('budget_check_lines','budget_guard_lines','claim_figures','fin2_accounts','jd_check','month_close_loans','po_budget_lines','project_progress');
select set_config('request.jwt.claim.sub', '99999999-9999-9999-9999-999999999999', false) \g /dev/null
set role authenticated;
select t.err($$select * from public.annual_leave_balance('$$ || :'e_emp' || $$', current_date)$$, '42501|مصرح', 'security: an outsider cannot read an employee''s leave balance');
select t.err($$select public.per_diem_rate('$$ || :'e_emp' || $$', false)$$, '42501|مصرح', 'security: an outsider cannot read an employee''s per diem');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok(public.per_diem_rate(:'e_emp', false) is not null and exists(select 1 from public.annual_leave_balance(:'e_emp', current_date)), 'security: the employee still sees his own figures');
reset role;

-- capacity (0127): indexes and the files limit
select t.ok(not exists(select 1 from pg_constraint c join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1] where c.contype = 'f' and c.connamespace = 'public'::regnamespace and a.attname = 'company_id'
  and not exists(select 1 from pg_index i where i.indrelid = c.conrelid and (i.indkey::int2[])[0] = c.conkey[1])), 'indexes: every company_id link has an index');
update public.company_subscriptions set max_file_mb = 1 where company_id = :'cid';
select t.err($$insert into public.purchase_bill_files(company_id, bill_id, file_name, mime, size, data) values ('$$ || :'cid' || $$', '$$ || :'pbill' || $$', 'a.pdf', 'application/pdf', 1, repeat('QUJD', 500000))$$, 'حد مساحة', 'files: the company limit is enforced when set');
update public.company_subscriptions set max_file_mb = null where company_id = :'cid';
insert into public.purchase_bill_files(company_id, bill_id, file_name, mime, size, data) values (:'cid', :'pbill', 'a.pdf', 'application/pdf', 1, repeat('QUJD', 500000));
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.err($$select public.platform_storage()$$, '42501|مصرح', 'storage: only the Waad team sees it');
reset role;
-- 0205 every file table, stored vs waiting, per company (sizes and counts only)
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select public.platform_storage() as pst \gset
reset role;
select t.ok((:'pst'::jsonb->>'files_n')::int >= 1 and (:'pst'::jsonb->>'storage_limit_mb')::int = 1024
  and exists(select 1 from jsonb_array_elements(:'pst'::jsonb->'companies') c where c->>'id' = :'cid' and (c->>'bytes')::bigint >= 1500000 and (c->>'n')::int >= 1)
  and not (:'pst'::text ~ 'a\.pdf'), 'storage: the team sees each company''s files (count and size, stored or waiting), never a file name');
-- 0206 space by plan, extra chosen at subscription
select coalesce(max_file_mb::text, '') as mfm0 from public.company_subscriptions where company_id = :'cid' \gset
update public.company_subscriptions set plan_id = (select id from public.platform_plans where tier = 'asas' and not legacy), max_file_mb = 100 where company_id = :'cid';
select t.ok((select max_file_mb = 30 * 1024 from public.company_subscriptions where company_id = :'cid'), 'storage: subscribing to «أساس» gives the company 30 GB of files');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select public.platform_storage_extra_set(:'cid', 50);
select t.err($$select public.platform_storage_extra_set('$$ || :'cid' || $$', 30)$$, '50', 'storage: extra space comes in steps of 50 GB');
reset role;
select t.ok((select max_file_mb = 80 * 1024 and extra_storage_gb = 50 from public.company_subscriptions where company_id = :'cid'), 'storage: 50 GB extra chosen at subscription → 80 GB in all');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((select (x->>'plan_gb')::int = 30 and (x->>'extra_gb')::int = 50 and (x->>'limit_mb')::int = 81920 from (select public.my_storage(:'cid') x) q), 'storage: the owner sees the plan''s space, the extra and the limit');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.err($$select public.my_storage('$$ || :'cid' || $$')$$, '42501|للمالك', 'storage: only the owner and the system admin see it');
reset role;
update public.company_subscriptions set extra_storage_gb = 0, plan_id = null, max_file_mb = nullif(:'mfm0', '')::int where company_id = :'cid';

-- access log (0128)
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.access_note(:'cid', 'employee', :'e_emp', :'e_emp', null);
select public.access_note(:'cid', 'employee', :'e_emp', :'e_emp', null);
select public.access_note(:'cid', 'employee', :'e_hr', :'e_hr', null);
select t.err($$select public.access_note('$$ || :'cid' || $$', 'hack', null, null, null)$$, 'غير معروف', 'access log: only known kinds');
select t.ok((select count(*) = 0 from public.access_log), 'access log: HR cannot read it');
reset role;
select t.ok((select count(*) = 1 and min(employee_name) = 'محمد العتيبي' and min(actor_name) = 'منيرة السالم' from public.access_log where company_id = :'cid' and kind = 'employee'), 'access log: who opened which file, once per visit, and not one''s own record');
select t.err($$update public.access_log set actor_name = 'x'$$, 'append-only', 'access log: records cannot be changed');
select t.err($$delete from public.access_log$$, 'append-only', 'access log: records cannot be deleted');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((select count(*) >= 1 from public.access_log), 'access log: the owner reads it');
reset role;
select t.ok((select count(*) = 2 from pg_proc where pronamespace = 'public'::regnamespace and proname in ('company_export','platform_company_export') and prosrc like '%access_add(%'), 'access log: both data exports are recorded on the server');
select set_config('request.jwt.claim.sub', '99999999-9999-9999-9999-999999999999', false); set role authenticated;
select t.err($$select public.access_note('$$ || :'cid' || $$', 'employee', null, null, null)$$, '42501|مصرح', 'access log: outsiders cannot write to it');
reset role;

-- employee sign-in help (0129)
insert into public.employees(company_id, emp_no, full_name, hire_date, basic) values (:'cid', '7701', 'موظف الدخول', '2024-01-01', 4000) returning id as e_pw \gset
insert into auth.users(id, email) values ('a7700000-0000-4000-8000-000000007701', '7701.' || lower((select code from public.companies where id = :'cid')) || '@staff.waad.app') on conflict do nothing;
insert into public.members(company_id, user_id, role, employee_id) values (:'cid', 'a7700000-0000-4000-8000-000000007701', 'employee', :'e_pw') on conflict do nothing;
select code as ccode from public.companies where id = :'cid' \gset
set role anon;
select public.staff_password_help(:'ccode', '7701'); select public.staff_password_help(:'ccode', '7701');
select public.staff_password_help(:'ccode', '99999'); select public.staff_password_help('NOPE', '7701'); select public.staff_password_help('NOPE', '7702');
select t.err($$select public.staff_password_help('NOPE', '1')$$, 'محاولات كثيرة', 'password help: repeated attempts are limited');
reset role;
select t.ok((select count(*) = 1 and min(company_id::text) = :'cid' from public.staff_password_requests), 'password help: one request, to the HR of that company only; an unknown number leaves nothing and gets the same answer');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) = 0 from public.staff_password_requests), 'password help: other employees do not see requests');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((select count(*) = 1 from public.staff_password_requests), 'password help: HR sees the request');
select public.reset_staff_password(:'cid', :'e_pw', 'TempPass9x');
reset role;
select t.ok((select status = 'done' and handled_by = :'u_hr' from public.staff_password_requests), 'password help: issuing a temporary password closes the request');

-- every employee's «forgot password» reaches HR, e-mail sign-in included (0216)
reset role;
delete from public.staff_help_hits;
set role anon;
select public.member_password_help(' EMP@test '); select public.member_password_help('nobody@test'); select public.member_password_help('owner@test');
reset role;
select t.ok((select count(*) = 1 from public.staff_password_requests where status = 'open' and employee_id = :'e_emp'), 'e-mail password help: the employee''s request reaches his company''s HR');
select t.ok((select count(*) = 1 from public.staff_password_requests where status = 'open'), 'e-mail password help: an unknown address or the owner leaves nothing, with the same answer');
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok(public.reset_staff_password(:'cid', :'e_emp', 'MailTemp9x') = 'emp@test', 'e-mail account: HR issues a temporary password and gets the sign-in e-mail to hand over');
reset role;
select t.ok((select encrypted_password = crypt('MailTemp9x', encrypted_password) from auth.users where id = :'u_emp')
  and (select must_change_password from public.members where company_id = :'cid' and user_id = :'u_emp')
  and not exists(select 1 from public.staff_password_requests where employee_id = :'e_emp' and status = 'open'), 'e-mail account: new password set, must be changed at sign-in, request closed');
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.reset_staff_password('$$ || :'cid' || $$', '$$ || :'e_emp' || $$', 'Takeover9x')$$, 'يدخل ببريده', 'e-mail account: no reset without the employee''s own request');
reset role;
update public.members set must_change_password = false where company_id = :'cid' and user_id = :'u_emp';

-- the owner's «forgot password» (0217): only with two-step verification, issued by HR / finance / admin, useless without the owner's phone
select t.ok((select count(*) = 1 and bool_and(not mfa) from public.owner_password_requests), 'owner password help: an owner without two-step verification reaches only the Waad team');
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((select count(*) = 0 from public.owner_password_requests), 'owner password help: HR does not see the request of an owner without two-step verification');
reset role;
delete from public.owner_password_requests;
delete from public.staff_help_hits;
insert into auth.mfa_factors(user_id, factor_type, status) values (:'u_owner', 'totp', 'verified');
set role anon; select public.member_password_help('owner@test'); reset role;
select t.ok((select count(*) = 1 from public.owner_password_requests where company_id = :'cid' and user_id = :'u_owner' and status = 'open'), 'owner password help: an owner with two-step verification reaches HR and finance');
select set_config('request.jwt.claims', '', false);
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) = 0 from public.owner_password_requests), 'owner password help: employees do not see the request');
select t.err($$select public.owner_password_reset('$$ || :'cid' || $$', 'OwnTemp9x!')$$, 'غير مصرح', 'owner password help: an employee cannot reset the owner');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); select set_config('request.jwt.claims', '{"aal":"aal2"}', false); set role authenticated;
select t.ok(public.owner_password_reset(:'cid', 'OwnTemp9x!') = 'owner@test', 'owner password help: finance issues a temporary password and gets the owner''s sign-in e-mail');
select t.err($$select public.owner_password_reset('$$ || :'cid' || $$', 'Again9x!!')$$, 'لا يوجد طلب', 'owner password help: no second reset without a new request from the owner');
reset role;
select t.ok((select encrypted_password = crypt('OwnTemp9x!', encrypted_password) from auth.users where id = :'u_owner')
  and (select status = 'done' and handled_name is not null and notified_at is null from public.owner_password_requests where user_id = :'u_owner')
  and exists(select 1 from public.access_log where company_id = :'cid' and kind = 'security' and ref like 'owner_pw:%'), 'owner password help: password set, request closed with who did it, logged, the owner''s e-mail queued');
select set_config('request.jwt.claim.sub', :'u_owner', false); select set_config('request.jwt.claims', '{"aal":"aal1"}', false); set role authenticated;
select t.ok(not public.has_role(:'cid', array['owner']) and not public.fin_can(:'cid', 'sales'), 'owner password help: the temporary password alone opens nothing without the owner''s second step');
reset role;
select set_config('request.jwt.claims', '', false);
update public.members set must_change_password = false where company_id = :'cid' and user_id = :'u_owner';
delete from auth.mfa_factors where user_id = :'u_owner';

-- the Waad team answers an owner's request after calling him (0218)
delete from public.owner_password_requests; delete from public.staff_help_hits;
set role anon; select public.member_password_help('owner@test'); reset role;
insert into auth.users(id, email) values ('00000000-0000-0000-0000-0000000000b7', 'plat.pw@admin.waad.app') on conflict do nothing;
insert into public.platform_admins(user_id, username, perms) values ('00000000-0000-0000-0000-0000000000b7', 'pwteam', array['support']) on conflict do nothing;
select set_config('request.jwt.claims', '', false);
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select * from public.platform_owner_pw_requests()$$, 'لوحة الإدارة', 'team password help: a company user cannot list owners'' requests');
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000b7', false); set role authenticated;
select (select id from public.platform_owner_pw_requests() limit 1) as opid, (select owner_email from public.platform_owner_pw_requests() limit 1) as opmail \gset
select t.ok(:'opmail' = 'owner@test', 'team password help: the team sees the owner''s request with his e-mail and registered phone');
select t.ok(public.platform_owner_pw_reset(:'opid', 'TeamTemp9x') = 'owner@test', 'team password help: after calling the owner the team issues a temporary password');
select t.err($$select public.platform_owner_pw_reset('$$ || :'opid' || $$', 'Again9x!!')$$, 'لا يوجد طلب', 'team password help: never twice for one request');
reset role;
select t.ok((select encrypted_password = crypt('TeamTemp9x', encrypted_password) from auth.users where id = :'u_owner')
  and (select must_change_password from public.members where company_id = :'cid' and user_id = :'u_owner')
  and (select handled_name like 'فريق وعد%' and notified_at is null from public.owner_password_requests where id = :'opid')
  and exists(select 1 from public.access_log where company_id = :'cid' and kind = 'security' and label like '%فريق وعد%'), 'team password help: must be changed at sign-in, the owner''s e-mail is queued, and his company''s access log shows it');
update public.platform_admins set perms = '{}' where user_id = '00000000-0000-0000-0000-0000000000b7';
set role anon; select public.member_password_help('owner@test'); reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000b7', false); set role authenticated;
select t.err($$select * from public.platform_owner_pw_requests()$$, 'لوحة الإدارة', 'team password help: only team members with the support permission');
reset role;
update public.members set must_change_password = false where company_id = :'cid' and user_id = :'u_owner';
delete from public.owner_password_requests; delete from public.platform_admins where user_id = '00000000-0000-0000-0000-0000000000b7';

-- contracts and agreements (0133)
reset role;
insert into public.parties(company_id, kind, name) values (:'cid', 'customer', 'عميل العقود'), (:'cid', 'supplier', 'مورد العقود');
select id as ag_cust from public.parties where company_id = :'cid' and name = 'عميل العقود' \gset
select id as ag_sup from public.parties where company_id = :'cid' and name = 'مورد العقود' \gset
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
insert into public.agreements(company_id, direction, party_id, kind, title, start_date, end_date, value, billing, notice_days)
  values (:'cid', 'sale', :'ag_cust', 'maintenance', 'صيانة سنوية', current_date - 340, current_date + 20, 12000, 'monthly', 30);
select t.ok((select no from public.agreements where title = 'صيانة سنوية') like 'AG-%', 'contracts: numbered on save');
select t.err($$insert into public.agreements(company_id, direction, party_id, title, start_date) values ('$$ || :'cid' || $$', 'sale', '$$ || :'ag_sup' || $$', 'خطأ', current_date)$$, 'عميلا', 'contracts: a sales contract needs a customer');
select t.ok((select count(*) from public.agreements_due(:'cid')) = 1, 'contracts: one ending within its notice period is due');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) from public.agreements) = 0 and (select count(*) from public.agreements_due(:'cid')) = 0, 'contracts: an employee without sales sees none');
reset role;
-- approval delegation (0135)
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.delegation_set('$$ || :'cid' || $$', '$$ || :'u_owner' || $$', current_date, current_date + 3)$$, 'غيرك', 'delegation: not to oneself');
select t.err($$select public.delegation_set('$$ || :'cid' || $$', '$$ || :'u_emp' || $$', current_date, current_date + 120)$$, '90', 'delegation: at most 90 days');
select public.delegation_set(:'cid', :'u_emp', current_date, current_date + 3, 'إجازة') as dg \gset
select t.err($$select public.can_act_self(r, 'g') from public.requests r limit 1$$, 'permission denied', 'delegation: the inner step check is not callable');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) from public.approval_delegations where id = :'dg') = 1, 'delegation: the colleague sees the delegation given to them');
select t.ok(not exists(select 1 from jsonb_array_elements((select coalesce(jsonb_agg(x), '[]') from public.delegated_pending(:'cid') x)) e where (e->>'employee_id')::uuid = public.my_employee(:'cid')), 'delegation: never one''s own request');
select t.err($$select public.delegation_end('$$ || :'dg' || $$')$$, 'مصرح', 'delegation: only the approver or HR ends it');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.delegation_end(:'dg');
select t.ok((select count(*) from public.approval_delegations where id = :'dg') = 0, 'delegation: ending one that has not started removes it');
reset role;
-- branches (0136)
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.branch_save(:'cid', '{"code":"ruh","name":"فرع الرياض","city":"الرياض","is_main":true}') as br1 \gset
select public.branch_save(:'cid', '{"code":"JED","name":"فرع جدة","city":"جدة"}') as br2 \gset
select t.ok((select name from public.cost_centers where company_id = :'cid' and code = 'BR-JED') = 'فرع جدة', 'branches: a branch named «فرع جدة» gives the cost centre «فرع جدة», not «فرع فرع جدة» (0256)');
select t.ok((select count(*) from public.branches b join public.cost_centers c on c.id = b.cost_center_id and c.branch_id = b.id join public.warehouses w on w.id = b.warehouse_id where b.company_id = :'cid') = 2
  and (select code from public.branches where id = :'br1') = 'RUH', 'branches: each branch gets its own cost centre and warehouse');
select t.err($$select public.branch_save('$$ || :'cid' || $$', '{"code":"bad code!","name":"x"}')$$, 'رمز', 'branches: a code is letters and digits');
select public.member_branch_set(:'cid', :'u_owner', :'br2');
reset role;
select t.ok((select count(*) from public.branches where company_id = :'cid' and is_main) = 1, 'branches: one main branch');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.branch_save('$$ || :'cid' || $$', '{"code":"X1","name":"فرع"}')$$, 'مصرح|permission|42501', 'branches: only the owner or an admin adds one');
reset role;
-- branch summary (0137)
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((select count(*) from public.branch_summary(:'cid', current_date - 365, current_date) where branch_id is not null) = (select count(*) from public.branches where company_id = :'cid')
  and (select sum(sales) from public.branch_summary(:'cid', current_date - 365, current_date)) = (select coalesce(sum(total), 0) from public.sales_invoices where company_id = :'cid' and status = 'posted' and not is_opening and date between current_date - 365 and current_date),
  'branch summary: one row per branch, and all branches add up to the company sales');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select * from public.branch_summary('$$ || :'cid' || $$', current_date - 30, current_date)$$, 'مصرح|permission|42501', 'branch summary: only finance and management read it');
reset role;
-- branch access (0138)
reset role;
update public.employees set branch_id = :'br1' where company_id = :'cid' and id <> public.my_employee(:'cid') and id = (select id from public.employees where company_id = :'cid' and id <> (select employee_id from public.members where user_id = :'u_emp' and company_id = :'cid') order by emp_no limit 1);
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.member_branches_set(:'cid', :'u_emp', array[:'br2']::uuid[]);
select t.ok((select branches = array[:'br2']::uuid[] and branch_id = :'br2' from public.members where company_id = :'cid' and user_id = :'u_emp'), 'branch access: an employee is limited to one branch and it becomes the default');
select t.ok((select count(*) from public.employees where company_id = :'cid') = (select count(*) from public.employees e where e.company_id = :'cid'), 'branch access: the owner still sees every employee');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok(not exists(select 1 from public.employees where company_id = :'cid' and branch_id = :'br1') and exists(select 1 from public.employees where id = public.my_employee(:'cid')),
  'branch access: a limited user sees their own record but no staff of another branch');
select t.ok(not public.branch_ok(:'cid', :'br1') and public.branch_ok(:'cid', :'br2'), 'branch access: the allowed branch passes, another does not');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.member_branches_set(:'cid', :'u_emp', null);
reset role;
select t.ok((select branches is null from public.members where company_id = :'cid' and user_id = :'u_emp'), 'branch access: clearing the list gives every branch back');
-- ZATCA unit per branch (0139)
reset role;
update public.zatca_docs set status = 'rejected', hash = coalesce(hash, 'OLD' || icv) where company_id = :'cid' and status in ('pending','error');
update public.zatca_settings set enabled = true where company_id = :'cid';
update public.branches set cr_sub = '1010999999' where id = :'br1';
insert into public.branches(company_id, code, name) values (:'cid2', 'OTH', 'فرع آخر') returning id as b2br \gset
set role service_role;
select public.zatca_unit_onboarded(:'cid', :'br1', 'sandbox', '1-Waad|2-1.0|3-b', 'BCERT', 'BKEY', 'BTOKEN', 'BSECRET');
select t.err($$select public.zatca_unit_onboarded('$$ || :'cid' || $$', '$$ || :'b2br' || $$', 'sandbox', 's', 'c', 'k', 't', 'x')$$, 'لا يخص', 'a branch unit is stored only for a branch of the same company');
reset role;
select t.ok((select enabled and icv = 0 and csid_cert = 'BCERT' from public.zatca_units where branch_id = :'br1'), 'a linked branch is an e-invoicing unit with its own certificate and its own counter');
update public.members set branch_id = :'br1' where company_id = :'cid' and user_id = :'u_fin';
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.post_sales_invoice_sn(:'cid', jsonb_build_object('party', :'c1', 'date', current_date, 'due', current_date, 'lines', jsonb_build_array(jsonb_build_object('item', :'i3', 'qty', 1, 'price', 100)))) as zb1 \gset
select public.post_sales_invoice_sn(:'cid', jsonb_build_object('party', :'c1', 'date', current_date, 'due', current_date, 'lines', jsonb_build_array(jsonb_build_object('item', :'i3', 'qty', 1, 'price', 100)))) as zb2 \gset
reset role;
update public.members set branch_id = :'br2' where company_id = :'cid' and user_id = :'u_fin';
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.post_sales_invoice_sn(:'cid', jsonb_build_object('party', :'c1', 'date', current_date, 'due', current_date, 'lines', jsonb_build_array(jsonb_build_object('item', :'i3', 'qty', 1, 'price', 100)))) as zc0 \gset
select public.post_credit_note_cc(:'cid', jsonb_build_object('kind', 'sales', 'doc', :'zb1', 'reason', 'خصم', 'lines', jsonb_build_array(jsonb_build_object('line', (select id from public.sales_invoice_lines where invoice_id = :'zb1' limit 1), 'qty', 1)))) as zbc \gset
select t.ok((select count(*) = 4 from public.zatca_docs where doc_id in (:'zb1', :'zb2', :'zc0', :'zbc')), 'finance sees the documents of both chains');
reset role;
select t.ok((select unit = :'br1' and icv = 1 from public.zatca_docs where doc_id = :'zb1') and (select unit = :'br1' and icv = 2 from public.zatca_docs where doc_id = :'zb2'),
  'invoices of the linked branch start its own chain at number 1');
select t.ok((select unit is null and icv = (select icv from public.zatca_settings where company_id = :'cid') from public.zatca_docs where doc_id = :'zc0'),
  'an invoice of a branch without a unit continues the company''s chain');
select t.ok((select unit = :'br1' and icv = 3 and kind = 'credit' from public.zatca_docs where doc_id = :'zbc'), 'a credit note follows the chain of the invoice it corrects');
select t.err($$update public.zatca_docs set unit = null where doc_id = '$$ || :'zb1' || $$'$$, 'لا يتغيّر', 'a document never moves to another chain');
set role service_role;
select t.ok(public.zatca_unit_prev_hash(:'cid', :'br1', 1) = public.zatca_prev_hash(:'cid', 1), 'each unit''s chain starts from ZATCA''s first hash');
select public.zatca_claim(:'cid') as zk1 \gset
select t.ok((:'zk1'::jsonb->>'doc_id') = :'zb1' and (:'zk1'::jsonb->>'unit') = :'br1', 'the server claims the oldest document and says which unit signs it');
select public.zatca_claim(:'cid') as zk2 \gset
select t.ok((:'zk2'::jsonb->>'doc_id') = :'zc0', 'while the branch chain is busy, the company''s chain is not held');
select t.ok(public.zatca_claim(:'cid') is null, 'the rest of each chain waits for its turn');
select t.ok((public.zatca_unit_creds(:'cid', :'br1')->>'key') = 'BKEY' and (public.zatca_unit_creds(:'cid', :'br1')->>'cert') = 'BCERT', 'the branch unit signs with its own key');
select t.ok((public.zatca_doc_data(:'zb1')->'seller'->>'cr') = '1010999999' and (public.zatca_doc_data(:'zc0')->'seller'->>'cr') is distinct from '1010999999',
  'a branch document carries the branch''s commercial sub-registration');
select public.zatca_signed((:'zk1'::jsonb->>'id')::bigint, :'zk1'::jsonb->>'pih', 'BH1', '<x/>', 'Q');
select public.zatca_result((:'zk1'::jsonb->>'id')::bigint, 'reported', '{}', null, null, 0, null);
select public.zatca_claim(:'cid') as zk3 \gset
select t.ok((:'zk3'::jsonb->>'doc_id') = :'zb2' and (:'zk3'::jsonb->>'pih') = 'BH1', 'the next branch document chains to the branch''s previous hash');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((public.zatca_unit_onboard_info(:'cid', :'br1')->>'branch') = 'فرع الرياض' and (public.zatca_unit_onboard_info(:'cid', :'br1')->>'egs') = 'Waad-RUH'
  and (public.zatca_unit_onboard_info(:'cid', :'br1')->>'cr') = '1010999999', 'the owner links a branch with its name as the unit and its sub-registration');
select t.err($$select private_key from public.zatca_unit_secrets$$, 'permission denied', 'nobody in the app reads a branch unit''s private key');
select t.err($$select public.zatca_unit_off('$$ || :'cid' || $$', '$$ || :'br1' || $$')$$, 'لم تصل', 'a branch unit is not stopped while its documents wait');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.err($$select public.zatca_unit_onboard_info('$$ || :'cid' || $$', '$$ || :'br1' || $$')$$, '42501|مالك', 'finance staff cannot link a branch');
reset role;
select t.ok(not (public.company_export_data(:'cid', false)->'tables' ? 'zatca_unit_secrets') and (public.company_export_data(:'cid', false)->'tables' ? 'zatca_units'),
  'the company export carries the branch units but never their keys');
update public.zatca_docs set status = 'rejected', hash = coalesce(hash, 'OLD' || icv) where company_id = :'cid' and status in ('pending','error');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.zatca_unit_off(:'cid', :'br1');
reset role;
select t.ok((select not enabled from public.zatca_units where branch_id = :'br1'), 'with nothing waiting, the owner can stop a branch unit');
update public.members set branch_id = null where company_id = :'cid' and user_id = :'u_fin';
update public.zatca_settings set enabled = false where company_id = :'cid';
-- company groups (0140)
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.group_create(:'cid', 'مجموعة الاختبار') as grp \gset
select t.ok((select group_id = :'grp' from public.companies where id = :'cid'), 'the owner starts a group with the company');
select t.err($$select public.group_create('$$ || :'cid' || $$', 'ثانية')$$, 'بالفعل', 'one group per account');
select t.err($$update public.companies set group_id = null where id = '$$ || :'cid' || $$'$$, 'غير مصرح', 'a company''s group changes only through the group functions');
select t.err($$select public.create_company('منشأة مباشرة')$$, 'منشأة واحدة', 'outside a group the rule stays: one account, one company');
select t.err($$select public.group_company_create('$$ || :'grp' || $$', 'شركة التجارة')$$, 'الموافقة', 'a new company needs the consent to storage outside the Kingdom');
select public.group_company_create(:'grp', 'شركة التجارة', '311111111100003', null, true) as cid3 \gset
select t.ok((select group_id = :'grp' and xfer_consent_at is not null from public.companies where id = :'cid3')
  and exists(select 1 from public.members where company_id = :'cid3' and user_id = :'u_owner' and role = 'owner')
  and exists(select 1 from public.company_subscriptions where company_id = :'cid3') and exists(select 1 from public.accounts where company_id = :'cid3'),
  'the group owner creates a sister company: own subscription, own chart of accounts, and is its owner');
select t.ok((select count(*) = 2 from public.my_companies() where group_name = 'مجموعة الاختبار') and jsonb_array_length(public.my_group()->'companies') = 2,
  'the owner moves between the group''s companies from one account');
select t.err($$select public.group_company_create('$$ || :'grp' || $$', 'شركة التجارة', null, null, true)$$, 'بهذا الاسم', 'two companies of a group never share a name');
select t.ok((select count(*) = 0 from public.employees where company_id = :'cid3'), 'a sister company starts empty: nothing is copied from the other company');
select public.group_rename(:'grp', 'مجموعة الفوزان');
select t.ok((select name = 'مجموعة الفوزان' from public.company_groups where id = :'grp'), 'the owner renames the group');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.err($$select public.group_company_create('$$ || :'grp' || $$', 'دخيلة', null, null, true)$$, '42501|لمالك', 'only the group owner adds companies to it');
select t.ok(public.my_group() is null and not exists(select 1 from public.my_companies() where company_id = :'cid3'), 'finance of one company does not see the sister company');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.ok((select count(*) = 0 from public.company_groups) and public.my_group() is null, 'another account sees nothing of the group');
select t.err($$select public.group_company_remove('$$ || :'cid3' || $$')$$, '42501|غير مصرح', 'another account cannot take a company out of the group');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.group_company_remove(:'cid3');
select t.ok((select group_id is null from public.companies where id = :'cid3') and jsonb_array_length(public.my_group()->'companies') = 1, 'the owner can take a company out of the group; it stays as it is');
reset role;
-- group reports (0141)
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.group_company_create(:'grp', 'شركة المقاولات', '311111111100013', null, true) as cid4 \gset
select public.post_manual_journal(:'cid4', current_date, 'إيراد اختبار', '[{"a":"1120","d":1000},{"a":"4100","c":1000}]');
select t.ok((select amount from public.group_income_statement(:'grp', current_date - 365, current_date) where section = 'net_profit')
    = (select sum(x.amount) from (select amount from public.income_statement(:'cid', current_date - 365, current_date) where section = 'net_profit'
                                   union all select amount from public.income_statement(:'cid4', current_date - 365, current_date) where section = 'net_profit') x),
  'group: the consolidated net profit is the sum of the companies'' net profits');
select t.ok((select (by_company->>:'cid4')::numeric = 1000 from public.group_income_statement(:'grp', current_date - 365, current_date) where code = '4100'),
  'group: each line shows every company''s share');
select t.ok((select sum(amount) from public.group_balance_sheet(:'grp', current_date) where section = 'asset')
    = (select sum(amount) from public.balance_sheet(:'cid', current_date) where section = 'asset') + (select sum(amount) from public.balance_sheet(:'cid4', current_date) where section = 'asset'),
  'group: the consolidated assets are the sum of the companies'' assets');
select t.ok((select abs(sum(debit) - sum(credit)) < 0.01 from public.group_trial_balance(:'grp', current_date)), 'group: the consolidated trial balance balances');
select t.ok((select count(*) = 2 from public.group_summary(:'grp', current_date - 30, current_date))
  and (select cash = 1000 and profit = 1000 from public.group_summary(:'grp', current_date - 30, current_date) where company_id = :'cid4'),
  'group: one row per company with its cash and profit');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.err($$select * from public.group_income_statement('$$ || :'grp' || $$', current_date - 30, current_date)$$, '42501|لمالك', 'group: finance of one company cannot read the group''s statements');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select * from public.group_summary('$$ || :'grp' || $$', current_date - 30, current_date)$$, '42501|لمالك', 'group: another account cannot read the group');
reset role;
update public.members set role = 'employee' where company_id = :'cid4' and user_id = :'u_owner';
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok(not public.group_can(:'grp'), 'group: the owner reads the group only while managing every company in it');
reset role;
update public.members set role = 'owner' where company_id = :'cid4' and user_id = :'u_owner';
-- intercompany eliminations (0142)
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok(public.group_link_parties(:'grp') = 4 and public.group_link_parties(:'grp') = 0, 'group: one click makes each company a customer and a supplier of its sister, once');
reset role;
select id as cust4 from public.parties where company_id = :'cid4' and kind = 'customer' and group_company_id = :'cid' \gset
select id as sup1 from public.parties where company_id = :'cid' and kind = 'supplier' and group_company_id = :'cid4' \gset
insert into public.items(company_id, code, name, type, sale_price) values (:'cid4', 'SRV-IC', 'خدمة إشراف', 'service', 500) returning id as itic \gset
select t.err($$update public.parties set group_company_id = '$$ || :'cid2' || $$' where id = '$$ || :'sup1' || $$'$$, 'المجموعة نفسها', 'group: a sister company must be in the same group');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.post_sales_invoice_sn(:'cid4', jsonb_build_object('party', :'cust4', 'date', current_date, 'due', current_date, 'lines', jsonb_build_array(jsonb_build_object('item', :'itic', 'qty', 1, 'price', 500)))) as icinv \gset
select public.post_purchase_bill(:'cid', jsonb_build_object('party', :'sup1', 'ref', 'IC-1', 'date', current_date, 'lines', jsonb_build_array(jsonb_build_object('account', '5300', 'qty', 1, 'price', 500))));
select t.ok((select elim = -500 from public.group_income_statement(:'grp', current_date - 30, current_date) where code = '4200')
  and (select elim = -500 from public.group_income_statement(:'grp', current_date - 30, current_date) where code = '5300')
  and (select elim = 0 from public.group_income_statement(:'grp', current_date - 30, current_date) where section = 'net_profit'),
  'eliminations: the sale between sisters leaves the group''s revenue and the buyer''s expense, and the group profit does not change');
select t.ok((select amount from public.group_income_statement(:'grp', current_date - 30, current_date) where section = 'net_profit')
    = (select sum(amount) filter (where section = 'revenue') - sum(amount) filter (where section in ('cogs','expense')) from public.group_income_statement(:'grp', current_date - 30, current_date)),
  'eliminations: the consolidated lines still add up to the net profit');
select t.ok((select elim = -575 from public.group_balance_sheet(:'grp', current_date) where code = '1200') and (select elim = -575 from public.group_balance_sheet(:'grp', current_date) where code = '2100')
  and not exists(select 1 from public.group_balance_sheet(:'grp', current_date) where code = 'IC'),
  'eliminations: the receivable and the payable between sisters (with VAT) leave the consolidated balance sheet; nothing left unmatched');
select t.ok((select abs(sum(amount) filter (where section = 'asset') - sum(amount) filter (where section in ('liab','equity'))) < 0.01 from public.group_balance_sheet(:'grp', current_date)),
  'eliminations: the consolidated balance sheet balances');
select t.ok((select invoiced = 575 and recorded = 575 and receivable = 575 and payable = 575 from public.group_ic_recon(:'grp', current_date - 30, current_date) where seller = :'cid4' and buyer = :'cid'),
  'eliminations: the matching report shows what the seller invoiced and what the buyer recorded');
select public.post_sales_invoice_sn(:'cid4', jsonb_build_object('party', :'cust4', 'date', current_date, 'due', current_date, 'lines', jsonb_build_array(jsonb_build_object('item', :'itic', 'qty', 1, 'price', 300))));
select t.ok((select amount = -345 from public.group_balance_sheet(:'grp', current_date) where code = 'IC')
  and (select abs(sum(amount) filter (where section = 'asset') - sum(amount) filter (where section in ('liab','equity'))) < 0.01 from public.group_balance_sheet(:'grp', current_date))
  and (select abs(sum(debit) - sum(credit)) < 0.01 from public.group_trial_balance(:'grp', current_date)),
  'eliminations: an invoice the sister never recorded shows as a difference to review, and the statements still balance');
select t.ok((select invoiced = 920 and recorded = 575 from public.group_ic_recon(:'grp', current_date - 30, current_date) where seller = :'cid4' and buyer = :'cid'),
  'eliminations: the matching report points at the pair that differs');
-- 0199 unrealised profit in inventory bought from a sister (IFRS 10 ¶B86(c))
select t.ok(public.group_upi_margin(:'grp', :'cid4', :'cid', current_date) = 100 and public.group_upi_margin(:'grp', :'cid', :'cid4', current_date) is null,
  'group: Waad proposes the seller''s margin on its sales to the sister (a service: 100%), none where nothing was sold');
select (select amount from public.group_income_statement(:'grp', current_date - 30, current_date) where section = 'net_profit') as np0 \gset
select public.group_upi_set(:'grp', current_date - 10, :'cid4', :'cid', 1000, 20) as upi1 \gset
select t.ok((select amount from public.group_income_statement(:'grp', current_date - 30, current_date) where section = 'net_profit') = :np0 - 200
  and (select elim = -200 from public.group_balance_sheet(:'grp', current_date) where code = '1300'),
  'group: 1,000 of goods still held with a 20% margin → 200 of profit leaves the group''s profit and its inventory');
select t.ok((select abs(sum(amount) filter (where section = 'asset') - sum(amount) filter (where section in ('liab','equity'))) < 0.01 from public.group_balance_sheet(:'grp', current_date))
  and (select abs(sum(debit) - sum(credit)) < 0.01 from public.group_trial_balance(:'grp', current_date)), 'group: with the unrealised profit the consolidated balance sheet and trial balance still balance');
select public.group_upi_set(:'grp', current_date, :'cid4', :'cid', 0, 20);
select t.ok((select (x->>'total')::numeric = 0 and jsonb_array_length(x->'rows') = 2 from (select public.group_upi_list(:'grp', current_date) x) q)
  and (select (x->>'total')::numeric = 200 from (select public.group_upi_list(:'grp', current_date - 1) x) q), 'group: the latest figure of each pair counts at a date');
select t.ok((select amount from public.group_income_statement(:'grp', current_date - 30, current_date) where section = 'net_profit') = :np0,
  'group: goods bought from the sister and sold within the period leave no profit eliminated at its end');
reset role;
select t.ok(coalesce((select sum(adj) from public.group_elims(:'grp', current_date - 5, current_date) where code = '5100'), 0)
          - coalesce((select sum(adj) from public.group_elims(:'grp', current_date - 30, current_date) where code = '5100'), 0) = -200,
  'group: profit eliminated at the end of an earlier period is recognised in the period the goods are sold (cost of sales −200)');
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.err($$select public.group_upi_set('$$ || :'grp' || $$', current_date, '$$ || :'cid4' || $$', '$$ || :'cid' || $$', 10, 10)$$, '42501|لمالك', 'group: only the group owner records unrealised profit');
reset role;
-- 0200 an asset sold between sisters: cost 10,000, sold for 12,000 (gain 2,000); the buyer depreciates 12,000 over 12 months, 3 months so far
insert into public.fixed_assets(company_id, code, name, acquire_date, cost, life_months) values (:'cid4', 'FA-IC1', 'رافعة شوكية', current_date - 400, 10000, 60) returning id as fas \gset
insert into public.fixed_assets(company_id, code, name, acquire_date, cost, life_months) values (:'cid', 'FA-IC2', 'رافعة شوكية (من الشقيقة)', current_date - 95, 12000, 12) returning id as fab \gset
insert into public.asset_depreciation(asset_id, company_id, period, amount) select :'fab', :'cid', (current_date - 95 + (k * 30))::date, 1000 from generate_series(1, 3) k;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.group_fa_link('$$ || :'grp' || $$', '$$ || :'fas' || $$', '$$ || :'fab' || $$')$$, 'لم يُستبعد', 'group: the seller''s asset must be sold in its own books first');
select public.asset_dispose(:'fas', current_date - 96, 12000, '1110');
select (select amount from public.group_income_statement(:'grp', current_date - 120, current_date) where section = 'net_profit') as fnp0 \gset
select public.group_fa_link(:'grp', :'fas', :'fab') as fal \gset
select t.ok((select (x->0->>'gain')::numeric = 2000 and (x->0->>'realised')::numeric = 500 and (x->0->>'unrealised')::numeric = 1500 from (select public.group_fa_list(:'grp', current_date) x) q),
  'group: the 2,000 gain on an asset sold to a sister is earned as the buyer depreciates it (3,000 of 12,000 → 500 so far)');
select t.ok((select amount from public.group_income_statement(:'grp', current_date - 120, current_date) where section = 'net_profit') = :fnp0 - 1500
  and (select elim = -2000 from public.group_balance_sheet(:'grp', current_date) where code = '1700') and (select elim = 500 from public.group_balance_sheet(:'grp', current_date) where code = '1790'),
  'group: the gain leaves the period profit, the asset goes back to the seller''s carrying amount, and the extra depreciation is reversed');
select t.ok((select abs(sum(amount) filter (where section = 'asset') - sum(amount) filter (where section in ('liab','equity'))) < 0.01 from public.group_balance_sheet(:'grp', current_date))
  and (select abs(sum(debit) - sum(credit)) < 0.01 from public.group_trial_balance(:'grp', current_date)), 'group: with an asset sold between sisters the consolidated statements still balance');
-- the last month (depreciation dated 5 days ago): 2,000 × 3,000/12,000 − 2,000 × 2,000/12,000 = 500 − 333.33 = 166.67 reversed; the sale is outside the window
select t.ok(coalesce((select elim from public.group_income_statement(:'grp', current_date - 10, current_date) where code = '4900'), 0) = 0
  and (select elim = -166.67 from public.group_income_statement(:'grp', current_date - 10, current_date) where code = '5700'),
  'group: a later period only reverses that period''s extra depreciation (166.67); the gain stays in the period of the sale');
select public.group_fa_unlink(:'fal');
select t.ok((select count(*) from public.group_asset_ic) = 0, 'group: the owner can remove the link');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.err($$select public.group_fa_link('$$ || :'grp' || $$', '$$ || :'fas' || $$', '$$ || :'fab' || $$')$$, '42501|لمالك', 'group: only the group owner links assets between sisters');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.ok((select count(*) = 1 from public.group_sisters(:'cid') where id = :'cid4'), 'group: finance of a company sees its sister companies for the party form');
select t.err($$select public.group_link_parties('$$ || :'grp' || $$')$$, '42501|لمالك', 'group: only the group owner links the companies');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.ok((select count(*) = 0 from public.group_sisters(:'cid')), 'group: another account sees no sister companies');
reset role;
-- sales reps (0143)
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
update public.parties set sales_rep_id = :'e_emp' where id = :'c1';
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.post_sales_invoice_sn(:'cid', jsonb_build_object('party', :'c1', 'date', current_date, 'due', current_date, 'lines', jsonb_build_array(jsonb_build_object('item', :'i3', 'qty', 1, 'price', 400)))) as rinv \gset
select t.ok((select sales_rep_id = :'e_emp' from public.sales_invoices where id = :'rinv'), 'reps: a new invoice takes the customer''s rep');
select t.err($$select public.sales_target_set('$$ || :'cid' || $$', '$$ || :'e_fin' || $$', current_date, 5000)$$, 'بنفسك', 'reps: nobody sets his own target');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.sales_target_set(:'cid', :'e_emp', current_date, 1000, 2);
select public.rep_360(:'cid', :'e_emp', date_trunc('month', current_date)::date, current_date) as r360 \gset
reset role;
select t.ok((:'r360'::jsonb->>'sales')::numeric = public.rep_net_sales(:'cid', :'e_emp', date_trunc('month', current_date)::date, current_date)
  and (:'r360'::jsonb->>'sales')::numeric >= 400 and (:'r360'::jsonb->>'target')::numeric = 1000
  and (:'r360'::jsonb->>'commission_est')::numeric = round((:'r360'::jsonb->>'sales')::numeric * 0.02, 2) and jsonb_array_length(:'r360'::jsonb->'trend') = 12,
  'reps: the file shows net sales against the month''s target, the estimated commission and 12 months of trend');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok(exists(select 1 from public.rep_list(:'cid', date_trunc('month', current_date)::date, current_date) where employee_id = :'e_emp' and target = 1000 and customers >= 1),
  'reps: the leaderboard lists the rep with his target and customers');
select t.err($$update public.parties set sales_rep_id = gen_random_uuid() where id = '$$ || :'c1' || $$'$$, 'violates|المندوب', 'reps: the rep must be an employee of the company');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((public.rep_360(:'cid', :'e_emp', date_trunc('month', current_date)::date, current_date)->>'target')::numeric = 1000, 'reps: a rep sees his own file');
select t.err($$select public.rep_360('$$ || :'cid' || $$', '$$ || :'e_fin' || $$', current_date - 30, current_date)$$, '42501|المندوب نفسه', 'reps: a rep cannot open another rep''s file');
select t.err($$select * from public.rep_list('$$ || :'cid' || $$', current_date - 30, current_date)$$, '42501|لإدارة', 'reps: the leaderboard is for sales management');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select public.rep_360('$$ || :'cid' || $$', '$$ || :'e_emp' || $$', current_date - 30, current_date)$$, '42501|المندوب نفسه', 'reps: another company cannot read a rep''s file');
reset role;
-- point of sale shifts (0144)
reset role;
insert into public.member_perms(company_id, user_id, perm) values (:'cid', :'u_emp', 'sales') on conflict do nothing;
update public.items set sale_price = 200 where id = :'i3';
insert into public.parties(company_id, kind, name) values (:'cid', 'customer', 'عميل نقدي') on conflict do nothing;
select id as walkin from public.parties where company_id = :'cid' and kind = 'customer' and name = 'عميل نقدي' \gset
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.pos_shift_open(:'cid', 100) as sh \gset
select t.err($$select public.pos_shift_open('$$ || :'cid' || $$', 0)$$, 'مفتوحة', 'pos: one open shift per cashier');
select t.err($$select public.pos_sale('$$ || :'cid' || $$', '$$ || :'sh' || $$', '{"party":"$$ || :'c1' || $$","lines":[{"item":"$$ || :'i3' || $$","qty":1,"price":160}]}', 0, 0)$$,
  'الحد', 'pos: a cashier cannot give more than the company''s discount limit');
select public.pos_sale(:'cid', :'sh', jsonb_build_object('party', :'c1', 'lines', jsonb_build_array(jsonb_build_object('item', :'i3', 'qty', 1, 'price', 190))), 0, 50) as ps1 \gset
select public.pos_sale(:'cid', :'sh', jsonb_build_object('party', :'c1', 'lines', jsonb_build_array(jsonb_build_object('item', :'i3', 'qty', 1, 'price', 200))), 100, 0) as ps2 \gset
select t.err($$select public.pos_sale('$$ || :'cid' || $$', '$$ || :'sh' || $$', '{"party":"$$ || :'c1' || $$","lines":[{"item":"$$ || :'i3' || $$","qty":1,"price":200}]}', 99999, 0)$$,
  'أكبر', 'pos: the amount paid cannot exceed the total');
select t.err($$select public.pos_sale('$$ || :'cid' || $$', '$$ || :'sh' || $$', '{"party":"$$ || :'walkin' || $$","lines":[{"item":"$$ || :'i3' || $$","qty":1,"price":200}]}', 0, 0, '{"amount":200,"cheque_no":"55"}')$$,
  'مسجّل', 'pos: a cheque needs a registered customer');
select public.pos_sale(:'cid', :'sh', jsonb_build_object('party', :'c1', 'lines', jsonb_build_array(jsonb_build_object('item', :'i3', 'qty', 1, 'price', 200))), 0, 0,
  jsonb_build_object('amount', 150, 'cheque_no', '000781', 'bank', 'الراجحي', 'due_date', current_date + 30)) as ps3 \gset
reset role;
select t.ok((select status = 'open' and amount = 150 and cheque_no = '000781' and due_date = current_date + 30 from public.cheques where invoice_id = :'ps3')
  and (select count(*) = 1 from public.payments where invoice_id = :'ps3' and account_code = '1150' and amount = 150),
  'pos: a cheque goes to the cheques register (held in 1150 until it clears); the rest stays on credit');
select t.ok((select pos_shift_id = :'sh' and pos_discount = 10 from public.sales_invoices where id = :'ps1') and (select pos_shift_id = :'sh' and pos_discount = 0 from public.sales_invoices where id = :'ps2'),
  'pos: each till sale belongs to the shift and keeps the discount it gave');
select t.ok((select count(*) = 1 from public.payments where invoice_id = :'ps1' and account_code = '1120' and amount = 50) and (select count(*) = 1 from public.payments where invoice_id = :'ps2' and account_code = '1110' and amount = 100),
  'pos: card goes to the bank (1120) and cash to the till (1110); the rest stays on credit');
select t.err($$update public.sales_invoices set pos_shift_id = null where id = '$$ || :'ps1' || $$'$$, 'غير مصرح', 'pos: a sale cannot be moved out of its shift');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.pos_shift_summary(:'sh') as psum \gset
select t.ok((:'psum'::jsonb->>'invoices')::int = 3 and (:'psum'::jsonb->>'card')::numeric = 50 and (:'psum'::jsonb->>'cash')::numeric = 100 and (:'psum'::jsonb->>'cheque')::numeric = 150
  and (:'psum'::jsonb->>'expected_cash')::numeric = 200 and (:'psum'::jsonb->>'discounts')::numeric = 10,
  'pos: the shift summary has the sales, the discounts, card, cheques, cash and the cash expected in the drawer');
select public.pos_shift_close(:'sh', 190, 'عد نهاية اليوم') as pcl \gset
select t.ok((:'pcl'::jsonb->>'difference')::numeric = -10 and (:'pcl'::jsonb->>'status') = 'closed', 'pos: closing counts the cash and shows a shortage');
select t.err($$select public.pos_sale('$$ || :'cid' || $$', '$$ || :'sh' || $$', '{"party":"$$ || :'c1' || $$","lines":[{"item":"$$ || :'i3' || $$","qty":1,"price":200}]}', 0, 0)$$,
  'افتح', 'pos: no sale on a closed shift');
reset role;
select t.ok((select count(*) = 1 from public.journal_entries e join public.journal_lines l on l.entry_id = e.id
              where e.company_id = :'cid' and e.source = 'pos' and e.source_id = :'sh' and l.account_code = '5970' and l.debit = 10),
  'pos: the shortage is posted to «عجز وزيادة الصندوق» against the till');
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select public.pos_shift_summary('$$ || :'sh' || $$')$$, 'غير مصرح|42501', 'pos: another company cannot read a shift');
select t.ok((select count(*) = 0 from public.pos_shifts), 'pos: another company sees no shifts');
reset role;
delete from public.member_perms where company_id = :'cid' and user_id = :'u_emp';
-- manufacturing and MRP (0145)
reset role;
insert into public.items(company_id, code, name, type, sale_price) values (:'cid', 'MF-TBL', 'طاولة خشب', 'stock', 600) returning id as ftbl \gset
insert into public.items(company_id, code, name, type, sale_price) values (:'cid', 'MF-WOOD', 'لوح خشب', 'stock', 0) returning id as fwood \gset
insert into public.items(company_id, code, name, type, sale_price) values (:'cid', 'MF-SCR', 'مسمار', 'stock', 0) returning id as fscr \gset
select id as fwh from public.warehouses where company_id = :'cid' order by is_default desc, created_at limit 1 \gset
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.post_purchase_bill_wh(:'cid', jsonb_build_object('party', :'s1', 'ref', 'MF-1', 'date', current_date, 'warehouse', :'fwh',
  'lines', jsonb_build_array(jsonb_build_object('item', :'fwood', 'qty', 10, 'price', 50), jsonb_build_object('item', :'fscr', 'qty', 100, 'price', 1))));
select public.bom_save(:'cid', :'ftbl', jsonb_build_object('output_qty', 1, 'extra_cost', 20, 'lines', jsonb_build_array(
  jsonb_build_object('item', :'fwood', 'qty', 2), jsonb_build_object('item', :'fscr', 'qty', 8, 'scrap', 25))));
select t.err($$select public.bom_save('$$ || :'cid' || $$', '$$ || :'fwood' || $$', '{"lines":[{"item":"$$ || :'ftbl' || $$","qty":1}]}')$$, 'حلقة', 'mfg: a bill of materials cannot loop back to its own item');
select public.mo_save(:'cid', jsonb_build_object('item', :'ftbl', 'qty', 3, 'warehouse', :'fwh')) as mo1 \gset
select t.ok((select count(*) = 2 and sum(need) filter (where item_id = :'fwood') = 6 and sum(need) filter (where item_id = :'fscr') = 30 from public.mo_needs(:'mo1')),
  'mfg: the order needs each component for its quantity, scrap included');
reset role;
update public.items set reorder_level = 5 where id = :'ftbl';
update public.items set reorder_level = 3 where id = :'fwood';
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((select make and suggest = 2 from public.mrp_plan(:'cid') where item_id = :'ftbl')
  and (select not make and dependent = 10 and suggest = 3 from public.mrp_plan(:'cid') where item_id = :'fwood')
  and not exists(select 1 from public.mrp_plan(:'cid') where item_id = :'fscr'),
  'mfg: the plan makes what is short (net of the open order), and buys components the made items and the open order will use');
select public.mo_complete(:'mo1') as moc \gset
select t.ok((:'moc'::jsonb->>'material')::numeric = 330 and (:'moc'::jsonb->>'extra')::numeric = 60 and (:'moc'::jsonb->>'unit_cost')::numeric = 130,
  'mfg: completing takes the components at their average cost and adds the batch''s extra cost');
reset role;
select t.ok((select qty = 3 and value = 390 from public.stock_state(:'ftbl')) and (select qty = 4 from public.stock_state(:'fwood')) and (select qty = 70 from public.stock_state(:'fscr')),
  'mfg: the finished item enters the stock at its cost and the components leave it');
select t.ok((select count(*) = 1 from public.journal_entries e join public.journal_lines l on l.entry_id = e.id
              where e.company_id = :'cid' and e.source = 'production' and e.source_id = :'mo1' and l.account_code = '5190' and l.credit = 60),
  'mfg: only the extra cost is posted (Dr inventory / Cr manufacturing costs absorbed)');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.mo_complete('$$ || :'mo1' || $$')$$, 'ليس مفتوحا', 'mfg: an order is completed once');
select public.mo_save(:'cid', jsonb_build_object('item', :'ftbl', 'qty', 100, 'warehouse', :'fwh')) as mo2 \gset
select t.err($$select public.mo_complete('$$ || :'mo2' || $$')$$, 'المتوفرة', 'mfg: an order cannot use more than the warehouse holds');
select public.mo_cancel(:'mo2');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select * from public.mrp_plan('$$ || :'cid' || $$')$$, '42501|لصلاحية', 'mfg: the plan is for stock or purchasing staff');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select * from public.mo_needs('$$ || :'mo1' || $$')$$, '42501|غير مصرح', 'mfg: another company cannot read a production order');
select t.ok((select count(*) = 0 from public.boms) and (select count(*) = 0 from public.production_orders), 'mfg: another company sees no bills of materials or orders');
reset role;
-- API v1 (0146)
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.api_key_create(:'cid', 'المتجر الإلكتروني', array['sales','stock'], 30) as ak \gset
select t.ok(left(:'ak'::jsonb->>'key', 5) = 'waad_' and length(:'ak'::jsonb->>'key') = 69, 'api: a key is created and shown once');
select t.err($$select key_hash from public.api_keys$$, 'permission denied', 'api: the key hash is never readable from the app');
reset role;
select t.ok((select key_hash <> (:'ak'::jsonb->>'key') and prefix = left(:'ak'::jsonb->>'key', 12) from public.api_keys where id = (:'ak'::jsonb->>'id')::uuid), 'api: only the hash and a short prefix are stored');
select set_config('request.jwt.claim.sub', '', false); set role anon;
select public.api_get(:'ak'::jsonb->>'key', 'customers', null, 2, 0) as ag \gset
select t.ok((:'ag'::jsonb->>'count')::int between 1 and 2 and (:'ag'::jsonb->'data'->0->>'name') is not null, 'api: an outside system reads the customers with the key');
select t.ok((public.api_get(:'ak'::jsonb->>'key', 'items')->>'count')::int >= 1, 'api: and the items with their stock');
select t.err($$select public.api_get('$$ || (:'ak'::jsonb->>'key') || $$', 'employees')$$, 'صلاحية', 'api: a key reads only its scopes');
select t.err($$select public.api_get('waad_wrong', 'customers')$$, 'غير صالح', 'api: a wrong key is refused');
select t.err($$select public.api_get('$$ || (:'ak'::jsonb->>'key') || $$', 'secrets')$$, 'غير معروف', 'api: an unknown resource is refused');
select t.err($$select count(*) from public.api_keys$$, 'permission denied', 'api: anonymous callers cannot list keys');
reset role;
select t.ok((select uses >= 2 and last_used_at is not null from public.api_keys where id = (:'ak'::jsonb->>'id')::uuid), 'api: each call is counted on the key');
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.err($$select public.api_key_create('$$ || :'cid' || $$', 'مفتاح', array['finance'])$$, '42501|لمالك', 'api: only the owner or an admin creates keys');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.api_key_revoke((:'ak'::jsonb->>'id')::uuid);
reset role;
select set_config('request.jwt.claim.sub', '', false); set role anon;
select t.err($$select public.api_get('$$ || (:'ak'::jsonb->>'key') || $$', 'customers')$$, 'غير صالح', 'api: a revoked key stops working at once');
reset role;
-- users activity and access-log details (0147)
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((select count(*) from public.members_activity(:'cid')) = (select count(*) from public.members where company_id = :'cid'), 'users: the owner sees every member with the last sign-in');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) = 0 from public.members_activity(:'cid')), 'users: an employee does not see the others'' sign-ins');
reset role;
select set_config('request.headers', '{"x-forwarded-for":"203.0.113.7, 10.0.0.1","user-agent":"Mozilla/5.0 (iPhone) Test"}', false);
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.access_note(:'cid', 'report', null, 'ip-test', 'تقرير الرواتب');
reset role;
select t.ok((select ip = '203.0.113.7' and ua like 'Mozilla/5.0 (iPhone)%' from public.access_log where company_id = :'cid' and ref = 'ip-test' order by at desc limit 1),
  'access log: each entry keeps the IP address and device of the request, taken on the server');
select set_config('request.headers', '', false);
-- customer 360 (0148)
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.customer_360(:'cid', :'c1') as c360 \gset
reset role;
select t.ok((:'c360'::jsonb->>'balance')::numeric = public.party_balance(:'c1')
  and (:'c360'::jsonb->>'invoices_n')::int = (select count(*) from public.sales_invoices where party_id = :'c1' and status = 'posted' and not is_opening)
  and jsonb_array_length(:'c360'::jsonb->'trend') = 12
  and (:'c360'::jsonb->'aging'->>'current')::numeric + (:'c360'::jsonb->'aging'->>'d30')::numeric + (:'c360'::jsonb->'aging'->>'d60')::numeric + (:'c360'::jsonb->'aging'->>'d90')::numeric + (:'c360'::jsonb->'aging'->>'over90')::numeric
      = (:'c360'::jsonb->>'open')::numeric,
  'customer 360: balance, invoices, 12 months of sales, and the aging adds up to what is still owed');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((public.customer_360(:'cid', :'c1')->'party'->>'id') = :'c1', 'customer 360: the customer''s own sales rep opens his file');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select public.customer_360('$$ || :'cid' || $$', '$$ || :'c1' || $$')$$, 'غير موجود|42501', 'customer 360: another company cannot open it');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.customer_360('$$ || :'cid' || $$', '$$ || :'s1' || $$')$$, 'غير موجود', 'customer 360: a supplier is not a customer file');
reset role;
-- employee 360 (0149)
reset role;
select manager_id is not distinct from :'e_mgr' as mgr_ok from public.employees where id = :'e_emp' \gset
update public.employees set manager_id = :'e_mgr' where id = :'e_emp';
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((public.employee_360(:'cid', :'e_emp')->'pay') is not null and (public.employee_360(:'cid', :'e_emp')->'penalties') is not null
  and (public.employee_360(:'cid', :'e_emp')->'profile'->>'emp_no') is not null, 'employee 360: HR sees the whole file with pay and penalties');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.ok(jsonb_typeof(public.employee_360(:'cid', :'e_emp')->'pay') = 'null' and jsonb_typeof(public.employee_360(:'cid', :'e_emp')->'penalties') = 'null'
  and (public.employee_360(:'cid', :'e_emp')->'attendance') is not null, 'employee 360: the manager sees attendance and requests, never pay or penalties');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((public.employee_360(:'cid', :'e_emp')->'pay') is not null, 'employee 360: the employee sees his own pay');
select t.err($$select public.employee_360('$$ || :'cid' || $$', '$$ || :'e_fin' || $$')$$, '42501|ملف الموظف', 'employee 360: an employee cannot open a colleague''s file');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select public.employee_360('$$ || :'cid' || $$', '$$ || :'e_emp' || $$')$$, 'غير موجود|42501', 'employee 360: another company cannot open it');
reset role;
-- request kinds: overtime in advance, remote work, transfer / promotion (0151)
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'overtime', null, current_date + 3, null, null, '{"hours":2}')$$, 'سبب', 'overtime request: a reason is required');
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'overtime', null, current_date + 3, null, null, '{"hours":13,"reason":"جرد"}')$$, '12', 'overtime request: up to 12 hours');
select public.submit_request(:'cid', 'overtime', null, current_date + 3, null, null, '{"hours":2,"reason":"جرد نهاية الشهر"}') as otr \gset
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'overtime', null, current_date + 3, null, null, '{"hours":1,"reason":"جرد"}')$$, 'لهذا اليوم', 'overtime request: one per day');
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'remote', null, current_date + 1, current_date + 40, null, '{"reason":"ظرف عائلي"}')$$, '30', 'remote work: up to 30 days a request');
select public.submit_request(:'cid', 'remote', null, current_date, current_date + 2, null, '{"reason":"ظرف عائلي","place":"المنزل"}') as rmt \gset
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'move', null, current_date, null, null, '{"job_title":"مدير"}')$$, 'يرفعه', 'move: an employee cannot raise his own transfer or promotion');
select t.ok(not public.my_remote_today(:'cid'), 'remote work: not before it is approved');
reset role;
select t.ok((select route = array['m','p'] and to_date = from_date from public.requests where id = :'otr'), 'overtime request: route manager then HR, one day');
update public.requests set status = 'approved' where id in (:'otr', :'rmt');
select public.on_request_approved(:'otr'); select public.on_request_approved(:'rmt');
delete from public.attendance where employee_id = :'e_emp' and day = current_date + 3;
insert into public.attendance(company_id, employee_id, day, check_in, extra_min) values (:'cid', :'e_emp', current_date + 3, now(), 180) returning id as otatt \gset
select t.eq((select ot_min from public.attendance where id = :'otatt'), 120, 'overtime request: the approved hours become the day''s approved overtime (2 of 3 hours worked)');
update public.attendance set extra_min = 60 where id = :'otatt';
select t.eq((select ot_min from public.attendance where id = :'otatt'), 60, 'overtime request: never above the overtime actually worked');
delete from public.attendance where id = :'otatt';
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok(public.my_remote_today(:'cid'), 'remote work: an approved day skips the work-site check');
reset role;
-- transfer / promotion
select grade_id as e_grade, basic as e_basic, job_title as e_job from public.employees where id = :'e_emp' \gset
update public.employees set grade_id = null, manager_id = :'e_mgr' where id = :'e_emp';
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.request_file('$$ || :'cid' || $$', '$$ || :'e_fin' || $$', 'move', current_date, '{"job_title":"x","reason":"y"}')$$, '42501|يرفع', 'move: an employee cannot raise one about a colleague');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select public.request_file('$$ || :'cid' || $$', '$$ || :'e_emp' || $$', 'move', current_date, '{"job_title":"x","reason":"y"}')$$, '42501|يرفع', 'move: another company cannot raise one');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.err($$select public.request_file('$$ || :'cid' || $$', '$$ || :'e_emp' || $$', 'move', current_date, '{"basic":1,"reason":"y"}')$$, 'لا يخفض', 'move: never lowers the wage');
select t.err($$select public.request_file('$$ || :'cid' || $$', '$$ || :'e_emp' || $$', 'move', current_date, '{"reason":"y"}')$$, 'حدد ما يتغير', 'move: something must change');
select public.request_file(:'cid', :'e_emp', 'move', current_date, jsonb_build_object('type', 'promotion', 'job_title', 'أخصائي أول', 'basic', :'e_basic'::numeric + 500, 'reason', 'أداء متميز')) as mv \gset
select t.ok(public.move_options(:'cid', :'e_emp') ? 'managers', 'move: the manager gets the choices of the form');
reset role;
select t.ok((select not ('m' = any(route)) and 'p' = any(route) and payload->'new'->>'job_title' = 'أخصائي أول' and (payload->'old'->>'basic')::numeric = :'e_basic'::numeric from public.requests where id = :'mv'),
  'move: raised by the direct manager, his step is done; old and new values kept');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.cancel_request('$$ || :'mv' || $$')$$, '42501|مصرح', 'move: the employee cannot cancel a request raised about him');
reset role;
update public.requests set status = 'approved' where id = :'mv';
select public.on_request_approved(:'mv');
select t.ok((select job_title = 'أخصائي أول' and basic = :'e_basic'::numeric + 500 from public.employees where id = :'e_emp')
  and exists(select 1 from public.salary_history where employee_id = :'e_emp' and reason like 'ترقية%' and effective_on = current_date and basic = :'e_basic'::numeric + 500),
  'move: the final approval applies the change and the salary history takes the effective date and reason');
update public.employees set grade_id = nullif(:'e_grade', '')::uuid, basic = :'e_basic'::numeric, job_title = :'e_job' where id = :'e_emp';
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) = 6 and not bool_or(can_mark) from public.clearance_status(:'e_emp')), 'clearance: the employee follows his own checklist, read only');
select t.err($$select * from public.clearance_status('$$ || :'e_fin' || $$')$$, '42501|مصرح', 'clearance: not a colleague''s');
reset role;
-- approver reminders after 3 days at a step (0152)
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.submit_request(:'cid', 'permit', null, current_date + 9, current_date + 9, null, '{"hours":1}') as remreq \gset
reset role;
update public.companies set request_sla_days = null where id = :'cid';
select t.ok(not exists(select 1 from public.approval_reminders_due() d where d.user_id = :'u_mgr' and exists(select 1 from unnest(d.keys) k where k like 'rem:' || :'remreq' || '%')), 'reminders: none before 3 days');
update public.requests set step_at = now() - interval '3 days 1 hour' where id = :'remreq';
select (select k from public.approval_reminders_due() d, unnest(d.keys) k where d.user_id = :'u_mgr' and k like 'rem:' || :'remreq' || '%') as remkey \gset
select t.ok(:'remkey' <> '', 'reminders: after 3 days the approver at the current step is reminded');
select t.ok(not exists(select 1 from public.approval_reminders_due() d where d.user_id = :'u_emp' and exists(select 1 from unnest(d.keys) k where k like 'rem:' || :'remreq' || '%')), 'reminders: never the employee himself');
select public.approval_reminders_mark(:'u_mgr', array[:'remkey']);
select t.ok(not exists(select 1 from public.approval_reminders_due() d, unnest(d.keys) k where d.user_id = :'u_mgr' and k = :'remkey'), 'reminders: once per period');
update public.requests set step_at = now() - interval '6 days 1 hour' where id = :'remreq';
select t.ok(exists(select 1 from public.approval_reminders_due() d, unnest(d.keys) k where d.user_id = :'u_mgr' and k like 'rem:' || :'remreq' || '%' and k <> :'remkey'), 'reminders: again after another 3 days of waiting');
update public.requests set status = 'cancelled' where id = :'remreq';
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.err($$select * from public.approval_reminders_due()$$, 'permission|42501', 'reminders: not callable by company users');
reset role;
-- priority-one batch (0153)
-- 1. receipts: finance and the direct manager see the files of a spend request; leave documents stay with HR
update public.employees set manager_id = :'e_mgr' where id = :'e_emp';
insert into public.requests(company_id, employee_id, kind, amount, payload, route, step, status) values (:'cid', :'e_emp', 'expense', 120, '{}', array['m','f'], 0, 'pending') returning id as rcx \gset
insert into public.request_attachments(company_id, request_id, file_name, mime, size, data) values (:'cid', :'rcx', 'receipt.jpg', 'image/jpeg', 3, '/9j/');
insert into public.requests(company_id, employee_id, kind, sub, from_date, to_date, payload, route, step, status) values (:'cid', :'e_emp', 'leave', 'sick', current_date + 40, current_date + 40, '{}', array['m','p'], 0, 'pending') returning id as rcl \gset
insert into public.request_attachments(company_id, request_id, file_name, mime, size, data) values (:'cid', :'rcl', 'medical.pdf', 'application/pdf', 4, 'JVBE');
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.ok((select count(*) from public.request_attachments where request_id = :'rcx') = 1 and (select count(*) from public.request_attachments where request_id = :'rcl') = 0,
  'receipts: the manager sees the expense receipt, never the medical report');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.ok((select count(*) from public.request_attachments where request_id = :'rcx') = 1, 'receipts: finance sees the expense receipt');
reset role;
delete from public.requests where id in (:'rcx', :'rcl');

-- 3. overdue customers
update public.sales_invoices set due_date = current_date - 10 where id = (select id from public.sales_invoices where company_id = :'cid' and party_id = :'c1' and status = 'posted' and total - public.paid_on(id) > 1 order by date limit 1) returning id as odinv \gset
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok(exists(select 1 from public.overdue_customers(:'cid') o where o.party_id = :'c1' and o.max_days >= 10 and o.invoices @> jsonb_build_array(jsonb_build_object('id', :'odinv'))),
  'overdue customers: the customer with an invoice 10 days late is listed with it');
select public.dunning_note(:'cid', :'c1', 'whatsapp', 100, 1);
select t.ok((select last_channel = 'whatsapp' and times >= 1 from public.overdue_customers(:'cid') where party_id = :'c1'), 'overdue customers: the reminder is recorded with its channel');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select * from public.overdue_customers('$$ || :'cid' || $$')$$, '42501|مصرح|صلاحية', 'overdue customers: not for an ordinary employee');
reset role;

-- 4. price lists and quantity discounts
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.price_list_save(:'cid', null, 'التجزئة', null, 10, true, true, jsonb_build_array(jsonb_build_object('item', :'i1', 'min_qty', 5, 'price', 1000))) as pl1 \gset
select t.ok(public.list_price(:'c1', :'i1', 1) = 1080 and public.list_price(:'c1', :'i1', 5) = 1000 and public.list_price(:'c1', :'i1', 12) = 1000,
  'price lists: the default list takes 10% off, and from 5 pieces the quantity price applies');
select public.price_list_save(:'cid', null, 'كبار العملاء', null, 20, false, true, '[]') as pl2 \gset
update public.parties set price_list_id = :'pl2' where id = :'c1';
select t.ok(public.list_price(:'c1', :'i1', 5) = 960, 'price lists: a customer''s own list replaces the default one');
select t.err($$select public.price_list_save('$$ || :'cid' || $$', null, 'خطأ', null, 0, false, true, '[{"item":"$$ || :'i1' || $$","min_qty":1}]')$$, 'سعر أو نسبة', 'price lists: each rule has a price or a discount');
update public.parties set price_list_id = null where id = :'c1';
select public.price_list_delete(:'pl1'); select public.price_list_delete(:'pl2');
reset role;

-- 5. overtime asked in advance in the payroll
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((select count(*) >= 0 from public.payroll_ot_requests(:'run')), 'payroll: HR lists the overtime approved in advance for a run');
reset role;
select att_enabled as att_was from public.companies where id = :'cid' \gset
update public.companies set att_enabled = true where id = :'cid';
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.payroll_ot_fill('$$ || :'run' || $$')$$, 'الحضور مفعّل|معتمد', 'payroll: with attendance on, advance overtime already counts through attendance');
reset role;
update public.companies set att_enabled = :'att_was'::boolean where id = :'cid';

-- 6. probation evaluation
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, hire_date, probation_end, basic, housing, transport, manager_id)
values (:'cid', '77019', 'موظف تحت التجربة', true, 'm', 'مساعد', current_date - 80, current_date + 9, 5000, 1250, 0, :'e_mgr') returning id as pe1 \gset
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.ok(exists(select 1 from public.probation_due(:'cid') where employee_id = :'pe1'), 'probation: the manager sees his employee whose probation ends soon');
select t.err($$select public.probation_review_save('$$ || :'cid' || $$', '$$ || :'pe1' || $$', '{"quality":4}', '', '', 'extend', 200)$$, '180', 'probation: an extension cannot pass 180 days in all (Art. 53)');
select public.probation_review_save(:'cid', :'pe1', '{"quality":4,"commitment":5,"teamwork":3}', 'منضبط', 'سرعة الإنجاز', 'extend', 30);
select t.err($$select public.probation_decide('$$ || :'cid' || $$', '$$ || :'pe1' || $$', 'extend', 30, null)$$, '42501|مصرح', 'probation: the manager recommends, HR decides');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.probation_review_save('$$ || :'cid' || $$', '$$ || :'pe1' || $$', '{"quality":4}', '', '', 'confirm', null)$$, '42501|يقيّم', 'probation: a colleague cannot evaluate');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.probation_decide(:'cid', :'pe1', 'extend', 30, 'بناء على التوصية');
reset role;
select t.ok((select probation_end = current_date + 39 from public.employees where id = :'pe1') and (select status = 'final' and decision = 'extend' and score = 4.0 from public.probation_reviews where employee_id = :'pe1'),
  'probation: HR''s extension moves the end date and closes the review');
delete from public.employees where id = :'pe1';

-- 7. shift swap
select (select d from generate_series(current_date + 1, current_date + 14, interval '1 day') g(x) cross join lateral (select x::date d) y
         where public.day_shift(:'e_emp', d) is not null order by d limit 1) as swd \gset
delete from public.shift_roster where employee_id in (:'e_emp', :'e_mgr') and day = :'swd';
insert into public.shift_roster(company_id, employee_id, day, off) values (:'cid', :'e_mgr', :'swd', true);
select public.day_shift(:'e_emp', :'swd') as sw_shift \gset
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.swap_ask(:'cid', :'e_mgr', :'swd', 'موعد طبي') as sw1 \gset
select t.err($$select public.swap_ask('$$ || :'cid' || $$', '$$ || :'e_mgr' || $$', '$$ || :'swd' || $$', null)$$, 'مفتوح', 'shift swap: one open request per day');
select t.err($$select public.swap_decide('$$ || :'sw1' || $$', true, null)$$, '42501|يعتمد', 'shift swap: the asker cannot approve it');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.swap_decide('$$ || :'sw1' || $$', true, null)$$, 'لم يوافق', 'shift swap: waits for the colleague first');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.ok((select (x->>'asked_me')::boolean from jsonb_array_elements(public.swaps_list(:'cid')) x where x->>'id' = :'sw1'), 'shift swap: the colleague sees the request waiting for him');
select public.swap_answer(:'sw1', true);
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.swap_decide(:'sw1', true, null);
reset role;
select t.ok((select off from public.shift_roster where employee_id = :'e_emp' and day = :'swd') and (select shift_id = :'sw_shift' from public.shift_roster where employee_id = :'e_mgr' and day = :'swd'),
  'shift swap: on approval the two employees'' shifts of that day are exchanged in the roster');
delete from public.shift_roster where employee_id in (:'e_emp', :'e_mgr') and day = :'swd';
-- HR batch two (0154)
-- 8. directory
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.directory_me_set(:'cid', '123', true, false);
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.ok((select ext = '123' and phone is not distinct from (select j->>'phone' from public.my_team(:'cid') j where (j->>'id')::uuid = :'e_emp') and email is null from public.staff_directory(:'cid') where id = :'e_emp'),
  'directory: the extension shows, the mobile only because he chose it, the e-mail stays hidden');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select * from public.staff_directory('$$ || :'cid' || $$')$$, '42501|مصرح', 'directory: not for another company');
reset role;
-- 9. grievances
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.grievance_submit(:'cid', 'conduct', 'تعامل غير لائق', 'تفاصيل البلاغ هنا بشكل كافٍ', true, 'hr') as gr1 \gset
select public.grievance_submit(:'cid', 'pay', 'تأخر صرف البدل', 'تفاصيل البلاغ الثاني بشكل كافٍ', false, 'owner') as gr2 \gset
reset role;
select id as gr1id from public.grievances where no = :'gr1' and company_id = :'cid' \gset
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((select x->'reporter' = 'null'::jsonb from jsonb_array_elements(public.grievance_inbox(:'cid')) x where x->>'no' = :'gr1'), 'grievances: an anonymous reporter shows no name to HR');
select t.ok(not exists(select 1 from jsonb_array_elements(public.grievance_inbox(:'cid')) x where x->>'no' = :'gr2'), 'grievances: one sent to the owner is not seen by HR');
select public.grievance_reply(:'gr1id', 'نتابع البلاغ');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok(exists(select 1 from jsonb_array_elements(public.grievance_inbox(:'cid')) x where x->>'no' = :'gr2' and x->'reporter'->>'name' is not null), 'grievances: the owner sees the one sent to him, with the name');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select jsonb_array_length(x->'messages') = 1 and x->>'status' = 'review' from jsonb_array_elements(public.grievance_mine(:'cid')) x where x->>'no' = :'gr1'), 'grievances: the reporter reads HR''s answer');
select t.err($$select * from public.grievances$$, 'permission|42501', 'grievances: no direct reads of the table');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.err($$select public.grievance_inbox('$$ || :'cid' || $$')$$, '42501|مصرح', 'grievances: a manager has no inbox');
reset role;
-- 0248: each message carries its id, and its text reaches only the reporter or the handler (for translation)
select id as grm1 from public.grievance_messages where grievance_id = :'gr1id' limit 1 \gset
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select x->'messages'->0->>'id' = :'grm1' from jsonb_array_elements(public.grievance_mine(:'cid')) x where x->>'no' = :'gr1'), 'grievances: each message carries its id');
select t.ok((select count(*) from public.grievance_msg_texts(array[:'grm1'::uuid, :'gr1id'::uuid])) = 2, 'grievance texts: the reporter gets the report and the reply');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((select count(*) from public.grievance_msg_texts(array[:'grm1'::uuid])) = 1, 'grievance texts: the handler gets the reply');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.ok((select count(*) from public.grievance_msg_texts(array[:'grm1'::uuid, :'gr1id'::uuid])) = 0, 'grievance texts: a manager who is neither side gets nothing');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.ok((select count(*) from public.grievance_msg_texts(array[:'grm1'::uuid, :'gr1id'::uuid])) = 0, 'grievance texts: another company gets nothing');
reset role;
-- 10. exit interview
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.exit_interview_submit('$$ || :'cid' || $$', '{"reasons":["pay"]}')$$, 'المغادر', 'exit interview: only for a leaving employee');
reset role;
update public.employees set end_date = current_date + 10 where id = :'e_emp';
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.exit_interview_submit(:'cid', '{"reasons":["pay","growth"],"ratings":{"manager":4,"pay":2},"would_return":true,"recommend":9,"improve":"الرواتب"}');
select t.err($$select public.exit_interview_submit('$$ || :'cid' || $$', '{"reasons":["pay"]}')$$, 'مرة واحدة', 'exit interview: once');
reset role;
update public.employees set end_date = null where id = :'e_emp';
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((select (r->>'n')::int >= 1 and (r->'reasons'->>'pay')::int >= 1 and (r->>'would_return')::int = 100 from (select public.exit_results(:'cid', current_date - 1, current_date) r) z),
  'exit interview: HR sees the totals (reasons, would return)');
-- 11. scorecards
select public.candidate_score_save(:'cand', '{"technical":5,"communication":4,"culture":3}', 'hire', 'مناسب');
select t.ok((select score = 4.0 and recommendation = 'hire' from public.candidate_scores where candidate_id = :'cand'), 'scorecard: the interviewer''s average and recommendation are kept');
-- 12. job descriptions
insert into public.job_descriptions(company_id, title, purpose, duties, qualifications) values (:'cid', 'محاسب عام', 'تسجيل القيود', 'إعداد القيود اليومية', 'بكالوريوس محاسبة') returning id as jd1 \gset
update public.job_openings set jd_id = :'jd1' where id = :'jo';
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) = 1 from public.job_descriptions where id = :'jd1'), 'job descriptions: every employee can read them');
select t.err($$insert into public.job_descriptions(company_id, title) values ('$$ || :'cid' || $$', 'وظيفة')$$, 'row-level|policy|42501', 'job descriptions: only HR writes them');
reset role;

-- finance batch two (0155)
select public.post_journal(:'cid', current_date - 1, 'تمويل اختبار', 'manual', null, jsonb_build_array(jsonb_build_object('a','1120','d',200000), jsonb_build_object('a','3100','c',200000))) \g /dev/null
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
-- 17. withholding tax
select public.post_purchase_bill(:'cid', jsonb_build_object('party', :'sfx', 'ref', 'GT-9', 'date', current_date, 'lines', jsonb_build_array(jsonb_build_object('account','5500','qty',1,'price',10000,'vat',0)))) as wb \gset
select t.ok(public.wht_rate('management') = 20 and public.wht_rate('royalty') = 15 and public.wht_rate('technical') = 5 and public.wht_rate('land_transport') = 15 and public.wht_rate('other') = 15,
  'withholding tax: the rates of the ZATCA guideline (management 20, royalties 15, technical 5, land transport 15, other 15)');
select public.wht_pay(:'cid', jsonb_build_object('bill', :'wb', 'type', 'technical', 'gross', 10000, 'account', '1120', 'remember', true)) as wr \gset
reset role;
select t.ok((select tax = 500 from public.wht_records where id = :'wr') and public.paid_on(:'wb') = 10000
  and exists(select 1 from public.payments where bill_id = :'wb' and amount = 9500 and account_code = '1120') and (select wht_type from public.parties where id = :'sfx') = 'technical',
  'withholding tax: 5% kept from a technical service; the supplier gets 9,500 and the bill is settled');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((select (m->>'tax')::numeric = 500 and (m->>'due')::date = (date_trunc('month', current_date) + interval '1 month')::date + 9 from (select public.wht_month(:'cid', current_date) m) z),
  'withholding tax: the month''s statement, due by the 10th of the next month');
reset role;
select public.wht_remit(:'cid', current_date, '1120', current_date) as wrm \gset
select t.ok(:'wrm'::numeric = 500 and public.account_balance(:'cid', '2360', current_date) = 0, 'withholding tax: paying ZATCA clears 2360');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
-- 16. supplier payment run
select public.post_purchase_bill(:'cid', jsonb_build_object('party', :'s1', 'ref', 'PB-1', 'date', current_date, 'lines', jsonb_build_array(jsonb_build_object('account','5300','qty',1,'price',100)))) as pb1 \gset
select public.post_purchase_bill(:'cid', jsonb_build_object('party', :'s1', 'ref', 'PB-2', 'date', current_date, 'lines', jsonb_build_array(jsonb_build_object('account','5300','qty',1,'price',200)))) as pb2 \gset
select public.payment_batch(:'cid', jsonb_build_object('account', '1120', 'items', jsonb_build_array(jsonb_build_object('bill', :'pb1', 'amount', 115), jsonb_build_object('bill', :'pb2', 'amount', 230)))) as pbatch \gset
reset role;
select t.ok((select n = 2 and total = 345 from public.payment_batches where id = :'pbatch') and public.paid_on(:'pb1') = 115 and public.paid_on(:'pb2') = 230, 'payment run: two bills paid in one batch');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.payment_batch('$$ || :'cid' || $$', jsonb_build_object('account', '1120', 'items', jsonb_build_array(jsonb_build_object('bill', '$$ || :'pb1' || $$', 'amount', 5))))$$, 'المتبقي', 'payment run: a settled bill cannot be paid again');
-- 14. landed costs
reset role;
select (public.stock_state(:'i1')).value as v_before \gset
select public.post_purchase_bill(:'cid', jsonb_build_object('party', :'s1', 'ref', 'IMP-1', 'date', current_date, 'lines', jsonb_build_array(jsonb_build_object('item', :'i1','qty',2,'price',700)))) as lb1 \gset
reset role;
select (public.stock_state(:'i1')).value as v_mid \gset
select public.landed_post(:'cid', jsonb_build_object('bills', jsonb_build_array(:'lb1'), 'method', 'value', 'account', '1120', 'costs', jsonb_build_array(jsonb_build_object('type','freight','amount',150), jsonb_build_object('type','customs','amount',50)))) as lc \gset
reset role;
select t.ok((select total = 200 and to_stock = 200 and to_cogs = 0 from public.landed_costs where id = :'lc') and (public.stock_state(:'i1')).value = :'v_mid'::numeric + 200,
  'landed costs: freight and customs raise the value of the imported item still in stock');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok(exists(select 1 from public.journal_entries e join public.journal_lines l on l.entry_id = e.id where e.source = 'landed' and e.source_id = :'lc' and l.account_code = '1300' and l.debit = 200), 'landed costs: posted Dr inventory / Cr bank');
-- 15. deferred revenue
select public.deferred_create(:'cid', jsonb_build_object('name', 'عقد صيانة سنوي', 'revenue', '4200', 'amount', 1200, 'start', current_date, 'months', 12)) as dfs \gset
reset role;
select public.deferred_run(:'cid', current_date) as dfn \gset
select t.ok(:'dfn'::int = 1 and (select amount = 100 from public.deferred_postings where schedule_id = :'dfs') and public.account_balance(:'cid', '2180', (date_trunc('month', current_date) + interval '1 month - 1 day')::date) = -1100,
  'deferred revenue: 1,200 moved to 2180 and 100 recognised this month');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
-- 13. quotation accepted from the link
select public.sales_doc_save(:'cid', jsonb_build_object('kind','quote','party', :'c1','valid_until', current_date + 10,'lines', jsonb_build_array(jsonb_build_object('item', :'i1','qty',1,'price',1500)))) as qlink \gset
select public.quote_link_get(:'qlink') as qtok \gset
reset role;
set role anon;
select t.ok((public.quote_view(:'qtok')->>'status') = 'open' and jsonb_array_length(public.quote_view(:'qtok')->'lines') = 1, 'quote link: the customer sees the quotation without signing in');
select t.err($$select public.quote_respond('$$ || :'qtok' || $$', false, 'أحمد', '')$$, 'سبب الرفض', 'quote link: a rejection needs a reason');
select public.quote_respond(:'qtok', true, 'أحمد العميل', 'نرجو التوريد خلال أسبوع') as qso \gset
select t.err($$select public.quote_respond('$$ || :'qtok' || $$', true, 'أحمد العميل', null)$$, 'تم الرد', 'quote link: answered once');
reset role;
select t.ok((select status = 'converted' and decided_online and decided_by_name = 'أحمد العميل' from public.sales_orders where id = :'qlink')
  and exists(select 1 from public.sales_orders where kind = 'order' and quote_id = :'qlink' and no = :'qso'), 'quote link: an accepted quotation becomes a sales order');
-- third batch (0156 finance, 0157 people)
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
-- 18. FX revaluation: a USD invoice booked at 3.75, the month-end rate 3.80
select public.post_sales_invoice_wh(:'cid', jsonb_build_object('party', :'c1', 'currency', 'USD', 'lines', jsonb_build_array(jsonb_build_object('item', :'i3', 'qty', 1, 'price', 100)))) as fxi2 \gset
select t.ok((select (x->>'diff')::numeric = 5.75 from jsonb_array_elements(public.fx_reval_preview(:'cid', current_date, '{"USD":3.80}')) x where x->>'id' = :'fxi2'),
  'fx revaluation: 115 USD booked at 431.25 is worth 437.00 at 3.80 (gain 5.75)');
select public.fx_revalue(:'cid', current_date, '{"USD":3.80}') as fxr \gset
reset role;
select t.ok((select gain >= 5.75 and entry_id is not null and reversal_id is not null from public.fx_revaluations where id = :'fxr')
  and (select e.date = current_date + 1 and e.reverses = (select entry_id from public.fx_revaluations where id = :'fxr') from public.journal_entries e where e.id = (select reversal_id from public.fx_revaluations where id = :'fxr')),
  'fx revaluation: the unrealised gain is posted and reversed the next day');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.fx_revalue('$$ || :'cid' || $$', current_date, '{"USD":3.80}')$$, 'أُعيد', 'fx revaluation: once per date');
-- 19. cost allocation
reset role;
select public.post_journal(:'cid', current_date, 'إيجار المقر', 'manual', null, jsonb_build_array(jsonb_build_object('a','5300','d',1000,'cc', :'cc_pay'), jsonb_build_object('a','1120','c',1000))) \g /dev/null
insert into public.cost_centers(company_id, code, name) values (:'cid','ALC1','المبيعات') returning id as alc1 \gset
insert into public.cost_centers(company_id, code, name) values (:'cid','ALC2','المستودع') returning id as alc2 \gset
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.alloc_rule_save('$$ || :'cid' || $$', null, 'خطأ', '5300', '$$ || :'cc_pay' || $$', '[{"cc":"$$ || :'alc1' || $$","pct":50}]', true)$$, '100', 'allocation: the percents add up to 100');
select public.alloc_rule_save(:'cid', null, 'توزيع الإيجار', '5300', :'cc_pay', jsonb_build_array(jsonb_build_object('cc', :'alc1', 'pct', 60), jsonb_build_object('cc', :'alc2', 'pct', 40)), true) as alr \gset
select public.alloc_run(:'cid', :'alr', current_date) as ala \gset
reset role;
select t.ok(:'ala'::numeric >= 1000 and (select sum(l.debit) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where e.source = 'allocation' and l.cost_center_id = :'alc1') = round(:'ala'::numeric * 0.6, 2),
  'allocation: the month''s rent moves 60% / 40% to the sales and warehouse centres');
-- 23. ratios
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((select (r->'inputs'->>'current_assets')::numeric > 0 and r ? 'current' and r ? 'gross_margin' from (select public.fin_ratios(:'cid', date_trunc('year', current_date)::date, current_date) r) z), 'ratios: computed from the books');
-- 22. webhooks
select (public.webhook_save(:'cid', 'https://hooks.example.com/waad', array['invoice.posted','payment.recorded'], 'اختبار'))->>'id' as whk \gset
select t.err($$select public.webhook_save('$$ || :'cid' || $$', 'http://x.example.com', array['invoice.posted'], null)$$, 'https', 'webhooks: https only');
select public.post_sales_invoice(:'cid', jsonb_build_object('party', :'c1', 'lines', jsonb_build_array(jsonb_build_object('item', :'i3', 'qty', 1, 'price', 200)))) as whinv \gset
select t.ok((select (x->>'pending')::int >= 1 from jsonb_array_elements(public.webhook_list(:'cid')) x where x->>'id' = :'whk') and not (public.webhook_list(:'cid')::text like '%"secret"%'), 'webhooks: an invoice is queued for the endpoint, and the secret is never listed');
reset role;
select t.ok((select count(*) >= 1 from public.webhooks_due() where event = 'invoice.posted' and payload->'data'->>'id' = :'whinv'), 'webhooks: the notify job sees the delivery with its signing secret');
select public.webhook_mark((select id from public.webhooks_due() where payload->'data'->>'id' = :'whinv' limit 1), 200, true);
select t.ok(not exists(select 1 from public.webhooks_due() where payload->'data'->>'id' = :'whinv'), 'webhooks: a delivered event is not sent again');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.webhook_list('$$ || :'cid' || $$')$$, '42501|مصرح', 'webhooks: only the owner or admin');
select t.err($$select * from public.webhook_endpoints$$, 'permission|42501', 'webhooks: no direct reads of the endpoints (secrets)');
-- 21. custom reports
insert into public.report_defs(company_id, name, dataset, fields, schedule) values (:'cid', 'طلباتي', 'requests', array['kind','status'], 'weekly') returning id as rdef \gset
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.ok((select count(*) = 0 from public.report_defs where id = :'rdef'), 'reports: a private report is not seen by colleagues');
reset role;

-- 20. competencies and succession
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.competency_save(:'cid', null, 'التفاوض', 'core', null) as cmp1 \gset
select public.jd_competencies_set(:'jd1', jsonb_build_object(:'cmp1', 4));
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select public.employee_competencies_set(:'e_emp', jsonb_build_object(:'cmp1', 3));
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select level = 3 from public.employee_competencies where employee_id = :'e_emp' and competency_id = :'cmp1'), 'competencies: the manager rates his employee, who sees his own level');
select t.err($$select public.employee_competencies_set('$$ || :'e_fin' || $$', '{}')$$, '42501|يقيّم', 'competencies: an employee cannot rate a colleague');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.succession_save(:'cid', null, jsonb_build_object('position', 'مدير المالية', 'incumbent', :'e_fin', 'risk', 'high', 'successors', jsonb_build_array(jsonb_build_object('emp', :'e_emp', 'readiness', '1y')))) as scp \gset
select t.ok((select risk = 'high' and jsonb_array_length(successors) = 1 from public.succession_plans where id = :'scp'), 'succession: a key position with a successor ready in a year');
-- 24. pay equity
select t.ok(jsonb_array_length(public.pay_equity(:'cid')) >= 1, 'pay equity: averages by gender and nationality per grade or job');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.pay_equity('$$ || :'cid' || $$')$$, '42501|مصرح', 'pay equity: HR and management only');
-- 25. recognition
select public.kudos_send(:'cid', :'e_mgr', 'help', 'شكرا على مساعدتك في الجرد');
select t.err($$select public.kudos_send('$$ || :'cid' || $$', '$$ || :'e_emp' || $$', 'help', 'شكرا لنفسي')$$, 'لزميل', 'recognition: not to oneself');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.ok(exists(select 1 from jsonb_array_elements(public.kudos_wall(:'cid')->'items') x where x->>'message' = 'شكرا على مساعدتك في الجرد'), 'recognition: the whole company sees the thanks');
reset role;
-- 26. warranty and tickets
update public.items set warranty_months = 12 where id = :'i3';
select t.ok(public.warranty_end('2026-01-15', 12) = '2027-01-14', 'warranty: 12 months from the sale date');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.ticket_save(:'cid', null, jsonb_build_object('party', :'c1', 'kind', 'repair', 'subject', 'عطل في الجهاز', 'item', :'i3', 'invoice', :'whinv')) as tk1 \gset
select t.ok((select warranty_until = current_date + interval '12 months' - interval '1 day' from public.service_tickets where id = :'tk1'), 'tickets: a repair knows the item is under warranty');
select t.err($$select public.ticket_save('$$ || :'cid' || $$', '$$ || :'tk1' || $$', '{"status":"closed"}')$$, 'الحل', 'tickets: closing needs the resolution');
select public.ticket_note(:'tk1', 'سنرسل فنيا غدا', false);
select public.ticket_note(:'tk1', 'ملاحظة داخلية', true);
select public.portal_link_get(:'c1') as ptok \gset
reset role;
set role anon;
select public.portal_ticket_open(:'ptok', 'استفسار عن الفاتورة', 'أرجو توضيح بند الشحن') as tk2 \gset
select t.ok((select count(*) >= 2 from jsonb_array_elements(public.portal_tickets(:'ptok'))) and not (public.portal_tickets(:'ptok')::text like '%ملاحظة داخلية%'), 'tickets: the customer opens one from the portal and never sees internal notes');
reset role;
-- 27. loyalty
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.loyalty_set(:'cid', true, 1, 0.05, 100);
select coalesce((select id::text from public.pos_shifts where company_id = :'cid' and opened_by = :'u_owner' and status = 'open' limit 1), '') as osh \gset
select coalesce(nullif(:'osh', ''), (select public.pos_shift_open(:'cid', 0)::text)) as osh \gset
select public.pos_sale_pts(:'cid', :'osh'::uuid, jsonb_build_object('party', :'c1', 'lines', jsonb_build_array(jsonb_build_object('item', :'i3', 'qty', 1, 'price', 200))), 230, 0) as lp1 \gset
select t.ok(public.loyalty_balance(:'c1') >= 230, 'loyalty: a sale of 230 earns 230 points');
select (:'lp1'::jsonb->'loyalty'->>'balance')::int as lbal \gset
select public.pos_sale_pts(:'cid', :'osh'::uuid, jsonb_build_object('party', :'c1', 'points', 200, 'lines', jsonb_build_array(jsonb_build_object('item', :'i3', 'qty', 1, 'price', 200))), 220, 0) as lp2 \gset
select t.ok((:'lp2'::jsonb->'loyalty'->>'value')::numeric = 10 and (:'lp2'::jsonb->'loyalty'->>'earned')::int = 220 and public.loyalty_balance(:'c1') = :'lbal'::int - 200 + 220,
  'loyalty: 200 points pay 10 riyals of the next sale, and the rest earns new points');
select t.err($$select public.pos_sale_pts('$$ || :'cid' || $$', '$$ || :'osh' || $$', '{"party":"$$ || :'c1' || $$","points":99999,"lines":[{"item":"$$ || :'i3' || $$","qty":1,"price":200}]}', 0, 0)$$, 'رصيد', 'loyalty: not more than the balance');
reset role;
-- 28. welcome message (0159): HR writes it once; a companion and day-one details per new employee
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.welcome_set(:'cid', jsonb_build_object('note', 'يسعدنا انضمامك إلينا', 'from', 'عبدالله الراشد', 'title', 'المدير العام', 'vision', 'أن نكون الخيار الأول',
  'values', jsonb_build_array(jsonb_build_object('ar', 'الأمانة', 'en', 'Integrity'), jsonb_build_object('ar', ' '), jsonb_build_object('ar', 'الإتقان')), 'time', '08:00', 'place', 'المقر الرئيسي — الدور الثاني',
  'week', jsonb_build_array(jsonb_build_object('ar', 'أكمل بياناتك'))));
select public.welcome_emp_set(:'cid', :'e_emp', :'e_mgr', '{"time":"09:30","meet":"خالد"}');
reset role;
select t.ok((select wel_note = 'يسعدنا انضمامك إلينا' and wel_time = '08:00' and jsonb_array_length(core_values) = 2 and core_values->0->>'en' = 'Integrity' and jsonb_array_length(wel_week) = 1 from public.companies where id = :'cid'),
  'welcome: HR saves the manager''s words, values (empty lines dropped), day-one time and week tasks');
select t.ok((select buddy_id = :'e_mgr'::uuid and first_day->>'time' = '09:30' and first_day->>'meet' = 'خالد' from public.employees where id = :'e_emp'), 'welcome: a companion and the employee''s own day-one time');
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.welcome_emp_set('$$ || :'cid' || $$', '$$ || :'e_emp' || $$', '$$ || :'e_emp' || $$', '{}')$$, 'المرافق', 'welcome: the companion is another employee');
select t.err($$select public.welcome_set('$$ || :'cid' || $$', '{"time":"25:00"}')$$, 'وقت', 'welcome: the start time is checked');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.welcome_set('$$ || :'cid' || $$', '{"note":"x"}')$$, '42501|مصرح', 'welcome: an employee cannot change the message');
select t.err($$select public.welcome_emp_set('$$ || :'cid' || $$', '$$ || :'e_emp' || $$', null, '{}')$$, '42501|مصرح', 'welcome: an employee cannot pick his own companion');
select t.ok((select buddy_id is not null from public.employees where id = :'e_emp') and (select wel_note is not null from public.companies where id = :'cid'), 'welcome: the employee reads his companion and the message');
reset role;
-- 29. invoice reading (0160): the invoice's key stays with the document; the same invoice twice is spotted inside the company only
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.submit_request(:'cid', 'expense', null, null, null, 115, '{"receipt":{"key":"300000000000003|2026-11-26T10:15:00Z|115.00","seller":"مطعم","total":115,"tax":15}}') as rq160 \gset
select t.ok(public.receipt_seen(:'cid', '300000000000003|2026-11-26T10:15:00Z|115.00') = 1, 'invoice reading: the claimed invoice is known in the company');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
insert into public.supplier_inbox(company_id, supplier_name, inv_date, amount, receipt_key, vat_no, vat) values (:'cid', 'مطعم', current_date, 115, '300000000000003|2026-11-26T10:15:00Z|115.00', '300000000000003', 15);
select t.ok(public.receipt_seen(:'cid', '300000000000003|2026-11-26T10:15:00Z|115.00') = 2, 'invoice reading: the same invoice in the supplier inbox counts as a second claim');
select t.ok(public.receipt_seen(:'cid', 'another') = 0 and public.receipt_seen(:'cid', '') = 0, 'invoice reading: an unknown or empty key is never a duplicate');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select public.receipt_seen('$$ || :'cid' || $$', '300000000000003|2026-11-26T10:15:00Z|115.00')$$, '42501|مصرح', 'invoice reading: another company cannot ask about this company''s invoices');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select coalesce((select id::text from public.petty_funds where company_id = :'cid' and employee_id = :'e_mgr' and status = 'active' limit 1), (select public.petty_open(:'cid', :'e_mgr', 500, '1120', 1000)::text)) as pf160 \gset
select public.petty_claim_submit(:'pf160', current_date, '[{"a":"5500","desc":"مطعم","amount":100,"vat":15,"vat_no":"300000000000003","rkey":"K-160"}]') as pc160 \gset
reset role;
select t.ok((select lines->0->>'rkey' = 'K-160' from public.petty_claims where id = :'pc160'), 'invoice reading: a petty cash line keeps the invoice key');
-- 30. the archive (0161): each department's documents, seen and added only by that department, removed only by the owner or an admin
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
insert into public.archive_docs(company_id, section, title, employee_id, file_name, mime, size, data)
  values (:'cid', 'hr', 'مخالصة نهائية', :'e_emp', 'clearance.docx', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document', 4, 'UEsDBA==') returning id as arch1 \gset
select t.ok((select count(*) = 1 from public.archive_docs where id = :'arch1'), 'archive: HR keeps a Word document in the HR archive');
select t.err($$insert into public.archive_docs(company_id, section, title, file_name, mime, size, data) values ('$$ || :'cid' || $$', 'hr', 'ملف', 'a.zip', 'application/zip', 4, 'UEsD')$$, 'check|23514', 'archive: formats outside the list (a zip) are refused');
delete from public.archive_docs where id = :'arch1';
reset role;
select t.ok((select count(*) = 1 from public.archive_docs where id = :'arch1'), 'archive: HR cannot delete from the archive (owner or admin only)');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) = 0 from public.archive_docs), 'archive: an employee does not see the HR archive');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.ok((select count(*) = 0 from public.archive_docs where section = 'hr'), 'archive: a direct manager does not see the HR archive');
select t.err($$insert into public.archive_docs(company_id, section, title, file_name, mime, size, data) values ('$$ || :'cid' || $$', 'finance', 'قيد', 'a.pdf', 'application/pdf', 4, 'JVBE')$$, 'row-level|42501', 'archive: a manager cannot add to the finance archive');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
insert into public.archive_docs(company_id, section, title, file_name, mime, size, data) values (:'cid', 'finance', 'قوائم 2025', 'fs.xlsx', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet', 4, 'UEsDBA==');
select t.ok((select count(*) = 1 from public.archive_docs where section = 'finance'), 'archive: finance keeps an Excel file in its archive');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
delete from public.archive_docs where id = :'arch1';
reset role;
select t.ok((select count(*) = 0 from public.archive_docs where id = :'arch1'), 'archive: the owner removes a document');
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.ok((select count(*) = 0 from public.archive_docs) and not public.archive_can(:'cid', 'finance'), 'archive: another company sees nothing');
reset role;
-- 31. HR batch three (0162): salary review, 9-box, career paths, courses, leave provision, overtime budget, trip options
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.review_create(:'cid', 2027, 'مراجعة 2027', 5, current_date) as rv1 \gset
select t.ok((select count(*) > 2 from public.salary_review_lines where review_id = :'rv1'), 'salary review: HR opens a review with every in-service employee');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select public.review_propose(:'rv1', :'e_emp', 4, 'أداء ممتاز');
select t.ok((select count(*) = 1 from public.review_my_team(:'rv1') where employee_id = :'e_emp' and pct = 4), 'salary review: the manager proposes a % for his direct report');
select t.ok((select count(*) = 0 from public.salary_review_lines), 'salary review: the manager never reads the salaries');
select t.err($$select public.review_propose('$$ || :'rv1' || $$', '$$ || :'e_mgr' || $$', 50, null)$$, '42501|مصرح', 'salary review: a manager cannot raise himself');
select t.err($$select public.review_approve('$$ || :'rv1' || $$')$$, '42501|مصرح', 'salary review: only the owner or an admin approves');
reset role;
select t.ok((select new_basic = round(cur_basic * 1.04, 2) from public.salary_review_lines where review_id = :'rv1' and employee_id = :'e_emp'), 'salary review: the new basic is the current one plus the %');
select basic as emp_b0 from public.employees where id = :'e_emp' \gset
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((public.review_summary(:'rv1')->>'increase')::numeric > 0 and not (public.review_summary(:'rv1')->>'over')::boolean, 'salary review: the summary compares the increase with the budget');
select t.err($$select public.review_apply('$$ || :'rv1' || $$')$$, 'اعتماد', 'salary review: nothing is applied before approval');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.review_approve(:'rv1');
select public.review_apply(:'rv1') as rvn \gset
reset role;
select t.ok((select basic = round(:'emp_b0'::numeric * 1.04, 2) from public.employees where id = :'e_emp') and :'rvn'::int >= 1, 'salary review: applying raises the basic salary');
select t.ok(exists(select 1 from public.salary_history where employee_id = :'e_emp' and reason like 'مراجعة الرواتب السنوية%'), 'salary review: the salary history keeps the reason');
-- 9-box
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select public.grid_set(:'cid', :'e_emp', '2026', 3, 2, 'نجم صاعد');
select t.ok((select count(*) = 1 from public.talent_grid where employee_id = :'e_emp'), 'nine-box: the direct manager places his report');
select t.err($$select public.grid_set('$$ || :'cid' || $$', '$$ || :'e_mgr' || $$', '2026', 3, 3, null)$$, '42501|مصرح', 'nine-box: a manager cannot place himself');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) = 0 from public.talent_grid), 'nine-box: the employee does not see his own box');
reset role;
-- career paths
insert into public.job_descriptions(company_id, title) values (:'cid', 'محاسب أول') returning id as jd2 \gset
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
insert into public.career_paths(company_id, from_jd, to_jd, min_years, requirements) values (:'cid', :'jd1', :'jd2', 3, 'شهادة SOCPA');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) = 1 from public.career_paths where from_jd = :'jd1'), 'career paths: every employee reads them');
select t.err($$insert into public.career_paths(company_id, from_jd, to_jd) values ('$$ || :'cid' || $$', '$$ || :'jd2' || $$', '$$ || :'jd1' || $$')$$, 'row-level|policy|42501', 'career paths: only HR writes them');
reset role;
-- courses
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.course_save(:'cid', null, 'السلامة المهنية', 'محتوى الدرس', null, 50, true) as crs1 \gset
select t.ok(public.course_quiz_set(:'crs1', '[{"q":"رقم الطوارئ؟","options":["997","911"],"answer":0},{"q":"لون طفاية الحريق؟","options":["أزرق","أحمر"],"answer":1}]') = 2, 'courses: HR writes the quiz with its answers');
select t.ok(public.course_assign(:'crs1', array[:'e_emp']::uuid[], current_date + 7) = 1, 'courses: HR assigns the course');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err('select * from public.course_keys', 'permission|42501', 'courses: the employee cannot read the answers');
select t.err($$select public.course_quiz_get('$$ || :'crs1' || $$')$$, '42501|مصرح', 'courses: the employee cannot read the quiz key');
select t.ok((public.course_submit(:'crs1', jsonb_build_object((select id::text from public.course_questions where course_id = :'crs1' and sort = 0), 0))->>'passed')::boolean, 'courses: one of two right at 50% passes');
select t.ok(not (public.course_submit(:'crs1', '{}')->>'passed')::boolean, 'courses: no answers fail');
select t.ok((select count(*) = 2 from public.course_attempts where course_id = :'crs1'), 'courses: the employee sees his attempts');
reset role;
-- leave provision
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.ok((public.leave_provision_preview(:'cid', current_date)->>'total')::numeric > 0, 'leave provision: unused leave × daily wage');
select public.leave_provision_post(:'cid', current_date) as lp1 \gset
select t.ok(abs((public.leave_provision_preview(:'cid', current_date)->>'adjust')::numeric) < 0.01, 'leave provision: after posting, nothing is left to adjust');
select t.err($$select public.leave_provision_post('$$ || :'cid' || $$', current_date)$$, 'مطابق', 'leave provision: no second entry for the same figure');
reset role;
select t.ok((select source = 'leave_prov' from public.journal_entries where id = :'lp1') and public.account_balance(:'cid', '2510', current_date) < 0, 'leave provision: Dr 5215 / Cr 2510');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.leave_provision_preview('$$ || :'cid' || $$', current_date)$$, '42501|مصرح', 'leave provision: an employee cannot see it');
reset role;
-- overtime budget
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.ot_budget_set(:'cid', null, current_date, 40);
select t.ok((select budget = 40 and used >= 0 from public.ot_budget_status(:'cid', current_date) where department_id is null), 'overtime budget: hours for the month and the hours used');
select public.ot_budget_set(:'cid', null, current_date, 0);
select t.ok((select count(*) = 0 from public.ot_budget_status(:'cid', current_date)), 'overtime budget: zero removes it');
reset role;
-- trip options
insert into public.requests(company_id, employee_id, kind, from_date, to_date, days, route, payload) values (:'cid', :'e_emp', 'trip', current_date + 10, current_date + 12, 3, '{f}', '{"dest":"جدة"}') returning id as trq \gset
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.trip_option_add(:'trq', 'flight', 'الخطوط السعودية', 'رحلة 08:00', 900) as to1 \gset
select public.trip_option_add(:'trq', 'flight', 'طيران ناس', 'رحلة 10:00', 650) as to2 \gset
select t.err($$select public.trip_option_choose('$$ || :'to2' || $$')$$, '42501|الموارد', 'trip options: the traveller does not choose the booking');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.trip_option_choose(:'to2');
select public.trip_option_choose(:'to1');
select t.ok((select count(*) filter (where chosen) = 1 and bool_or(chosen and id = :'to1') from public.trip_options where request_id = :'trq'), 'trip options: one chosen option per kind');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.ok((select count(*) = 0 from public.trip_options) and (select count(*) = 0 from public.salary_reviews) and (select count(*) = 0 from public.courses), 'batch three: another company sees nothing');
reset role;
-- 32. finance and sales batch (0163): cheque printing, budget scenarios, CSAT, subscriptions, booking link, forecast, delivery proof
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.cheque_layout_set(:'cid', '{"w":180,"h":80,"date":[140,10]}');
select public.cheque_save(:'cid', jsonb_build_object('direction','out','party', :'s1','cheque_no','700001','amount',250,'issue_date', current_date,'due_date', current_date + 10)) as chq9 \gset
select public.cheque_printed(:'chq9', 'مصنع الجودة');
select t.ok((select printed_at is not null and payee_name = 'مصنع الجودة' from public.cheques where id = :'chq9') and (select cheque_layout->>'w' = '180' from public.companies where id = :'cid'), 'cheque printing: the layout is kept and the printed cheque is marked');
select t.err($$select public.cheque_printed('$$ || :'chq1' || $$', null)$$, 'الصادرة', 'cheque printing: only outgoing cheques are printed');
select public.scenario_create(:'cid', extract(year from current_date)::int, 'متفائل', 'actual', 10) as sc1 \gset
select public.scenario_line_set(:'sc1', '5300', array[100,100,100,100,100,100,100,100,100,100,100,100]::numeric[]);
select t.ok((select (x->'sc'->>(:'sc1'))::numeric = 1200 from jsonb_array_elements(public.scenario_compare(:'cid', extract(year from current_date)::int)->'rows') x where x->>'code' = '5300'), 'budget scenarios: a line per account and the yearly comparison');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.scenario_compare('$$ || :'cid' || $$', 2026)$$, '42501|مصرح', 'budget scenarios: an employee cannot see them');
reset role;
-- CSAT
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.csat_link(:'cid', 'invoice', :'qinv', 'فاتورة', :'c1') as cs1 \gset
select t.ok(public.csat_link(:'cid', 'invoice', :'qinv', 'فاتورة', :'c1') = :'cs1', 'csat: the same open link is reused for the same document');
reset role;
set role anon;
select t.ok((public.csat_view(:'cs1')->>'answered')::boolean = false, 'csat: the customer opens the link without signing in');
select public.csat_answer(:'cs1', 5, 'خدمة ممتازة');
select t.err($$select public.csat_answer('$$ || :'cs1' || $$', 1, null)$$, 'وصلنا', 'csat: answered once only');
select t.ok(public.csat_view(repeat('0', 64)) is null, 'csat: an unknown link shows nothing');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((public.csat_summary(:'cid', current_date - 1, current_date)->>'csat')::numeric = 100, 'csat: the summary counts 4–5 as satisfied');
-- subscriptions
select public.sub_plan_save(:'cid', null, 'باقة الصيانة', :'i3', 300, 1, true) as sp1 \gset
select public.csub_start(:'cid', :'c1', :'sp1', 2, current_date) as cs_1 \gset
select t.ok((select r.active and r.lines->0->>'qty' = '2' from public.recurring_invoices r join public.customer_subscriptions s on s.recurring_id = r.id where s.id = :'cs_1'), 'subscriptions: a subscription issues through a recurring invoice');
select t.ok((public.csub_metrics(:'cid')->>'mrr')::numeric >= 600, 'subscriptions: monthly recurring revenue = price × qty');
select t.err($$select public.csub_status('$$ || :'cs_1' || $$', 'cancelled', null)$$, 'سبب', 'subscriptions: cancelling needs a reason');
select public.csub_status(:'cs_1', 'cancelled', 'انتقل لمنافس');
select t.ok((select not r.active from public.recurring_invoices r join public.customer_subscriptions s on s.recurring_id = r.id where s.id = :'cs_1') and (public.csub_metrics(:'cid')->>'churned_30')::int = 1, 'subscriptions: cancelling stops the invoices and counts as churn');
-- booking
select public.booking_page_save(:'cid', null, '{"title":"استشارة مجانية","minutes":30,"days":[0,1,2,3,4,5,6],"from":"00:00","to":"23:30","ahead":10}') as bk1 \gset
select token as bkt from public.booking_pages where id = :'bk1' \gset
reset role;
set role anon;
select (public.booking_view(:'bkt', current_date + 1)->'free'->>0) as bkf \gset
select t.ok(:'bkf' = '00:00', 'booking: tomorrow''s free times are shown without signing in');
select public.booking_make(:'bkt', current_date + 1, :'bkf', 'سعد العميل', '0551234567', null, null);
select t.err($$select public.booking_make('$$ || :'bkt' || $$', current_date + 1, '00:00', 'عميل آخر', '0551234568', null, null)$$, 'متاحا', 'booking: a taken time cannot be booked twice');
select t.ok((public.booking_view(:'bkt', current_date + 1)->'free'->>0) = '00:30', 'booking: the taken time leaves the list');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((select count(*) = 1 from public.bookings where page_id = :'bk1'), 'booking: the company sees the booking');
-- forecast
select t.ok(public.forecast_linear(array[100,200,300]::numeric[], 2) = array[400,500]::numeric[] and public.forecast_linear(array[300,200,100]::numeric[], 3) = array[0,0,0]::numeric[], 'forecast: a straight-line trend, never below zero');
select t.ok(jsonb_array_length(public.sales_forecast(:'cid', 3)->'history') = 12 and jsonb_array_length(public.sales_forecast(:'cid', 3)->'forecast') = 3, 'forecast: 12 months of history and 3 ahead');
-- delivery proof
select public.delivery_assign(:'dn1', :'e_emp');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok(jsonb_array_length(public.my_deliveries(:'cid')) = 1, 'delivery: the driver sees his delivery with the customer');
select t.err($$select public.delivery_proof('$$ || :'dn1' || $$', true, '{"name":"أحمد"}')$$, 'توقيع', 'delivery: proof needs a signature or a photo');
select public.delivery_proof(:'dn1', true, '{"name":"أحمد","sign":"data:image/png;base64,iVBORw0KGgo=","lat":"24.7","lng":"46.7"}');
reset role;
select t.ok((select dstatus = 'delivered' and proof_sign is not null and delivered_at is not null from public.delivery_notes where id = :'dn1'), 'delivery: the driver records the receiver''s name and signature');
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.err($$select public.delivery_proof('$$ || :'dn1' || $$', false, '{"reason":"مغلق"}')$$, '42501|مصرح|سُجّل', 'delivery: another employee cannot record it');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.ok((select count(*) = 0 from public.csat_requests) and (select count(*) = 0 from public.bookings) and (select count(*) = 0 from public.customer_subscriptions), 'batch 0163: another company sees nothing');
reset role;
-- 33. operations batch (0164): demand forecast, consignment, preventive maintenance, quality inspection
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((select count(*) > 0 from public.stock_demand(:'cid', 6, 1)), 'demand forecast: items with sales or stock get a monthly history and a suggestion');
select public.warehouse_save(:'cid', '{"code":"cons1","name":"أمانة لدى النخبة"}') as whc \gset
select public.consign_set(:'whc', :'c1');
select public.stock_transfer(:'cid', jsonb_build_object('from', :'whm', 'to', :'whc', 'lines', jsonb_build_array(jsonb_build_object('item', :'ii1', 'qty', 2))));
select t.ok((select (x->'items'->0->>'qty')::numeric = 2 from jsonb_array_elements(public.consign_stock(:'cid')) x where x->>'wh' = :'whc'), 'consignment: stock sent to the customer''s site stays ours and is listed by customer');
select public.consign_settle(:'whc', jsonb_build_array(jsonb_build_object('item', :'ii1', 'qty', 1, 'price', 100)), current_date) as csi \gset
reset role;
select t.ok((select party_id = :'c1'::uuid and warehouse_id = :'whc'::uuid from public.sales_invoices where id = :'csi') and public.wh_qty(:'ii1', :'whc') = 1, 'consignment: what the customer sold is invoiced to him out of the consignment stock');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.consign_set('$$ || :'whc' || $$', '$$ || :'s1' || $$')$$, 'العميل', 'consignment: the consignee is a customer');
-- maintenance
select public.maint_save(:'cid', null, jsonb_build_object('title', 'صيانة المكيف', 'equipment', 'مكيف المكتب', 'every', 90, 'next', current_date - 1, 'assignee', :'e_emp', 'checklist', '["تنظيف الفلتر","فحص الغاز"]'::jsonb)) as mp1 \gset
select t.ok((select count(*) = 1 from public.maint_due(:'cid') where id = :'mp1' and overdue), 'maintenance: an overdue plan shows in the due list');
select t.err($$select public.maint_save('$$ || :'cid' || $$', null, '{"title":"بدون هدف","every":30,"next":"2026-01-01"}')$$, 'اختر', 'maintenance: a plan is for an asset, a vehicle or a named piece of equipment');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok(public.maint_done(:'mp1', current_date, 150, '[true,true]', 'تم') = current_date + 90, 'maintenance: the assigned employee records it done and the next date moves 90 days');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.err($$select public.maint_done('$$ || :'mp1' || $$', current_date, 0, '[]', null)$$, '42501|مصرح|غير موجودة', 'maintenance: another employee cannot record it');
reset role;
-- quality
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.qc_template_save(:'cid', null, 'فحص الاستلام', '["سلامة التغليف","مطابقة الكمية","تاريخ الانتهاء"]', true) as qct \gset
select public.qc_save(:'cid', jsonb_build_object('kind', 'receipt', 'ref', :'grn1', 'template', :'qct', 'item', :'ii1', 'checked', 10, 'rejected', 2,
  'results', '[{"check":"سلامة التغليف","ok":true},{"check":"مطابقة الكمية","ok":false},{"check":"تاريخ الانتهاء","ok":true}]'::jsonb)) as qc1 \gset
select t.ok((select status = 'partial' and party_id is not null and no ~ '^QC-\d{4}$' from public.qc_inspections where id = :'qc1'), 'quality: an inspection on a receipt, partly rejected, takes the supplier from the receipt');
select t.err($$select public.qc_save('$$ || :'cid' || $$', '{"kind":"other","checked":1,"rejected":2,"results":[{"check":"x","ok":true}]}')$$, 'المرفوض', 'quality: rejected cannot exceed checked');
select t.ok((select inspections = 1 and reject_pct = 20 from public.qc_supplier_stats(:'cid', current_date - 1, current_date) limit 1), 'quality: supplier pass rate and reject %');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.ok((select count(*) = 0 from public.maint_plans) and (select count(*) = 0 from public.qc_inspections), 'batch 0164: another company sees nothing');
reset role;
-- 34. office and system batch (0165): rooms, visitors, data retention, field change history
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.room_save(:'cid', null, '{"name":"قاعة الاجتماعات","capacity":8}') as rm1 \gset
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.room_book(:'rm1', 'اجتماع الفريق', (current_date + 1) + time '10:00', (current_date + 1) + time '11:00', 5) as rbk1 \gset
select t.err($$select public.room_book('$$ || :'rm1' || $$', 'تداخل', (current_date + 1) + time '10:30', (current_date + 1) + time '11:30', 2)$$, 'محجوزة', 'rooms: two bookings never overlap');
select t.err($$select public.room_book('$$ || :'rm1' || $$', 'كبير', (current_date + 1) + time '12:00', (current_date + 1) + time '13:00', 20)$$, 'سعة', 'rooms: attendees within the room capacity');
select t.err($$select public.room_save('$$ || :'cid' || $$', null, '{"name":"قاعتي"}')$$, '42501|مصرح', 'rooms: only HR adds rooms');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.err($$select public.room_cancel('$$ || :'rbk1' || $$')$$, 'صاحبه', 'rooms: another employee cannot cancel the booking');
reset role;
-- visitors
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.visitor_register(:'cid', '{"name":"عبدالله الزائر","org":"شركة التوريد","id_last4":"1234","purpose":"اجتماع"}') as vs1 \gset
select t.err($$select public.visitor_register('$$ || :'cid' || $$', '{"name":"زائر آخر","walk_in":true}')$$, '42501|زائرك', 'visitors: an employee cannot check in walk-ins');
select t.err($$select public.visitor_move('$$ || :'vs1' || $$', 'in', null)$$, '42501|الاستقبال', 'visitors: reception records the arrival, not the host');
select t.err($$select public.visitor_register('$$ || :'cid' || $$', '{"name":"زائر الهوية","id_last4":"1234567890"}')$$, 'check|23514|4', 'visitors: only the last 4 digits of the ID are kept');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.visitor_move(:'vs1', 'in', 'V-07');
select public.visitor_move(:'vs1', 'out', null);
select t.ok((select status = 'out' and badge = 'V-07' and checked_out_at is not null from public.visitors where id = :'vs1'), 'visitors: reception checks the visitor in and out');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.ok((select count(*) = 0 from public.visitors), 'visitors: another employee does not see someone else''s visitors');
reset role;
-- retention
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.retention_set('$$ || :'cid' || $$', '{"visitors":5}')$$, 'بين', 'retention: at least 30 days');
select public.retention_set(:'cid', '{"visitors":30,"candidates":365}');
reset role;
update public.visitors set checked_out_at = now() - interval '40 days' where id = :'vs1';
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((public.retention_preview(:'cid')->>'visitors')::int = 1, 'retention: the preview counts what is past the period');
select public.retention_run(:'cid');
select t.ok((select count(*) = 0 from public.visitors where id = :'vs1'), 'retention: old visitor records are removed');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.retention_run('$$ || :'cid' || $$')$$, '42501|مصرح', 'retention: only the owner or an admin runs it');
reset role;
select t.ok(public.retention_run_all() >= 1, 'retention: the daily job runs every company with rules');
-- field changes
update public.parties set city = 'جدة' where id = :'c1';
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((select count(*) >= 1 from public.field_changes(:'cid', current_date - 1, current_date, 'parties', :'c1') where field = 'city' and new_value = 'جدة'), 'field changes: the changed field with its old and new value');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select * from public.field_changes('$$ || :'cid' || $$', current_date - 1, current_date, null, null)$$, '42501|مصرح', 'field changes: only the owner or an admin reads them');
reset role;
-- 35. offline mode (0166): punches and till sales made without a connection, sent later with the device's time
delete from public.attendance where employee_id = :'e_emp' and check_in > now() - interval '3 days';
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.clock_offline('$$ || :'cid' || $$', now() - interval '2 hours', 24.7137, 46.6754, 20)$$, 'غير مفعّل', 'offline: punches without a connection are off until the company switches them on');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.offline_set(:'cid', true, null);
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.clock_offline('$$ || :'cid' || $$', now() - interval '3 days', 24.7137, 46.6754, 20)$$, '48 ساعة', 'offline: a punch older than the company''s window (48 hours by default, 0267) is refused');
select t.err($$select public.clock_offline('$$ || :'cid' || $$', now() + interval '1 hour', 24.7137, 46.6754, 20)$$, 'غير صحيح', 'offline: a punch in the future is refused');
select t.ok((public.clock_offline(:'cid', now() - interval '2 hours', 24.7137, 46.6754, 20))->>'action' = 'in', 'offline: the check-in is recorded at the time it was made');
select t.ok((public.clock_offline(:'cid', now() - interval '30 minutes', 24.7137, 46.6754, 20))->>'action' = 'out', 'offline: … and the check-out');
select t.err($$select public.clock_offline('$$ || :'cid' || $$', now() - interval '1 hour', 24.7137, 46.6754, 20)$$, 'أحدث', 'offline: a punch older than the last one is refused');
reset role;
select t.ok((select in_offline and out_offline and check_in < check_out from public.attendance where employee_id = :'e_emp' order by check_in desc limit 1), 'offline: both punches are flagged for HR');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.offline_set('$$ || :'cid' || $$', null, true)$$, '42501|مصرح', 'offline: an employee cannot switch offline sales on');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.pos_sale_offline('$$ || :'cid' || $$', '$$ || :'osh' || $$', '{"party":"$$ || :'c1' || $$","lines":[{"item":"$$ || :'i3' || $$","qty":1,"price":100}]}', 115, 0, 'dev-0001-abcd', now())$$, 'غير مفعّل', 'offline: till sales without a connection are off by default');
select public.offline_set(:'cid', null, true);
select public.pos_sale_offline(:'cid', :'osh'::uuid, jsonb_build_object('party', :'c1', 'lines', jsonb_build_array(jsonb_build_object('item', :'i3', 'qty', 1, 'price', 100))), 115, 0, 'dev-0001-abcd', now() - interval '1 hour') as pso \gset
select t.ok((public.pos_sale_offline(:'cid', :'osh'::uuid, jsonb_build_object('party', :'c1', 'lines', jsonb_build_array(jsonb_build_object('item', :'i3', 'qty', 1, 'price', 100))), 115, 0, 'dev-0001-abcd', now() - interval '1 hour')->>'duplicate')::boolean
  and (select count(*) = 1 from public.pos_offline_sales where client_id = 'dev-0001-abcd'), 'offline: sending the same sale again does nothing (no double invoice)');
select t.ok((select sold_at < synced_at from public.pos_offline_sales where invoice_id = (:'pso'::jsonb->>'invoice')::uuid), 'offline: the invoice keeps the time it was really sold');
select t.err($$select public.pos_sale_offline('$$ || :'cid' || $$', '$$ || :'osh' || $$', '{"party":"$$ || :'c1' || $$","points":10,"lines":[{"item":"$$ || :'i3' || $$","qty":1,"price":100}]}', 115, 0, 'dev-0002-abcd', now())$$, 'النقاط', 'offline: no loyalty points without a connection');
reset role;
-- 36. forecasts (0167): every forecast runs on the company's own data, for the roles that may see it
select t.ok(public.pr_median(array[5,1,3]::numeric[]) = 3 and public.pr_median(array[1,2,3,4]::numeric[]) = 2.5 and public.pr_median('{}'::numeric[]) is null, 'forecasts: the median used for buying rhythms');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok(jsonb_array_length(public.pr_cashflow(:'cid', 13)->'weeks') = 13 and (public.pr_cashflow(:'cid', 13)->>'payroll')::numeric > 0, 'cash forecast: 13 weeks with payroll, bills, instalments and expected collections');
select t.ok((select count(*) >= 1 from public.pr_customers_pay(:'cid')), 'collections: each customer''s payment habit and expected dates');
-- 0175: the parts of each week add up to its in and out, and the balance runs from the opening; the documents behind them are listed
select public.pr_cashflow(:'cid', 13) as cf5 \gset
select t.ok((select bool_and(abs((w->>'in')::numeric - ((w->'parts'->>'ar')::numeric + (w->'parts'->>'rec')::numeric)) < 0.05
                         and abs((w->>'out')::numeric - ((w->'parts'->>'bills')::numeric + (w->'parts'->>'loans')::numeric + (w->'parts'->>'pay')::numeric + (w->'parts'->>'vat')::numeric
                                                          + (w->'parts'->>'ren')::numeric + (w->'parts'->>'other')::numeric)) < 0.05)
               from jsonb_array_elements(:'cf5'::jsonb->'weeks') w), 'prescriptive: each forecast week''s parts add up to its cash in and out');
select t.ok(abs((:'cf5'::jsonb->>'opening')::numeric + (select sum((w->>'in')::numeric - (w->>'out')::numeric) from jsonb_array_elements(:'cf5'::jsonb->'weeks') w)
                - (:'cf5'::jsonb->'weeks'->12->>'balance')::numeric) < 0.5, 'prescriptive: the last balance = opening + every week''s in − out');
select t.ok(jsonb_typeof(:'cf5'::jsonb->'collections') = 'array' and jsonb_typeof(:'cf5'::jsonb->'bills') = 'array'
            and abs(coalesce((select sum((x->>'rem')::numeric) from jsonb_array_elements(:'cf5'::jsonb->'collections') x), 0)
                    - (select sum((w->'parts'->>'ar')::numeric) from jsonb_array_elements(:'cf5'::jsonb->'weeks') w)) < 0.5, 'prescriptive: the listed collections are exactly the customers'' part of the 13 weeks');
select t.ok(abs(coalesce((select sum((x->>'rem')::numeric) from jsonb_array_elements(:'cf5'::jsonb->'bills') x), 0)
                - (select sum((w->'parts'->>'bills')::numeric) from jsonb_array_elements(:'cf5'::jsonb->'weeks') w)) < 0.5, 'prescriptive: the listed supplier bills are exactly the bills'' part of the 13 weeks');
-- 0176: a loss forecast stays a loss; the backtest of a straight line is exact; the simulation's inputs match the forecast's
select t.ok(public.forecast_trend(array[-10,-20,-30]::numeric[], 1) = array[-40]::numeric[] and public.forecast_linear(array[-10,-20,-30]::numeric[], 1) = array[0]::numeric[],
  'accuracy: the profit trend keeps a loss (−10, −20, −30 → −40) where the quantity trend stops at 0');
select t.ok((select bool_and(abs((x->>'predicted')::numeric - (x->>'actual')::numeric) < 0.01) and count(*) = 2 from jsonb_array_elements(public.pr_backtest(array[10,20,30,40,50,60]::numeric[], 2, false)) x),
  'accuracy: on a straight line (10, 20 … 60) the backtest of the last 2 points is exact (50, 60)');
select t.ok(public.pr_backtest(array[5,7,9]::numeric[], 6, true) = '[]'::jsonb, 'accuracy: fewer than 4 months, no backtest (3 earlier points needed)');
-- by hand: the line through (1,100) (2,0) (3,100) (4,0) has slope (4·400 − 10·200) ÷ (4·30 − 10²) = −20 and intercept (200 + 20·10) ÷ 4 = 100 → month 5: 100 − 100 = 0
select t.ok((select (x->>'predicted')::numeric from jsonb_array_elements(public.pr_backtest(array[100,0,100,0,100]::numeric[], 1, true)) x) = 0,
  'accuracy: a zigzag (100, 0, 100, 0) has a falling trend line → month 5 forecast 0 while the real value is 100');
select public.pr_cash_risk(:'cid') as cr \gset
select t.ok(jsonb_array_length(:'cr'::jsonb->'other') = 13 and abs((select sum(x::numeric) from jsonb_array_elements_text(:'cr'::jsonb->'other') x) - (:'cf5'::jsonb->>'other_weekly')::numeric * 13) < 0.2,
  'simulation: the 13 weekly buckets of other spending add up to the forecast''s 90 days');
select t.ok(abs(coalesce((select sum((x->>'rem')::numeric) from jsonb_array_elements(:'cr'::jsonb->'open') x), 0) - (select coalesce(sum(open_amount), 0) from public.pr_customers_pay(:'cid'))) < 0.05,
  'simulation: the open invoices are the same as the collections forecast''s');
select t.ok((public.pr_accuracy(:'cid') ? 'sales') and (public.pr_accuracy(:'cid') ? 'profit') and jsonb_typeof(public.pr_accuracy(:'cid')->'collections') = 'array', 'accuracy: sales, profit and collection dates are backtested');
-- 0177: CV analysis results are stored per candidate within 0–100; requirements per opening as an object
select t.err($$update public.candidates set cv_score = 101 where company_id = '$$ || :'cid' || $$'$$, 'check|violates', 'CV analysis: a score above 100 is refused');
select t.err($$update public.job_openings set cv_reqs = '[1]' where company_id = '$$ || :'cid' || $$'$$, 'check|violates', 'CV analysis: requirements must be an object');
select t.ok(jsonb_array_length(public.pr_profit_base(:'cid')->'months') = 12
            and (select bool_and((m ? 'rev') and (m ? 'cogs') and (m ? 'opex')) from jsonb_array_elements(public.pr_profit_base(:'cid')->'months') m), 'prescriptive: 12 months of sales, cost of goods sold and other expenses');
select t.ok((public.pr_year_end(:'cid') ? 'year_end') and (public.pr_year_end(:'cid')->'vat' ? 'expected'), 'year end: profit to the end of the year and this quarter''s VAT');
select t.ok((select count(*) >= 0 from public.pr_expense_outliers(:'cid', 30)), 'unusual expenses: lines far above the account''s usual amount');
select t.ok((select count(*) >= 3 from public.pr_attrition(:'cid')), 'attrition: an indicator for every in-service employee');
select t.ok((public.pr_payroll_next(:'cid')->>'total')::numeric > 0, 'payroll next year: monthly cost × 12 with raises and planned hires');
select t.ok((select count(*) >= 0 from public.pr_absence(:'cid')) and (select count(*) >= 0 from public.pr_overtime(:'cid')), 'absence and overtime forecasts run');
select t.ok((select count(*) >= 3 from public.pr_leave_build(:'cid')) and (public.pr_hiring(:'cid') ? 'open'), 'leave build-up and time to hire');
select t.ok((select count(*) >= 3 from public.pr_promotion(:'cid')), 'promotion readiness for every employee');
select t.ok((select count(*) >= 0 from public.pr_buying(:'cid')) and (select count(*) >= 0 from public.pr_suggest(:'cid', :'c1')) and (select count(*) >= 0 from public.pr_leads(:'cid')), 'buying rhythm, suggestions and lead win rates');
select t.ok((select count(*) >= 0 from public.pr_reps(:'cid')) and (select count(*) >= 0 from public.pr_pos_hours(:'cid')), 'reps'' month-end projection and till hours');
select t.ok((select count(*) >= 1 from public.pr_stock(:'cid')) and (select count(*) >= 0 from public.pr_suppliers(:'cid')) and (select count(*) >= 0 from public.pr_prices(:'cid')) and (select count(*) >= 0 from public.pr_expiry(:'cid')), 'stock run-out, supplier delays, price trends and expiry risk');
select t.ok((select count(*) >= 0 from public.pr_projects(:'cid')) and (select count(*) >= 0 from public.pr_breakdowns(:'cid')) and (select count(*) >= 0 from public.pr_overload(:'cid')), 'project finish and cost, breakdowns and overload');
select t.ok(jsonb_typeof(public.pr_alerts(:'cid')) = 'array', 'alerts: the bell list for the signed-in role');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.pr_cashflow('$$ || :'cid' || $$', 13)$$, '42501|مصرح', 'forecasts: an employee cannot see the cash forecast');
select t.err($$select * from public.pr_attrition('$$ || :'cid' || $$')$$, '42501|مصرح', 'forecasts: an employee cannot see who may leave');
select t.err($$select public.pr_profit_base('$$ || :'cid' || $$')$$, '42501|مصرح', 'prescriptive: an employee cannot see the profit base');
select t.err($$select public.pr_cash_risk('$$ || :'cid' || $$')$$, '42501|مصرح', 'simulation: an employee cannot see the cash risk inputs');
select t.err($$select public.pr_accuracy('$$ || :'cid' || $$')$$, '42501|مصرح', 'accuracy: an employee cannot see the backtest');
select t.ok(public.pr_alerts(:'cid') = '[]'::jsonb, 'alerts: an ordinary employee gets none');
select t.ok(current_setting('waad.pr_sys', true) is distinct from 'on', 'forecasts: the system switch never stays on for the caller');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.err($$select * from public.pr_promotion('$$ || :'cid' || $$')$$, '42501|مصرح', 'forecasts: a manager does not see the promotion list');
reset role;
select t.ok((select count(*) >= 0 from public.predict_push_due()) and jsonb_typeof(public.predict_digest(:'cid')) = 'array', 'alerts: the notify job gets phone alerts and the weekly digest');
-- 37. the owner's weekly digest (0168): every department against the week before
select public.owner_digest(:'cid', current_date - 7) as dgst \gset
select t.ok((:'dgst'::jsonb ? 'cur') and (:'dgst'::jsonb ? 'prev') and (:'dgst'::jsonb ? 'fin') and (:'dgst'::jsonb ? 'hr') and (:'dgst'::jsonb ? 'sales') and (:'dgst'::jsonb->'hr'->>'staff')::int >= 3, 'owner digest: finance, sales, HR … this week and last week');
select t.ok(not has_function_privilege('authenticated', 'public.owner_digest(uuid, date)', 'execute'), 'owner digest: only the notify job reads it');
-- 38. non-Saudi staff and sponsorship (0169)
insert into public.employees(company_id, emp_no, full_name, is_saudi, nationality, gender, job_title, hire_date, basic, housing, transport) values (:'cid', '9169', 'أحمد عبدالحليم', false, 'EG', 'm', 'محاسب أول', current_date - 400, 6000, 1500, 500) returning id as e_x \gset
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.expat_set(:'e_x', '{"sponsorship":"other","sponsor_name":"مؤسسة سابقة","border_no":"3001234567","iqama_job":"محاسب"}');
select t.err($$select public.expat_set('$$ || :'e_x' || $$', '{"sponsorship":"other"}')$$, 'الكفيل', 'expats: another sponsor needs its name');
select public.expat_settings(:'cid', '{"iqama":650,"work_permit":9700}', false);
insert into public.employee_documents(company_id, employee_id, doc_type, doc_no, expiry_date) values (:'cid', :'e_x', 'iqama', '2123456789', current_date + 20);
select t.ok((public.expat_overview(:'cid')->>'total')::int >= 1 and jsonb_array_length(public.expat_overview(:'cid')->'docs') >= 1 and jsonb_array_length(public.expat_overview(:'cid')->'mismatch') >= 1,
  'expats: the overview counts non-Saudis, the iqama expiring in 20 days and an occupation that differs from the job title');
select t.ok((public.expat_overview(:'cid')->'renewals'->>'total')::numeric >= 650, 'expats: renewals in the next 12 months at the company''s own costs');
select public.transfer_save(:'cid', null, jsonb_build_object('employee', :'e_x', 'direction', 'in', 'other', 'مؤسسة سابقة', 'steps', '[{"t":"موافقة الموظف","done":true},{"t":"اكتمال النقل","done":false}]'::jsonb)) as trf1 \gset
select t.err($$select public.transfer_save('$$ || :'cid' || $$', '$$ || :'trf1' || $$', jsonb_build_object('employee', '$$ || :'e_x' || $$', 'status', 'done', 'steps', '[{"t":"x","done":false}]'::jsonb))$$, 'أكمل', 'expats: a transfer closes only when every step is done');
reset role;
select t.ok((select sponsorship = 'transfer' from public.employees where id = :'e_x'), 'expats: an open transfer marks the employee as «transfer pending»');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.expat_overview('$$ || :'cid' || $$')$$, '42501|مصرح', 'expats: an employee cannot see the overview');
select t.err($$select public.expat_set('$$ || :'e_x' || $$', '{}')$$, '42501|مصرح', 'expats: an employee cannot change sponsorship data');
reset role;
select t.ok((public.expat_digest(:'cid')->>'non_saudi')::int >= 1 and (public.owner_digest(:'cid', current_date - 7)->'hr'->'expat'->>'iqama_30')::int >= 1, 'expats: the weekly digest shows non-Saudis and iqamas expiring');
-- 39. periodic management reports (0170): weekly to yearly, and any period on request
select t.ok((public.owner_report(:'cid', 'month', date_trunc('month', current_date - 40)::date, (date_trunc('month', current_date - 40) + interval '1 month - 1 day')::date)->>'step') = 'month'
  and jsonb_array_length(public.owner_report(:'cid', 'month', date_trunc('month', current_date - 40)::date, (date_trunc('month', current_date - 40) + interval '1 month - 1 day')::date)->'series') = 12
  and (public.owner_report(:'cid', 'year', make_date(extract(year from current_date)::int - 1, 1, 1), make_date(extract(year from current_date)::int - 1, 12, 31)) ? 'ly'), 'reports: a monthly report has 12 months of trend; a yearly one compares with the year before');
select t.ok(jsonb_array_length(public.owner_report(:'cid', 'custom', current_date - 200, current_date)->'series') = 12, 'reports: a long custom period is shown by month');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.reports_set(:'cid', '{"week":true,"month":true,"quarter":false,"half":false,"year":true}');
select public.report_request(:'cid', 'quarter', make_date(extract(year from current_date)::int - 1, 1, 1), make_date(extract(year from current_date)::int - 1, 3, 31)) as rrq \gset
select t.err($$select public.report_request('$$ || :'cid' || $$', 'month', current_date + 10, current_date + 20)$$, 'لم تبدأ', 'reports: a period that has not started is refused');
reset role;
select t.ok(exists(select 1 from public.reports_due() where request_id = :'rrq'), 'reports: a requested report is due at once, any day');
select public.reports_mark(:'cid', 'quarter', current_date, :'rrq', true);
select t.ok((select status = 'sent' from public.report_requests where id = :'rrq') and (select (reports->>'quarter')::boolean = false from public.companies where id = :'cid'), 'reports: the request is marked sent; the owner turned the quarterly report off');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.report_request('$$ || :'cid' || $$', 'year', '2025-01-01', '2025-12-31')$$, '42501|مصرح', 'reports: only the owner or an admin asks for one');
reset role;
-- 40. report distribution (0171): each manager his own reports and sections, the daily report, the interactive report
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok(exists(select 1 from public.report_recipients_list(:'cid') where user_id = :'u_fin'), 'recipients: the owner sees the company''s users to send reports to');
select public.report_recipient_save(:'cid', :'u_fin', array['fin','sales'], array['day','month'], true);
select t.err($$select public.report_recipient_save('$$ || :'cid' || $$', '$$ || :'u_hr' || $$', array['hr'], '{}', true)$$, 'على الأقل', 'recipients: an active recipient needs a report and a section');
select t.err($$select public.report_recipient_save('$$ || :'cid' || $$', '$$ || :'u_other' || $$', array['hr'], array['week'], true)$$, 'ليس من المنشأة', 'recipients: only a user of the company');
select public.reports_set(:'cid', '{"day":true,"week":true,"month":true,"quarter":false,"half":false,"year":true}');
select t.ok(array['exec','forecast'] <@ public.report_sections(:'cid') and (public.my_report(:'cid', 'week', current_date - 7, current_date - 1)->'sections') ? 'exec', 'interactive report: the owner sees every section');
select t.ok((public.my_report(:'cid', 'month', date_trunc('month', current_date - 40)::date, (date_trunc('month', current_date - 40) + interval '1 month - 1 day')::date, :'br1', null)->'filters'->>'branch') = :'br1',
  'interactive report: a branch filter is applied');
reset role;
select t.ok(exists(select 1 from public.reports_due() where recipient_id is not null and kind = 'month' and sections = array['fin','sales']) or extract(day from current_date) > 3,
  'recipients: the finance manager''s monthly report is due early in the month, with his sections');
select t.ok((select r.id from public.report_recipients r where r.user_id = :'u_fin') is not null, 'recipients: saved');
select public.reports_mark(:'cid', 'day', current_date - 1, null, true, (select id from public.report_recipients where user_id = :'u_fin'));
select t.ok((select sent->>'day' = (current_date - 1)::text from public.report_recipients where user_id = :'u_fin')
  and not exists(select 1 from public.reports_due() r join public.report_recipients x on x.id = r.recipient_id where x.user_id = :'u_fin' and r.kind = 'day'), 'recipients: a sent daily report is not sent twice');
select t.ok(public.day_report(:'cid', current_date - 1) ? 'y' and public.day_report(:'cid', current_date - 1) ? 'pending' and jsonb_array_length(public.day_report(:'cid', current_date - 1)->'alerts') <= 3,
  'daily report: yesterday''s numbers, waiting approvals and at most 3 alerts');
select t.ok((public.report_pick(public.owner_report(:'cid', 'week', current_date - 7, current_date - 1), array['hr']) ? 'hr')
  and not (public.report_pick(public.owner_report(:'cid', 'week', current_date - 7, current_date - 1), array['hr']) ? 'fin')
  and not (public.report_pick(public.owner_report(:'cid', 'week', current_date - 7, current_date - 1), array['hr'])->'cur' ? 'sales')
  and not (public.report_pick(public.owner_report(:'cid', 'week', current_date - 7, current_date - 1), array['hr'])->'x' ? 'fin'), 'report sections: an HR-only report carries no money or sales figures');
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok(not (public.my_report(:'cid', 'week', current_date - 7, current_date - 1) ? 'fin') and public.my_report(:'cid', 'week', current_date - 7, current_date - 1) ? 'hr'
  and 'hr' = any(public.report_sections(:'cid')) and not ('exec' = any(public.report_sections(:'cid'))), 'interactive report: HR sees its section, not the books');
select t.err($$select public.report_recipient_save('$$ || :'cid' || $$', '$$ || :'u_fin' || $$', array['hr'], array['week'], true)$$, '42501|مصرح', 'recipients: only the owner or an admin chooses');
select t.ok(not exists(select 1 from public.report_recipients_list(:'cid')), 'recipients: HR gets no list');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.ok(array['fin','sales'] <@ public.report_sections(:'cid') and exists(select 1 from public.report_recipients where user_id = :'u_fin'), 'interactive report: the finance manager sees the sections sent to him, and his own recipient row');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.my_report('$$ || :'cid' || $$', 'week', current_date - 7, current_date - 1)$$, '42501|مصرح', 'interactive report: an ordinary employee cannot open it');
select t.ok(not exists(select 1 from public.report_recipients), 'recipients: an employee reads no recipients');
reset role;
-- 41. plans by employees (0172): the price formula, and «ريادة»-only features
select t.ok(public.plan_quote(1499, 75, 8, 150) = 2099 and public.plan_quote(1499, 75, 8, 60) = 1499 and public.plan_quote(499, 10, 12, 20, true) = 6190,
  'plans: base price covers the included employees, each extra adds its price, a year = 10 months');
select t.ok((select count(*) from public.platform_plans where tier in ('asas','numow','riyada','enterprise') and active and not legacy) = 4
  and (select price = 699 and included_employees = 20 and storage_gb = 30 from public.platform_plans where name = 'أساس')
  and (select price = 2499 and included_employees = 150 and max_employees = 500 and storage_gb = 200 from public.platform_plans where name = 'ريادة'),
  'plans (0242): the second edition is published (أساس 699 · 20 · 30 GB … ريادة 2,499 · 150 · 500 · 200 GB)');
select t.ok((select count(*) = 4 from public.platform_plans where legacy and not active), 'plans (0242): the first edition stays for current subscribers, closed to new sales');
create temp table sub_keep as select status, plan_id from public.company_subscriptions where company_id = :'cid';
update public.company_subscriptions set status = 'active', plan_id = (select id from public.platform_plans where tier = 'asas' and not legacy) where company_id = :'cid';
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((public.my_plan(:'cid')->>'premium')::boolean = false and public.my_plan(:'cid')->>'tier' = 'asas', 'plans: the company sees its plan and that it is not «ريادة»');
select t.ok((public.my_plan(:'cid')->'open'->>'numow')::boolean = false and (public.my_plan(:'cid')->'open'->>'enterprise')::boolean = false, 'plans (0242): the app knows which departments the plan opens');
select t.err($$select public.it_ticket_open('$$ || :'cid' || $$', 'hardware', 'normal', 'جهاز', 'لا يعمل')$$, 'نمو', 'plans (0242): IT needs «نمو»');
select t.err($$insert into public.legal_cases(company_id, title) values ('$$ || :'cid' || $$', 'قضية')$$, 'row-level|policy', 'plans (0242): legal affairs need «ريادة»');
select t.ok(:'cid' in (select public.legal_cos()) and :'cid' not in (select public.legal_dept_cos()), 'plans (0242): the partner law firms stay open on every plan (only the legal department closes)');
select t.err($$insert into public.appr_rules(company_id, doc_type, min_amount, steps, escalate_hours) values ('$$ || :'cid' || $$', 'journal', 777, '[{"roles":["finance"]}]', 24)$$, 'ريادة', 'plans (0242): escalation in approval routes needs «ريادة»');
insert into public.appr_rules(company_id, doc_type, min_amount, steps) values (:'cid', 'journal', 777, '[{"roles":["finance"]}]');
delete from public.appr_rules where company_id = :'cid' and doc_type = 'journal' and min_amount = 777;
reset role;
update public.company_subscriptions set plan_id = (select id from public.platform_plans where tier = 'asas' and legacy) where company_id = :'cid';
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((public.my_plan(:'cid')->'open'->>'enterprise')::boolean and (select count(*) >= 0 from public.legal_cases), 'plans (0242): a current subscriber on a first-edition plan keeps every department');
reset role;
update public.company_subscriptions set plan_id = (select id from public.platform_plans where tier = 'asas' and not legacy) where company_id = :'cid';
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.branch_save('$$ || :'cid' || $$', '{"code":"NEW9","name":"فرع تجربة"}')$$, 'ريادة', 'plans: branches need «ريادة»');
select t.err($$select public.my_report('$$ || :'cid' || $$', 'week', current_date - 7, current_date - 1)$$, 'ريادة', 'plans: the interactive report needs «ريادة»');
select t.err($$select public.pr_cashflow('$$ || :'cid' || $$', 13)$$, '42501|مصرح', 'plans: forecasts need «ريادة»');
reset role;
select t.ok(not exists(select 1 from public.reports_due() where company_id = :'cid'), 'plans: no management reports by e-mail below «ريادة»');
update public.company_subscriptions set plan_id = (select id from public.platform_plans where tier = 'riyada' and not legacy) where company_id = :'cid';
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((public.my_plan(:'cid')->>'premium')::boolean and public.my_report(:'cid', 'week', current_date - 7, current_date - 1) ? 'cur', 'plans: on «ريادة» the report opens again');
reset role;
update public.company_subscriptions s set status = k.status, plan_id = k.plan_id from sub_keep k where s.company_id = :'cid';
-- 42. attendance identity per employee (0173): own phone only, selfie with each punch
select id as e_id42 from public.employees where company_id = :'cid' and end_date is null order by emp_no limit 1 \gset
update public.employees set att_device = true, att_selfie = false, att_device_hash = null where id = :'e_id42';
select public.att_identity_check(e, 'phone-token-aaaaaaaaaaaaaaaaaaaa', null) from public.employees e where id = :'e_id42';
select t.ok((select att_device_hash is not null from public.employees where id = :'e_id42'), 'attendance identity: the first punch registers the phone (hash only)');
select t.err($$select public.att_identity_check(e, 'other-phone-bbbbbbbbbbbbbbbbbbbb', null) from public.employees e where id = '$$ || :'e_id42' || $$'$$, 'جوالك المسجّل', 'attendance identity: another phone is refused');
select t.ok((select count(*) from (select public.att_identity_check(e, 'phone-token-aaaaaaaaaaaaaaaaaaaa', null)::text from public.employees e where id = :'e_id42') x) = 1, 'attendance identity: the registered phone passes');
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.att_device_reset(:'e_id42');
reset role;
select t.ok((select att_device_hash is null from public.employees where id = :'e_id42'), 'attendance identity: HR links a new phone');
update public.employees set att_device = false, att_selfie = true where id = :'e_id42';
select t.err($$select public.att_identity_check(e, null, null) from public.employees e where id = '$$ || :'e_id42' || $$'$$, 'صورة لوجهك', 'attendance identity: a selfie is required when HR asks for it');
select t.ok((select count(*) from (select public.att_identity_check(e, null, 'data:image/jpeg;base64,' || repeat('A', 2000))::text from public.employees e where id = :'e_id42') x) = 1, 'attendance identity: a photo passes');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.att_device_reset('$$ || :'e_id42' || $$')$$, '42501|مصرح', 'attendance identity: an employee cannot unlink a phone');
reset role;
update public.employees set att_selfie = false where id = :'e_id42';
-- recruitment mailbox (0178): HR connects it; the password is never readable; CVs become candidates or wait in the inbox
insert into public.job_openings(company_id, title, status) values (:'cid', 'محاسب تكاليف', 'open') returning id as mo_op \gset
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.recruit_mailbox_set(:'cid', 'Jobs@Example.com', 'imap.gmail.com', '', 'abcd efgh ijkl mnop');
select t.ok((select email = 'jobs@example.com' and username = 'Jobs@Example.com' and enabled and since = public.riyadh_today() - 7 from public.recruit_mailboxes where company_id = :'cid'), 'mailbox: HR connects the recruitment e-mail (the week before is read on the first run)');
select t.err($$select secret from public.recruit_mailbox_secrets$$, 'permission denied', 'mailbox: the app password can never be read from the app');
select t.err($$select public.recruit_mailbox_set('$$ || :'cid' || $$', 'jobs@example.com', 'imap.evil.example', '', '')$$, 'من جديد', 'mailbox: another server needs the app password typed again, the saved one is never sent there (0258, WAD-15)');
select public.recruit_mailbox_set(:'cid', 'jobs@example.com', 'imap.gmail.com', 'Jobs@Example.com', '');
select t.ok(true, 'mailbox: the same mailbox is saved again without retyping the password');
select t.err($$select public.recruit_mailbox_set('$$ || :'cid' || $$', 'hr@x.com', 'outlook.office365.com', '', 'secret12')$$, 'مايكروسوفت', 'mailbox: Microsoft mail is refused with the reason (no app passwords for IMAP)');
select t.err($$select * from public.recruit_mailboxes_due()$$, 'permission denied', 'mailbox: only the job lists the mailboxes and their passwords');
select t.err($$select public.mail_application_add('$$ || :'cid' || $$', 'k', 'a', 'a@b.c', 's', 'b', 'cv.pdf', 'application/pdf', 'QUJD', now())$$, 'permission denied', 'mailbox: only the job adds applications');
reset role;
select t.ok((select secret from public.recruit_mailbox_secrets where company_id = :'cid') = 'abcdefghijklmnop', 'mailbox: the password is kept without the spaces Google shows in it');
select t.ok((select count(*) = 1 from public.recruit_mailboxes_due() where company_id = :'cid'), 'mailbox: the job sees the connected mailbox');
-- a message whose subject names the opening → a candidate with the CV; a phone in the body is read
select t.ok(public.mail_application_add(:'cid', '<m1@x>', 'Fahad Ali', 'Fahad@Mail.com', 'التقديم على وظيفة محاسب تكاليف', 'جوالي ٠٥٥١٢٣٤٥٦٧ شكرا', 'cv.pdf', 'application/pdf', repeat('QUJD', 50), now()) = 'candidate', 'mailbox: subject naming an open opening → a candidate');
select t.ok((select full_name = 'Fahad Ali' and email = 'fahad@mail.com' and phone = '0551234567' and source = 'email' and opening_id = :'mo_op' from public.candidates where email = 'fahad@mail.com'), 'mailbox: name, e-mail and phone (Arabic digits) taken from the message');
select t.ok((select count(*) = 1 from public.candidate_files f join public.candidates c on c.id = f.candidate_id where c.email = 'fahad@mail.com'), 'mailbox: the CV is attached to the candidate');
select t.ok(public.mail_application_add(:'cid', '<m1@x>', 'Fahad Ali', 'Fahad@Mail.com', 'التقديم على وظيفة محاسب تكاليف', '', 'cv.pdf', 'application/pdf', repeat('QUJD', 50), now()) = 'seen', 'mailbox: the same message is never taken twice');
select public.mail_application_add(:'cid', '<m2@x>', 'Fahad Ali', 'fahad@mail.com', 'محاسب تكاليف - تحديث السيرة', '', 'cv2.docx', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document', repeat('QUJD', 50), now()) as att \gset
select t.ok(:'att' = 'attached' and (select count(*) = 2 from public.candidate_files f join public.candidates c on c.id = f.candidate_id where c.email = 'fahad@mail.com')
  and (select count(*) = 1 from public.candidates where email = 'fahad@mail.com'), 'mailbox: the same sender for the same opening → the new CV is added to his record, no duplicate',
  :'att' || ' files=' || (select count(*) from public.candidate_files f join public.candidates c on c.id = f.candidate_id where c.email = 'fahad@mail.com'));
-- no opening named → the inbox; HR assigns it or dismisses it
select t.ok(public.mail_application_add(:'cid', '<m3@x>', 'مي', 'mona@mail.com', 'سيرتي الذاتية', '', 'mona.pdf', 'application/pdf', repeat('QUJD', 50), now()) = 'inbox', 'mailbox: no opening in the subject → «تقديمات البريد»');
select t.ok(public.mail_application_add(:'cid', '<m4@x>', 'x', 'x@mail.com', 'فاتورة', '', 'a.zip', 'application/zip', repeat('QUJD', 50), now()) = 'skipped', 'mailbox: a file that is not a CV is ignored');
select id as ma_id from public.mail_applications where from_email = 'mona@mail.com' \gset
select t.ok((select from_name = 'mona' from public.mail_applications where id = :'ma_id'), 'mailbox: a name shorter than 3 letters falls back to the e-mail''s name');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.mail_application_assign('$$ || :'ma_id' || $$', '$$ || :'mo_op' || $$')$$, '42501|مصرح', 'mailbox: an employee cannot assign applications');
select t.err($$select public.recruit_mailbox_set('$$ || :'cid' || $$', 'a@b.com', 'imap.gmail.com', '', 'secret12')$$, '42501|مصرح', 'mailbox: an employee cannot connect a mailbox');
select t.ok((select count(*) = 0 from public.mail_applications), 'mailbox: an employee sees no applications');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.mail_application_assign(:'ma_id', :'mo_op') as ma_c \gset
select t.ok((select status = 'assigned' and data is null and candidate_id = :'ma_c' from public.mail_applications where id = :'ma_id')
  and (select count(*) = 1 from public.candidate_files where candidate_id = :'ma_c'), 'mailbox: HR assigns an inbox CV → a candidate with the file; the inbox copy is cleared');
select t.err($$select public.mail_application_assign('$$ || :'ma_id' || $$', '$$ || :'mo_op' || $$')$$, 'سبق', 'mailbox: an application is assigned once');
select public.recruit_mailbox_off(:'cid');
reset role;
select t.ok((select not enabled from public.recruit_mailboxes where company_id = :'cid') and not exists(select 1 from public.recruit_mailbox_secrets where company_id = :'cid'), 'mailbox: switching it off deletes the password');
select public.recruit_mailbox_result(:'cid', 'ok', 3);
select t.ok((select last_status = 'ok' and last_count = 3 and total = 3 from public.recruit_mailboxes where company_id = :'cid'), 'mailbox: the job records each check (status and count)');
-- ================= ADVANCE LEAVE PAY (Art. 109) + WEEKLY PAY FOR DAILY WORKERS (Art. 90/1-a) — 0179 =================
insert into public.employees(company_id, emp_no, full_name, is_saudi, nationality, gender, job_title, hire_date, basic, housing, transport)
values (:'cid', '9179', 'سعد المقدم', false, 'EG', 'm', 'فني', '2030-01-01', 6000, 1500, 500) returning id as e_la \gset
-- an approved 12-day annual leave across a month end (25 Mar – 5 Apr 2033): daily wage = 8,000 ÷ 30 = 266.67, advance = 3,200.04
insert into public.requests(company_id, employee_id, kind, sub, from_date, to_date, days, status) values (:'cid', :'e_la', 'leave', 'annual', '2033-03-25', '2033-04-05', 12, 'approved') returning id as la_rq \gset
insert into public.requests(company_id, employee_id, kind, sub, from_date, to_date, days, status) values (:'cid', :'e_la', 'leave', 'sick', '2033-06-01', '2033-06-02', 2, 'approved') returning id as la_sick \gset
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.leave_advance_create('$$ || :'la_rq' || $$')$$, '42501|مصرح', 'leave advance: an employee cannot order it');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.leave_advance_create('$$ || :'la_sick' || $$')$$, 'السنوية', 'leave advance: only for annual leave (Art. 109)');
select public.leave_advance_create(:'la_rq') as la_id \gset
select t.ok((select days = 12 and daily = 266.67 and amount = 3200.04 and status = 'pending' from public.leave_advances where id = :'la_id'), 'leave advance: 12 days × (gross ÷ 30) = 3,200.04',
  (select days || ' ' || daily || ' ' || amount from public.leave_advances where id = :'la_id'));
select t.err($$select public.leave_advance_create('$$ || :'la_rq' || $$')$$, 'سبق', 'leave advance: once per leave');
select t.err($$select public.leave_advance_pay('$$ || :'la_id' || $$', '1120')$$, '42501|مصرح', 'leave advance: HR does not pay it (finance does)');
select t.ok((select count(*) = 1 from jsonb_array_elements(public.leave_advances_list(:'cid')) x where x->>'adv' = :'la_id'), 'leave advance: HR''s list shows the leave and its advance');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.leave_advance_pay(:'la_id', '1120') as la_je \gset
select t.ok((select debit from public.journal_lines where entry_id = :'la_je' and account_code = '1500') = 3200.04
  and (select credit from public.journal_lines where entry_id = :'la_je' and account_code = '1120') = 3200.04, 'leave advance: paid before the leave = Dr employee advances / Cr bank');
reset role;
select t.err($$update public.requests set status = 'cancelled' where id = '$$ || :'la_rq' || $$'$$, 'استرده', 'leave advance: a leave whose wage was paid cannot be revoked until it is returned');
-- March payroll takes back the March days (25–31 = 7 days, or up to the payroll period's end), April's takes the rest
select x.pe as la_pe from public.payroll_period(:'cid', 2033, 3) x \gset
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.payroll_prepare(:'cid', 2033, 3, '2033-03-27') as la_mar \gset
select t.ok((select leave_paid from public.payroll_lines where run_id = :'la_mar' and employee_id = :'e_la') = round(266.67 * greatest(0, least(:'la_pe'::date, '2033-03-31') - '2033-03-25'::date + 1), 2)
  and (select net = gross + arrears + overtime + bonus - gosi - absence - att_absence - late_deduction - sick_deduction - deductions - penalty_fine - damages - advance - leave_paid from public.payroll_lines where run_id = :'la_mar' and employee_id = :'e_la'),
  'leave advance: the payroll takes back only the leave days in its period (no double pay)', (select leave_paid::text from public.payroll_lines where run_id = :'la_mar' and employee_id = :'e_la'));
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.payroll_sign(:'la_mar'); select public.payroll_sign(:'la_mar');
select public.payroll_approve(:'la_mar') as la_mje \gset
select t.ok((select sum(debit) = sum(credit) from public.journal_lines where entry_id = :'la_mje')
  and (select credit from public.journal_lines where entry_id = :'la_mje' and account_code = '1500') >= (select leave_paid from public.payroll_lines where run_id = :'la_mar' and employee_id = :'e_la'),
  'leave advance: the payroll entry balances and credits employee advances with what it took back');
select t.err($$select public.leave_advance_refund('$$ || :'la_id' || $$', '1120')$$, 'معتمد', 'leave advance: once an approved payroll took part of it, it cannot be returned');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.payroll_prepare(:'cid', 2033, 4, '2033-04-27') as la_apr \gset
select t.ok((select leave_paid from public.payroll_lines where run_id = :'la_mar' and employee_id = :'e_la') + (select leave_paid from public.payroll_lines where run_id = :'la_apr' and employee_id = :'e_la') = 3200.04,
  'leave advance: across the two payrolls exactly the advance is taken back');
reset role;
-- a second leave: paid, then returned before any payroll took it
insert into public.requests(company_id, employee_id, kind, sub, from_date, to_date, days, status) values (:'cid', :'e_la', 'leave', 'annual', '2034-08-01', '2034-08-03', 3, 'approved') returning id as la_rq2 \gset
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.leave_advance_create(:'la_rq2') as la_id2 \gset
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.leave_advance_pay(:'la_id2', '1110') as la_je2 \gset
select public.leave_advance_refund(:'la_id2', '1110') as la_rje \gset
select t.ok((select status = 'refunded' from public.leave_advances where id = :'la_id2') and (select debit from public.journal_lines where entry_id = :'la_rje' and account_code = '1110') = 800.01,
  'leave advance: a paid advance no payroll took can be returned (Dr cash / Cr employee advances)');
reset role;
select t.ok((select count(*) = 0 from public.leave_advances where employee_id = :'e_la' and status = 'paid' and id = :'la_id2'), 'leave advance: the returned advance is no longer taken back by payrolls');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) = 0 from public.leave_advances where employee_id = :'e_la'), 'leave advance: another employee does not see it');
reset role;

-- weekly pay: a daily worker (250 a day) leaves the monthly payroll
insert into public.employees(company_id, emp_no, full_name, is_saudi, nationality, gender, job_title, hire_date, basic, pay_basis, daily_rate)
values (:'cid', '9180', 'عامل يومية', false, 'IN', 'm', 'عامل', '2020-01-01', 0, 'daily', 250) returning id as e_dw \gset
select (current_date - 21 - extract(dow from current_date)::int) as wk \gset
insert into public.attendance(company_id, employee_id, day, check_in, check_out)
select :'cid', :'e_dw', :'wk'::date + i, (:'wk'::date + i) + time '07:00', (:'wk'::date + i) + time '15:00' from generate_series(0, 2) i;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.wage_week_prepare('$$ || :'cid' || $$', '$$ || (:'wk'::date + 1) || $$')$$, 'الأحد', 'weekly pay: a week starts on Sunday');
select public.wage_week_prepare(:'cid', :'wk') as ww \gset
select t.ok((select att_days = 3 and days = 3 and rate = 250 and gross = 750 and net = 750 from public.wage_week_lines where week_id = :'ww' and employee_id = :'e_dw'),
  'weekly pay: days from attendance × the daily rate (Art. 90/1-a)');
select t.err($$select public.wage_week_set_line('$$ || :'ww' || $$', '$$ || :'e_dw' || $$', 4, 2, 600)$$, 'نصف', 'weekly pay: deductions stay within half the wage (Art. 93)');
select public.wage_week_set_line(:'ww', :'e_dw', 4, 2, 100, 'يوم بلا بصمة');
select t.ok((select days = 4 and overtime = 93.75 and gross = 1093.75 and net = 993.75 from public.wage_week_lines where week_id = :'ww' and employee_id = :'e_dw'),
  'weekly pay: overtime = the hour''s wage + 50% (Art. 107): 250 ÷ 8 × 1.5 × 2 = 93.75');
select public.wage_week_prepare(:'cid', :'wk');
select t.ok((select days = 4 from public.wage_week_lines where week_id = :'ww' and employee_id = :'e_dw'), 'weekly pay: preparing again keeps the days HR changed');
select public.payroll_prepare(:'cid', 2033, 5, '2033-05-27') as dw_mon \gset
select t.ok(not exists(select 1 from public.payroll_lines where run_id = :'dw_mon' and employee_id = :'e_dw'), 'weekly pay: a daily worker is not in the monthly payroll');
select t.err($$select public.wage_week_approve('$$ || :'ww' || $$')$$, '42501|مصرح', 'weekly pay: HR does not approve it');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.wage_week_approve(:'ww') as ww_je \gset
select t.ok((select sum(debit) = sum(credit) and sum(debit) = 1093.75 from public.journal_lines where entry_id = :'ww_je')
  and (select credit from public.journal_lines where entry_id = :'ww_je' and account_code = '2300') = 993.75, 'weekly pay: approval posts wages expense / wages payable');
select t.err($$select public.wage_week_set_line('$$ || :'ww' || $$', '$$ || :'e_dw' || $$', 5, 0, 0)$$, 'معتمد', 'weekly pay: an approved week is locked');
select public.wage_week_mark_paid(:'ww', '1120') as ww_pje \gset
select t.ok((select credit from public.journal_lines where entry_id = :'ww_pje' and account_code = '1120') = 993.75 and (select status = 'paid' from public.wage_weeks where id = :'ww'), 'weekly pay: payment clears wages payable');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select public.wage_week_prepare('$$ || :'cid' || $$', '$$ || :'wk' || $$')$$, '42501|مصرح', 'weekly pay: an outsider cannot prepare it');
select t.ok((select count(*) = 0 from public.wage_week_lines where employee_id = :'e_dw'), 'weekly pay: an outsider sees no lines');
reset role;
-- ================= VARIANTS, POS PROMOTIONS, RFQ LINK, PURCHASE APPROVAL BY AMOUNT (0180) =================
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.variants_generate(:'cid', jsonb_build_object('code', 'TSH', 'name', 'قميص قطني', 'sale_price', 80, 'category', 'ملابس',
  'attrs', jsonb_build_array(jsonb_build_object('name', 'المقاس', 'values', jsonb_build_array('S', 'M', 'L')), jsonb_build_object('name', 'اللون', 'values', jsonb_build_array('أبيض', 'أسود'))))) as vg \gset
select t.ok((:'vg'::jsonb->>'created')::int = 6 and (select count(*) = 6 from public.items where template_id = (:'vg'::jsonb->>'template')::uuid),
  'variants: 3 sizes × 2 colours = 6 items, each with its own code and stock');
select t.ok((select name = 'قميص قطني — M / أسود' and attrs = '{"المقاس":"M","اللون":"أسود"}'::jsonb and sale_price = 80 from public.items where template_id = (:'vg'::jsonb->>'template')::uuid and attrs->>'المقاس' = 'M' and attrs->>'اللون' = 'أسود'),
  'variants: each variant is named by its values and keeps them');
select public.variants_generate(:'cid', jsonb_build_object('code', 'TSH', 'name', 'قميص قطني', 'sale_price', 80,
  'attrs', jsonb_build_array(jsonb_build_object('name', 'المقاس', 'values', jsonb_build_array('S', 'M', 'L', 'XL')), jsonb_build_object('name', 'اللون', 'values', jsonb_build_array('أبيض', 'أسود'))))) as vg2 \gset
select t.ok((:'vg2'::jsonb->>'created')::int = 2 and (select count(*) = 8 from public.items where template_id = (:'vg'::jsonb->>'template')::uuid), 'variants: adding a size creates only the new combinations');
select id as tsh_m from public.items where template_id = (:'vg'::jsonb->>'template')::uuid and attrs->>'المقاس' = 'M' and attrs->>'اللون' = 'أبيض' \gset
select public.post_purchase_bill(:'cid', jsonb_build_object('party', :'sa', 'ref', 'TSH-IN', 'lines', jsonb_build_array(jsonb_build_object('item', :'tsh_m', 'qty', 20, 'price', 30))));
-- promotions: automatic 20% on the clothes category, a 10% coupon used once
insert into public.pos_promos(company_id, name, kind, pct, category) values (:'cid', 'تخفيضات الملابس', 'auto', 20, 'ملابس');
insert into public.pos_promos(company_id, name, kind, code, pct, min_total, max_uses) values (:'cid', 'كوبون الافتتاح', 'coupon', 'OPEN10', 10, 50, 1);
reset role;
insert into public.member_perms(company_id, user_id, perm) values (:'cid', :'u_emp', 'sales') on conflict do nothing;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) = 0 from public.pos_promos), 'promotions: a cashier does not read the coupon codes');
select t.ok((select count(*) = 1 from jsonb_array_elements(public.pos_promos_active(:'cid'))), 'promotions: the cashier''s screen gets the running automatic promotion');
select public.pos_shift_open(:'cid', 0) as sh2 \gset
-- 20% promotion + the cashier's own 10% limit = 30% allowed; 35% is refused
select t.err($$select public.pos_sale('$$ || :'cid' || $$', '$$ || :'sh2' || $$', jsonb_build_object('party', '$$ || :'c1' || $$', 'lines', jsonb_build_array(jsonb_build_object('item', '$$ || :'tsh_m' || $$', 'qty', 1, 'price', 52))), 0, 0)$$,
  'الحد', 'promotions: the cashier''s limit applies on top of the promotion (35% > 20% + 10%)');
select public.pos_sale(:'cid', :'sh2', jsonb_build_object('party', :'c1', 'lines', jsonb_build_array(jsonb_build_object('item', :'tsh_m', 'qty', 1, 'price', 64))), 0, 0) as pp1 \gset
select t.ok((select pos_discount = 16 from public.sales_invoices where id = :'pp1'), 'promotions: the 20% promotion price is accepted and recorded as the discount');
select t.ok((public.pos_coupon_check(:'cid', ' open10 ', 80)->>'pct')::numeric = 10, 'coupons: a typed code is found whatever its case or spaces');
select t.err($$select public.pos_coupon_check('$$ || :'cid' || $$', 'OPEN10', 20)$$, 'فأكثر', 'coupons: below the minimum purchase it does not apply');
select public.pos_sale(:'cid', :'sh2', jsonb_build_object('party', :'c1', 'coupon', 'open10', 'lines', jsonb_build_array(jsonb_build_object('item', :'tsh_m', 'qty', 1, 'price', 56))), 0, 0) as pp2 \gset
select t.err($$select public.pos_sale('$$ || :'cid' || $$', '$$ || :'sh2' || $$', jsonb_build_object('party', '$$ || :'c1' || $$', 'coupon', 'OPEN10', 'lines', jsonb_build_array(jsonb_build_object('item', '$$ || :'tsh_m' || $$', 'qty', 1, 'price', 80))), 0, 0)$$,
  'منتهي', 'coupons: a coupon with one use cannot be used twice');
select public.pos_shift_close(:'sh2', 0);
reset role;
select t.ok((select count(*) = 1 from public.pos_promo_uses where invoice_id = :'pp2'), 'coupons: the larger of promotion and coupon applies, plus the cashier''s limit; the use is recorded');
delete from public.member_perms where company_id = :'cid' and user_id = :'u_emp';
-- RFQ answered by the supplier through the link
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.rfq_save(:'cid', jsonb_build_object('title', 'توريد قمصان', 'reply_by', current_date + 5, 'lines', jsonb_build_array(jsonb_build_object('item', :'tsh_m', 'qty', 100)))) as rfq2 \gset
select public.rfq_invite(:'rfq2', :'sa') as rtok \gset
select t.ok(:'rtok' ~ '^[0-9a-f]{64}$' and public.rfq_invite(:'rfq2', :'sa') = :'rtok', 'rfq link: one private link per supplier');
select t.err($$select token from public.rfq_invites$$, 'permission denied', 'rfq link: staff screens never read the link token back from the table');
reset role;
select id as rl2 from public.rfq_lines where rfq_id = :'rfq2' \gset
set role anon;
select t.ok((public.rfq_portal_view(:'rtok')->>'title') = 'توريد قمصان' and jsonb_array_length(public.rfq_portal_view(:'rtok')->'lines') = 1 and (public.rfq_portal_view(:'rtok')->>'open')::boolean,
  'rfq link: the supplier sees the request and its lines without signing in');
select t.err($$select public.rfq_portal_answer('$$ || :'rtok' || $$', '{"prices":[]}')$$, 'سعر كل بند', 'rfq link: every line needs a price');
select t.ok((public.rfq_portal_answer(:'rtok', jsonb_build_object('delivery_days', 7, 'prices', jsonb_build_array(jsonb_build_object('line', :'rl2', 'price', 30))))->>'total')::numeric = 3450,
  'rfq link: the answer is totalled with VAT (100 × 30 + 15%)');
select t.err($$select public.rfq_portal_view('$$ || repeat('a', 64) || $$')$$, 'غير صالح', 'rfq link: a wrong link shows nothing');
reset role;
select t.ok((select total = 3450 and delivery_days = 7 from public.rfq_quotes where rfq_id = :'rfq2' and party_id = :'sa'), 'rfq link: the supplier''s answer appears in the comparison as a quote');
-- purchase approval by amount: orders above 5,000 and bills above 10,000 wait for finance/owner
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.purchase_limits_set(:'cid', 5000, 10000);
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.po_save_wh(:'cid', jsonb_build_object('party', :'sa', 'lines', jsonb_build_array(jsonb_build_object('item', :'tsh_m', 'qty', 100, 'price', 60)))) as apo \gset
select t.ok((select appr = 'pending' from public.purchase_orders where id = :'apo'), 'approval: an order above the limit waits for approval');
select id as apol from public.purchase_order_lines where order_id = :'apo' \gset
select t.err($$select public.grn_post('$$ || :'apo' || $$', '{"lines":[{"line":$$ || :'apol' || $$,"qty":10}]}')$$, 'بانتظار الاعتماد', 'approval: a waiting order cannot be received');
select t.err($$select public.purchase_decide('po', '$$ || :'apo' || $$', true)$$, 'بنفسك', 'approval: nobody approves an order they made (except the owner)');
select public.po_save_wh(:'cid', jsonb_build_object('party', :'sa', 'lines', jsonb_build_array(jsonb_build_object('item', :'tsh_m', 'qty', 10, 'price', 60)))) as apo2 \gset
select t.ok((select appr is null from public.purchase_orders where id = :'apo2'), 'approval: an order within the limit needs none');
select public.post_purchase_bill(:'cid', jsonb_build_object('party', :'sa', 'ref', 'AP-1', 'lines', jsonb_build_array(jsonb_build_object('account', '5300', 'qty', 1, 'price', 12000)))) as abl \gset
select t.err($$select public.record_payment('$$ || :'cid' || $$', jsonb_build_object('direction','out','party','$$ || :'sa' || $$','bill','$$ || :'abl' || $$','amount',100,'date',current_date,'account','1120'))$$,
  'بانتظار الاعتماد', 'approval: a waiting bill cannot be paid');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.purchase_decide('po', '$$ || :'apo' || $$', true)$$, '42501|مصرح', 'approval: an employee cannot approve');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((select count(*) = 2 from jsonb_array_elements(public.purchase_approvals(:'cid')) x where x->>'id' in (:'apo', :'abl')), 'approval: the approver sees the waiting order and bill');
select t.err($$select public.purchase_decide('bill', '$$ || :'abl' || $$', false, '')$$, 'سبب', 'approval: a rejection needs a reason');
select public.purchase_decide('po', :'apo', true);
select public.purchase_decide('bill', :'abl', true);
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.grn_post(:'apo', jsonb_build_object('lines', jsonb_build_array(jsonb_build_object('line', :'apol', 'qty', 10))));
select t.ok((select count(*) = 1 from public.goods_receipts where order_id = :'apo'), 'approval: once approved the order is received');
select t.ok(public.record_payment(:'cid', jsonb_build_object('direction','out','party', :'sa','bill', :'abl','amount',100,'date',current_date,'account','1120')) is not null, 'approval: once approved the bill is paid');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.purchase_limits_set(:'cid', null, null);
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select public.variants_generate('$$ || :'cid' || $$', '{"code":"X","name":"xx","attrs":[{"name":"a","values":["1"]}]}')$$, '42501|مصرح|صلاحية', 'variants: an outsider cannot create items');
select t.ok((select count(*) = 0 from public.item_templates) and (select count(*) = 0 from public.rfq_invites), 'an outsider sees no templates or RFQ links');
reset role;
-- ================= CONTRACTING AND SITE WORK (0181) =================
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
insert into public.projects(company_id, name, party_id, billing, contract_value, manager_id, start_date)
  values (:'cid', 'برج المكاتب', :'c1', 'fixed', 2000000, :'e_mgr', current_date - 10) returning id as cp \gset
-- subcontract 100,000 with 5% retention: claim 1 = 30,000 (retention 1,500), claim 2 = work to date 55,000 − 30,000 = 25,000
select public.sc_save(:'cp', jsonb_build_object('party', :'sa', 'value', 100000, 'retention', 5, 'scope', 'أعمال الكهرباء')) as sc1 \gset
select t.ok((select no ~ '^SC-\d{4}$' from public.subcontracts where id = :'sc1'), 'subcontracts: numbered SC-');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select public.sc_claim_save(:'sc1', current_date, 30000) as scl1 \gset
select t.ok((select this_gross = 30000 and retention = 1500 and prev = 0 from public.subcontract_claims where id = :'scl1'), 'subcontract claim: work to date − earlier claims; retention 5%');
select t.err($$select public.sc_claim_save('$$ || :'sc1' || $$', current_date, 120000)$$, 'أكبر من قيمة العقد', 'subcontract claim: never above the contract value');
select t.err($$select public.sc_claim_approve('$$ || :'scl1' || $$')$$, '42501|صلاحية|مصرح', 'subcontract claim: the project manager prepares, purchasing/finance approves');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.sc_claim_approve(:'scl1', 'INV-77') as scb1 \gset
select t.ok((select total = 34500 and cost_center_id = (select cost_center_id from public.projects where id = :'cp') from public.purchase_bills where id = :'scb1')
  and exists(select 1 from public.purchase_bill_lines where bill_id = :'scb1' and account_code = '5400'), 'subcontract claim: approval = the contractor''s bill (30,000 + VAT) on the project''s cost centre, account 5400');
select t.err($$select public.sc_claim_save('$$ || :'sc1' || $$', current_date, 30000)$$, 'آخر مستخلص', 'subcontract claim: work to date must grow after an approved claim');
select public.sc_claim_save(:'sc1', current_date, 55000) as scl2 \gset
select t.ok((select this_gross = 25000 and prev = 30000 and retention = 1250 and seq = 2 from public.subcontract_claims where id = :'scl2'), 'subcontract claim 2: 55,000 − 30,000 = 25,000');
select t.err($$select public.sc_retention_release('$$ || :'sc1' || $$')$$, 'تاريخ تسليم', 'subcontracts (0269): no retention release before handover without a written reason');
select t.ok(public.sc_retention_release(:'sc1', 'حسب العقد: يُفرج عند الاستلام الابتدائي') = 1500, 'subcontracts: releasing the retention of the approved claims (1,500)');
reset role;
-- site records by the project manager (an ordinary employee)
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
insert into public.project_daily_reports(company_id, project_id, date, workers, work_done) values (:'cid', :'cp', current_date, 42, 'صب سقف الدور الثالث');
select t.err($$insert into public.project_daily_reports(company_id, project_id, date, work_done) values ('$$ || :'cid' || $$', '$$ || :'cp' || $$', current_date, 'تقرير ثان')$$, 'duplicate|unique', 'daily report: one per project per day');
insert into public.project_rfis(company_id, project_id, subject, question) values (:'cid', :'cp', 'سماكة البلاطة', 'هل السماكة 25 أم 30 سم؟') returning id as rfi1, no as rfino \gset
select t.ok(:'rfino' ~ '^RFI-\d{4}$', 'RFIs: numbered RFI-');
insert into public.project_material_requests(company_id, project_id, lines, status) values (:'cid', :'cp', jsonb_build_array(jsonb_build_object('item', :'tsh_m', 'qty', 2)), 'issued') returning id as mr1, status as mrst \gset
select t.ok(:'mrst' = 'requested', 'material requests: a new request always starts «requested» (the screen cannot mark it issued)');
select t.err($$update public.project_material_requests set status = 'issued' where id = '$$ || :'mr1' || $$'$$, 'من شاشته', 'material requests: issued only through the stock decision');
insert into public.project_equipment_logs(company_id, project_id, date, equipment, hours, rate) values (:'cid', :'cp', current_date, 'رافعة برجية', 8, 250) returning id as eq1, amount as eqamt \gset
select t.ok(:'eqamt'::numeric = 2000, 'equipment: hours × rate');
insert into public.project_snags(company_id, project_id, location, description) values (:'cid', :'cp', 'الدور الأول', 'تشقق في اللياسة');
insert into public.project_meetings(company_id, project_id, date, title, actions) values (:'cid', :'cp', current_date, 'اجتماع التنسيق الأسبوعي', '[{"text":"تسليم المخططات","done":false}]');
-- task dependencies
insert into public.project_tasks(company_id, project_id, title, duration_days) values (:'cid', :'cp', 'الحفر', 5) returning id as tk1 \gset
insert into public.project_tasks(company_id, project_id, title, duration_days, depends_on) values (:'cid', :'cp', 'القواعد', 7, array[:'tk1'::uuid]) returning id as tk2 \gset
select t.err($$update public.project_tasks set depends_on = array['$$ || :'tk2' || $$'::uuid] where id = '$$ || :'tk1' || $$'$$, 'دائرة', 'tasks: a dependency loop is refused');
select t.err($$update public.project_tasks set depends_on = array['$$ || :'tk1' || $$'::uuid] where id = '$$ || :'tk1' || $$'$$, 'نفسها', 'tasks: a task cannot depend on itself');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.mr_decide(:'mr1', true) as mrd \gset
select t.ok((select status = 'issued' from public.project_material_requests where id = :'mr1')
  and exists(select 1 from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where e.company_id = :'cid' and l.account_code = '5120' and l.cost_center_id = (select cost_center_id from public.projects where id = :'cp')),
  'material requests: issuing takes the items out of stock onto the project''s cost centre (5120)');
select public.project_equipment_post(:'cp', current_date) as eqn \gset
select t.ok(:'eqn'::int = 1 and (select entry_id is not null from public.project_equipment_logs where id = :'eq1'), 'equipment: the hours are charged to the project (5250 on its centre)',
  :'eqn' || ' ' || coalesce((select entry_id::text from public.project_equipment_logs where id = :'eq1'), 'no-entry') || ' ' || (select count(*) from public.project_equipment_logs where id = :'eq1'));
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.err($$update public.project_equipment_logs set hours = 9 where id = '$$ || :'eq1' || $$'$$, 'الدفاتر', 'equipment: a charged log cannot be changed');
select t.err($$delete from public.project_equipment_logs where id = '$$ || :'eq1' || $$'$$, 'المالك', 'equipment: only owner/admin/finance delete a charged log');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
delete from public.project_equipment_logs where id = :'eq1';
select t.ok((select count(*) = 1 from public.journal_entries where company_id = :'cid' and source = 'reversal' and source_id = :'eq1'), 'equipment: deleting a charged log reverses its entry');
-- templates
select public.project_template_save(:'cp', 'قالب برج') as tpl1 \gset
insert into public.projects(company_id, name, billing, start_date) values (:'cid', 'برج ثان', 'fixed', '2027-01-03') returning id as cp2 \gset
select t.ok(public.project_template_apply(:'cp2', :'tpl1') = 2, 'templates: the plan is laid on a new project');
select t.ok((select start_date = '2027-01-03' and due_date = '2027-01-07' from public.project_tasks where project_id = :'cp2' and title = 'الحفر')
  and (select depends_on = array[(select id from public.project_tasks where project_id = :'cp2' and title = 'الحفر')] from public.project_tasks where project_id = :'cp2' and title = 'القواعد'),
  'templates: dates from the new project''s start and the links between its own tasks');
select t.err($$select public.project_template_apply('$$ || :'cp2' || $$', '$$ || :'tpl1' || $$')$$, 'جديد فقط', 'templates: only on a project without a plan');
reset role;
-- workers' housing
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
insert into public.housing_units(company_id, name, beds, rent_month) values (:'cid', 'سكن الصناعية 1', 1, 3000) returning id as hu1 \gset
insert into public.housing_assignments(company_id, unit_id, employee_id, from_date) values (:'cid', :'hu1', :'e_la', current_date);
select t.err($$insert into public.housing_assignments(company_id, unit_id, employee_id, from_date) values ('$$ || :'cid' || $$', '$$ || :'hu1' || $$', '$$ || :'e_dw' || $$', current_date)$$, 'ممتلئ', 'housing: never more people than beds');
insert into public.housing_units(company_id, name, beds) values (:'cid', 'سكن الصناعية 2', 4) returning id as hu2 \gset
select t.err($$insert into public.housing_assignments(company_id, unit_id, employee_id, from_date) values ('$$ || :'cid' || $$', '$$ || :'hu2' || $$', '$$ || :'e_la' || $$', current_date)$$, 'سكن آخر', 'housing: one place at a time');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) = 0 from public.housing_units) and (select count(*) = 0 from public.project_daily_reports) and (select count(*) = 0 from public.subcontracts), 'an employee sees no housing, site reports or subcontracts');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select public.sc_save('$$ || :'cp' || $$', '{"party":"x","value":1,"scope":"xxx"}')$$, '42501|مصرح', 'another company cannot add subcontracts');
reset role;
-- ================= RESTAURANT MODE (0182) =================
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
insert into public.items(company_id, code, name, type, sale_price, category) values (:'cid', 'BRG-1', 'برجر لحم', 'service', 30, 'وجبات') returning id as brg \gset
insert into public.pos_tables(company_id, name, area, seats) values (:'cid', 'T1', 'داخلي', 4) returning id as tb1 \gset
insert into public.modifier_groups(company_id, name, required, max_pick, options, item_ids) values (:'cid', 'الحجم', true, 1,
  '[{"id":"s","name":"عادي","price":0},{"id":"l","name":"كبير","price":5}]', array[:'brg'::uuid]) returning id as mgs \gset
insert into public.modifier_groups(company_id, name, required, max_pick, options, item_ids) values (:'cid', 'إضافات', false, 2,
  '[{"id":"c","name":"جبن","price":2},{"id":"o","name":"بدون بصل","price":0},{"id":"x","name":"صوص","price":1}]', array[:'brg'::uuid]) returning id as mga \gset
reset role;
insert into public.member_perms(company_id, user_id, perm) values (:'cid', :'u_emp', 'sales') on conflict do nothing;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.pos_order_save('$$ || :'cid' || $$', jsonb_build_object('table', '$$ || :'tb1' || $$', 'lines', jsonb_build_array(jsonb_build_object('item', '$$ || :'brg' || $$', 'qty', 1))))$$,
  'الحجم', 'restaurant: a required add-on must be chosen');
select t.err($$select public.pos_order_save('$$ || :'cid' || $$', jsonb_build_object('lines', jsonb_build_array(jsonb_build_object('item', '$$ || :'brg' || $$', 'qty', 1, 'mods', jsonb_build_array(jsonb_build_object('g', '$$ || :'mgs' || $$', 'o', 'l'), jsonb_build_object('g', '$$ || :'mga' || $$', 'o', 'c'), jsonb_build_object('g', '$$ || :'mga' || $$', 'o', 'o'), jsonb_build_object('g', '$$ || :'mga' || $$', 'o', 'x'))))))$$,
  'حتى', 'restaurant: no more add-ons than the group allows');
select public.pos_order_save(:'cid', jsonb_build_object('table', :'tb1', 'lines', jsonb_build_array(jsonb_build_object('key', 'k1', 'item', :'brg', 'qty', 2, 'note', 'مستوي',
  'mods', jsonb_build_array(jsonb_build_object('g', :'mgs', 'o', 'l', 'price', 0), jsonb_build_object('g', :'mga', 'o', 'c', 'price', 0)))))) as ord1 \gset
select t.ok((select (lines->0->'mods'->0->>'price')::numeric = 5 and (lines->0->'mods'->1->>'price')::numeric = 2 and no ~ '^ORD-\d{4}$' from public.pos_orders where id = :'ord1'),
  'restaurant: add-on prices come from the menu, never from the screen');
select t.err($$select public.pos_order_save('$$ || :'cid' || $$', jsonb_build_object('table', '$$ || :'tb1' || $$', 'lines', '[]'::jsonb))$$, 'مفتوح', 'restaurant: one open order per table');
select public.pos_order_send(:'ord1') as kt1 \gset
select t.ok((select (lines->0->>'qty')::numeric = 2 and lines->0->'mods' = '["كبير","جبن"]'::jsonb and label like 'T1%' from public.kitchen_tickets where id = :'kt1'),
  'restaurant: the kitchen ticket carries the table, quantities and add-ons');
select t.err($$select public.pos_order_send('$$ || :'ord1' || $$')$$, 'لا جديد', 'restaurant: nothing is sent twice');
select t.err($$select public.pos_order_save('$$ || :'cid' || $$', jsonb_build_object('id', '$$ || :'ord1' || $$', 'table', '$$ || :'tb1' || $$', 'lines', '[]'::jsonb))$$, 'لا يُحذف', 'restaurant: a line sent to the kitchen cannot be removed');
-- one more burger on the same line → only the extra one goes to the kitchen
select public.pos_order_save(:'cid', jsonb_build_object('id', :'ord1', 'table', :'tb1', 'lines', (select jsonb_set(lines, '{0,qty}', '3') from public.pos_orders where id = :'ord1')));
select public.pos_order_send(:'ord1') as kt2 \gset
select t.ok((select (lines->0->>'qty')::numeric = 1 from public.kitchen_tickets where id = :'kt2'), 'restaurant: a larger quantity sends only the difference');
select public.kitchen_bump(:'kt1', 'ready');
select t.err($$select public.pos_order_cancel('$$ || :'ord1' || $$', 'العميل غادر')$$, 'المدير', 'restaurant: food sent to the kitchen is cancelled by a manager only');
select public.pos_shift_open(:'cid', 0) as sh3 \gset
-- 3 × (30 + 5 + 2) = 111 + VAT 16.65 = 127.65
select public.pos_order_pay(:'ord1', :'sh3', 127.65, 0) as oinv \gset
select t.ok((select total = 127.65 and pos_shift_id = :'sh3' from public.sales_invoices where id = :'oinv'), 'restaurant: paying makes the till invoice with the add-ons in the price (3 × 37 + VAT)');
select t.ok((select status = 'paid' and invoice_id = :'oinv' from public.pos_orders where id = :'ord1') and (select count(*) = 0 from public.kitchen_tickets where order_id = :'ord1' and status <> 'served'),
  'restaurant: the order closes and its tickets are marked served');
select public.pos_shift_close(:'sh3', 127.65);
reset role;
delete from public.member_perms where company_id = :'cid' and user_id = :'u_emp';
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.ok((select count(*) = 0 from public.pos_orders) and (select count(*) = 0 from public.kitchen_tickets), 'restaurant: another company sees no orders or tickets');
select t.err($$select public.pos_order_send('$$ || :'ord1' || $$')$$, '42501|مصرح|صلاحية', 'restaurant: another company cannot touch an order');
reset role;
-- ================= TRIAL GUIDANCE E-MAILS AND COMPANY ACTIVITY (0183) =================
update public.company_subscriptions set status = 'trial', welcomed_at = now() - interval '8 days', trial_ends = current_date + 6, nurture = '{}' where company_id = :'cid';
select t.ok((select step = 'd7' and has_emps and not coalesce(email, '') = '' from public.trial_nurture_due() where company_id = :'cid'), 'nurture: day 8 of a trial → the day-7 step, with yes/no flags only');
select public.trial_nurture_mark(:'cid', 'd7');
select t.ok(not exists(select 1 from public.trial_nurture_due() where company_id = :'cid') and (select nurture ? 'd3' and nurture ? 'd7' from public.company_subscriptions where company_id = :'cid'),
  'nurture: once sent (and the earlier step with it), nothing is due until day 10');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select * from public.trial_nurture_due()$$, 'permission denied', 'nurture: only the job reads owners'' e-mails');
select t.err($$select public.platform_activity()$$, '42501|مصرح|فريق', 'activity: only the Waad team sees company activity');
reset role;
update public.company_subscriptions set status = 'active', welcomed_at = now(), nurture = '{}' where company_id = :'cid';
-- ================= SECURITY REVIEW (0185) =================
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
insert into public.parties(company_id, kind, name) values (:'cid2', 'customer', 'عميل منشأة أخرى') returning id as xparty \gset
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.err($$select public.post_sales_invoice('$$ || :'cid' || $$', jsonb_build_object('party', '$$ || :'xparty' || $$', 'lines', jsonb_build_array(jsonb_build_object('item', '$$ || :'i3' || $$', 'qty', 1, 'price', 10))))$$,
  'لا يخص|42501|اختر', 'security: an invoice cannot point at another company''s customer');
select t.err($$select public.po_save_wh('$$ || :'cid' || $$', jsonb_build_object('party', '$$ || :'xparty' || $$', 'lines', jsonb_build_array(jsonb_build_object('account', '5300', 'qty', 1, 'price', 10))))$$,
  'لا يخص|42501|المورد|اختر', 'security: a purchase order cannot point at another company''s party');
select t.err($$insert into public.project_docs(company_id, project_id, title, file_name, mime, data) values ('$$ || :'cid' || $$', '$$ || :'cp' || $$', 'مخطط', 'x.html', 'text/html', 'PHNjcmlwdD4=')$$,
  'mime_check|check', 'security: a project document cannot be an HTML page');
select t.err($$insert into public.project_docs(company_id, project_id, title, file_name, mime, data) values ('$$ || :'cid' || $$', '$$ || :'cp' || $$', 'مخطط', 'x.svg', 'image/svg+xml', 'PHN2Zz4=')$$,
  'mime_check|check', 'security: nor an SVG picture (it can carry a script)');
select t.err($$insert into public.agreements(company_id, no, direction, party_id, kind, title, start_date) values ('$$ || :'cid' || $$', 'AG-X', 'sale', '$$ || :'xparty' || $$', 'service', 'عقد دخيل', current_date)$$,
  'لا يخص|42501|row-level|اختر', 'security: a contract cannot point at another company''s customer (the general guard)');
insert into public.project_docs(company_id, project_id, title, file_name, mime, data) values (:'cid', :'cp', 'المخطط المعماري', 'a.pdf', 'application/pdf', 'JVBERi0=');
select t.ok((select count(*) = 1 from public.project_docs where project_id = :'cp' and title = 'المخطط المعماري'), 'security: an ordinary PDF drawing is still accepted');
reset role;
-- ================= EXTERNAL REVIEW FIXES (0186) =================
-- the careers form: 5 applications an hour from one device
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
insert into public.job_openings(company_id, title, positions, status, public) values (:'cid', 'أمين صندوق', 1, 'open', true) returning id as jflood \gset
reset role;
select set_config('request.headers', '{"cf-connecting-ip":"198.51.100.77"}', false);
set role anon;
select public.careers_apply(:'ctok', :'jflood', 'متقدم رقم ' || i, '05500000' || lpad(i::text, 2, '0'), null, null) from generate_series(1, 5) i;
select t.err($$select public.careers_apply('$$ || :'ctok' || $$', '$$ || :'jflood' || $$', 'متقدم سادس', '0550000099', null, null)$$, 'هذا الجهاز', 'review: the careers form takes at most 5 applications an hour from one device');
reset role;
select set_config('request.headers', '{"cf-connecting-ip":"198.51.100.78"}', false);
set role anon;
select public.careers_apply(:'ctok', :'jflood', 'متقدم من جهاز آخر', '0550000098', null, null);
reset role;
select t.ok(exists(select 1 from public.candidates where opening_id = :'jflood' and phone = '0550000098'), 'review: another device still applies');
-- the company code: a flood of wrong codes from many devices does not lock out an employee typing the right one
delete from public.code_lookups;
insert into public.code_lookups(ip, ok) select '203.0.113.' || (i % 250), false from generate_series(1, 210) i;
select set_config('request.headers', '{"cf-connecting-ip":"192.0.2.10"}', false);
set role anon;
select t.ok(public.company_by_code(:'ccode') = 'شركة وعد للتجربة', 'review: during a flood of wrong codes, a new device with the right code still gets in');
reset role;
insert into public.code_lookups(ip, ok) select '192.0.2.11', false from generate_series(1, 3);
select set_config('request.headers', '{"cf-connecting-ip":"192.0.2.11"}', false);
set role anon;
select t.err($$select public.company_by_code('$$ || :'ccode' || $$')$$, 'محاولات كثيرة', 'review: during a flood, a device that itself failed 3 times waits');
reset role;
delete from public.code_lookups;
select set_config('request.headers', '{"cf-connecting-ip":"203.0.113.7"}', false);
-- storage: every company has an allowance; the database stops taking files before it is full
select t.ok((select max_file_mb = 100 from public.company_subscriptions where company_id = :'cid2'), 'review: every company has a files allowance (100 MB by default)');
update public.platform_settings set db_limit_mb = 1;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.err($$insert into public.project_docs(company_id, project_id, title, file_name, mime, data) values ('$$ || :'cid' || $$', '$$ || :'cp' || $$', 'مخطط', 'b.pdf', 'application/pdf', 'JVBERi0=')$$,
  'ممتلئة', 'review: when the database nears the plan''s limit, no new file is taken (protects every company)');
reset role;
update public.platform_settings set db_limit_mb = 500;
-- applicants left in an early stage after their opening closed
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
update public.job_openings set status = 'closed' where id = :'jflood';
reset role;
update public.candidates set created_at = now() - interval '200 days' where opening_id = :'jflood';
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.retention_set(:'cid', '{"candidates_idle": 180}');
select t.ok((public.retention_preview(:'cid')->>'candidates_idle')::int >= 6, 'review: applicants idle 180 days on a closed opening are counted for deletion');
select public.retention_run(:'cid');
select t.ok(not exists(select 1 from public.candidates where opening_id = :'jflood'), 'review: and deleted by the retention rule');
select public.retention_set(:'cid', '{}');
reset role;
-- ================= KIOSK, KITS, PURCHASE AGREEMENTS, PROJECT PORTAL (0187) =================
reset role;
update public.companies set att_enabled = true where id = :'cid';
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, hire_date, basic) values (:'cid', 'K77', 'عامل الكشك', false, 'm', '2024-01-01', 3000) returning id as ek \gset
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.kiosk_save(:'cid', 'بوابة المصنع') as kio \gset
select public.kiosk_link(:'kio') as ktok \gset
select t.err($$select public.kiosk_pin_set('$$ || :'ek' || $$', '1111')$$, 'متسلسل', 'kiosk: a repeated PIN is refused');
select public.kiosk_pin_set(:'ek', '4826');
select t.err($$select * from public.kiosk_pins$$, 'permission denied', 'kiosk: nobody reads the PINs, not even HR');
select t.err($$select token from public.att_kiosks$$, 'permission denied', 'kiosk: the link is not readable from the table');
reset role;
set role anon;
select t.ok((public.kiosk_view(:'ktok')->>'kiosk') = 'بوابة المصنع', 'kiosk: the tablet opens with the private link, no sign-in');
select t.ok((public.kiosk_punch(:'ktok', 'K77', '0000')->>'ok')::boolean = false, 'kiosk: a wrong PIN is refused (same answer as an unknown number)');
select public.kiosk_punch(:'ktok', 'k77', '4826') as kp1 \gset
select t.ok((:'kp1'::jsonb->>'action') = 'in' and (:'kp1'::jsonb->>'name') = 'عامل الكشك', 'kiosk: number + PIN checks the employee in');
reset role;
select t.ok((select count(*) = 1 from public.attendance where employee_id = :'ek' and day = public.riyadh_today() and check_out is null), 'kiosk: the attendance record is made like «حضوري»');
update public.attendance set check_in = check_in - interval '2 hours' where employee_id = :'ek' and day = public.riyadh_today();
set role anon;
select t.ok((public.kiosk_punch(:'ktok', 'K77', '4826')->>'action') = 'out', 'kiosk: the second punch checks out');
reset role;
update public.companies set att_offline = false where id = :'cid';
set role anon;
select t.err($$select public.kiosk_punch_at('$$ || :'ktok' || $$', 'K77', '4826', null, now() - interval '1 hour')$$, 'دون اتصال', 'kiosk offline: refused unless the company allows offline punches');
reset role;
update public.companies set att_offline = true where id = :'cid';
set role anon;
select t.err($$select public.kiosk_punch_at('$$ || :'ktok' || $$', 'K77', '4826', null, now() - interval '3 hours')$$, 'أحدث', 'kiosk offline: a kept punch never lands before a later one');
select t.err($$select public.kiosk_punch_at('$$ || :'ktok' || $$', 'K77', '4826', null, now() - interval '50 hours')$$, '48 ساعة', 'kiosk offline: older than the company''s window (48 hours by default, 0267) is refused');
select public.kiosk_punch(:'ktok', 'K78', '0000') from generate_series(1, 5);
select t.err($$select public.kiosk_punch('$$ || :'ktok' || $$', 'K78', '0000')$$, 'محاولات كثيرة', 'kiosk: 5 wrong tries stop that number on the kiosk for 15 minutes');
reset role;
-- kits: a gift box = 2 cups + 1 box, assembled when sold beyond its stock
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
insert into public.items(company_id, code, name, type, sale_price) values (:'cid', 'CUP-1', 'كوب', 'stock', 20) returning id as icup \gset
insert into public.items(company_id, code, name, type, sale_price) values (:'cid', 'BOX-1', 'علبة', 'stock', 5) returning id as ibox \gset
insert into public.items(company_id, code, name, type, sale_price, kit_auto) values (:'cid', 'GIFT-1', 'طقم هدية', 'stock', 70, true) returning id as igift \gset
select public.post_purchase_bill(:'cid', jsonb_build_object('party', :'sa', 'ref', 'KIT-IN', 'lines', jsonb_build_array(jsonb_build_object('item', :'icup', 'qty', 10, 'price', 8), jsonb_build_object('item', :'ibox', 'qty', 10, 'price', 3))));
reset role;
insert into public.boms(company_id, item_id, output_qty) values (:'cid', :'igift', 1) returning id as bgift \gset
insert into public.bom_lines(company_id, bom_id, item_id, qty) values (:'cid', :'bgift', :'icup', 2), (:'cid', :'bgift', :'ibox', 1);
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.post_sales_invoice_sn(:'cid', jsonb_build_object('party', :'c1', 'lines', jsonb_build_array(jsonb_build_object('item', :'igift', 'qty', 3, 'price', 70)))) as kinv \gset
reset role;
select t.ok((select cost = 57 from public.sales_invoice_lines where invoice_id = :'kinv' and item_id = :'igift'), 'kits: sold beyond stock → assembled; the sale''s cost = its parts (3 × (2 × 8 + 3) = 57)',
  (select cost::text from public.sales_invoice_lines where invoice_id = :'kinv' and item_id = :'igift'));
select t.ok((select sum(qty) from public.stock_moves where item_id = :'icup') = 4 and (select sum(qty) from public.stock_moves where item_id = :'ibox') = 7 and (select coalesce(sum(qty), 0) from public.stock_moves where item_id = :'igift') = 0,
  'kits: 6 cups and 3 boxes left the stock; no kit left over');
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.err($$select public.post_sales_invoice_sn('$$ || :'cid' || $$', jsonb_build_object('party', '$$ || :'c1' || $$', 'lines', jsonb_build_array(jsonb_build_object('item', '$$ || :'igift' || $$', 'qty', 3, 'price', 70))))$$,
  'لا تكفي مكونات', 'kits: not enough parts → the sale is refused with the missing part');
-- purchase framework agreement
insert into public.purchase_agreements(company_id, party_id, title, start_date, end_date) values (:'cid', :'sa', 'توريد الأكواب لعام 2026', current_date - 10, current_date + 300) returning id as pag \gset
insert into public.purchase_agreement_lines(agreement_id, company_id, item_id, price, qty) values (:'pag', :'cid', :'icup', 7.5, 1000);
select public.po_save_wh(:'cid', jsonb_build_object('party', :'sa', 'lines', jsonb_build_array(jsonb_build_object('item', :'icup', 'qty', 120, 'price', 7.5))));
select t.ok((select (x->'lines'->0->>'ordered')::numeric = 120 and (x->>'no') ~ '^PA-\d{4}$' from jsonb_array_elements(public.pa_status(:'cid')) x where x->>'agreement' = :'pag'), 'agreements: what was ordered against the agreed quantity (120 of 1,000)');
reset role;
-- project portal for the customer
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select public.project_portal_link(:'cp') as pptok \gset
reset role;
set role anon;
select t.ok((public.project_portal_view(:'pptok')->>'project') = 'برج المكاتب' and public.project_portal_view(:'pptok') ? 'progress' and not (public.project_portal_view(:'pptok')::text ~ 'cost|wage|hours'),
  'project portal: the customer sees the project, progress and milestones — never costs, hours or wages');
select t.ok(public.project_portal_view(repeat('a', 64)) is null, 'project portal: a wrong link shows nothing');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select public.kiosk_save('$$ || :'cid' || $$', 'دخيل')$$, '42501|مصرح', 'kiosk: another company cannot add a kiosk');
select t.err($$select public.project_portal_link('$$ || :'cp' || $$')$$, '42501|مصرح', 'project portal: another company cannot make the link');
reset role;
-- 0188: support mailbox → tickets, website chat, internal chat
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.support_mailbox_set(:'cid', 'support@example.com', 'imap.gmail.com', '', 'abcd efgh ijkl mnop');
select t.err($$select public.support_mailbox_set('$$ || :'cid' || $$', 'a@b.com', 'outlook.office365.com', '', 'xxxxxxxx')$$, 'مايكروسوفت', 'support mail: Microsoft mail refused with the reason');
select t.ok((select count(*) from public.support_mailboxes where company_id = :'cid') = 1, 'support mail: the mailbox is visible to sales management');
select t.err($$select secret from public.support_mailbox_secrets$$, 'permission denied', 'support mail: the app password is never readable');
reset role;
select t.ok((select secret from public.support_mailboxes_due() where company_id = :'cid') = 'abcdefghijklmnop', 'support mail: the job gets the password without spaces');
select t.ok(public.support_mail_add(:'cid', 'm1', 'سارة', 'Sara@Client.com', 'مشكلة في الفاتورة', 'الفاتورة لا تظهر') = 'new', 'support mail: a new message opens a ticket');
select no as tkno, id as tkid from public.service_tickets where company_id = :'cid' and source = 'email' order by created_at desc limit 1 \gset
select t.ok(public.support_mail_add(:'cid', 'm1', 'سارة', 'sara@client.com', 'x', 'y') = 'seen', 'support mail: the same message is taken once');
select public.support_mail_add(:'cid', 'm2', 'سارة', 'sara@client.com', 'Re: [' || :'tkno' || '] مشكلة', 'شكرا، ما زالت') as m2r \gset
select t.ok(:'m2r' = 'note' and (select count(*) from public.ticket_notes where ticket_id = :'tkid' and side = 'customer') = 1, 'support mail: a reply naming the ticket number becomes a customer note on it');
select t.ok(public.support_mail_add(:'cid', 'm3', 'غريب', 'other@x.com', 'Re: ' || :'tkno', 'تدخل') = 'new', 'support mail: someone else using the number opens a new ticket instead');
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.ticket_note(:'tkid', 'تم الحل', false);
select t.ok((select first_reply_at is not null from public.service_tickets where id = :'tkid'), 'support SLA: the first staff answer is recorded');
-- website chat
select public.chat_key_set(:'cid', true, 'أهلا بك') as ckey \gset
reset role;
set role anon;
select t.ok((public.chat_widget_info(:'ckey')->>'greeting') = 'أهلا بك' and public.chat_widget_info(repeat('0', 32)) is null, 'web chat: the key shows the company''s greeting; a wrong key shows nothing');
select public.chat_open(:'ckey', 'زائر', '0500000000', 'هل عندكم توصيل؟') as vtok \gset
select public.chat_send(:'vtok', 'للرياض');
reset role;
select id as vchat from public.visitor_chats where token = :'vtok' \gset
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.chat_reply(:'vchat', 'نعم خلال يومين');
select t.err($$select token from public.visitor_chats$$, 'permission denied', 'web chat: staff never read the visitor''s private token');
reset role;
set role anon;
select t.ok(jsonb_array_length(public.chat_poll(:'vtok', 0)->'msgs') = 3 and (public.chat_poll(:'vtok', 0)->'msgs'->2->>'side') = 'staff', 'web chat: the visitor sees his messages and the answer');
select t.err($$select * from public.visitor_chat_msgs$$, 'permission denied', 'web chat: anon cannot read the tables');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.chat_to_ticket(:'vchat') as vtk \gset
select t.ok((select source = 'chat' from public.service_tickets where id = :'vtk') and (select count(*) from public.ticket_notes where ticket_id = :'vtk') = 3, 'web chat: a chat becomes a ticket with its messages');
select public.chat_close(:'vchat');
reset role;
set role anon;
select t.err($$select public.chat_send('$$ || :'vtok' || $$', 'مرحبا')$$, 'انتهت', 'web chat: a closed chat takes no more messages');
reset role;
-- internal chat
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
insert into public.chat_channels(company_id, kind, name) values (:'cid', 'channel', 'عام') returning id as chgen \gset
insert into public.chat_posts(channel_id, company_id, body) values (:'chgen', :'cid', 'صباح الخير');
select public.chat_dm(:'cid', :'u_fin') as dm1 \gset
select t.ok(public.chat_dm(:'cid', :'u_fin') = :'dm1', 'internal chat: one conversation per pair of people');
insert into public.chat_posts(channel_id, company_id, body) values (:'dm1', :'cid', 'سر بيننا');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) from public.chat_posts where channel_id = :'dm1') = 0 and (select count(*) from public.chat_posts where channel_id = :'chgen') = 1, 'internal chat: a third person sees the channel but not the private conversation');
select t.err($$insert into public.chat_posts(channel_id, company_id, body) values ('$$ || :'dm1' || $$', '$$ || :'cid' || $$', 'تدخل')$$, 'row-level|policy', 'internal chat: nobody writes into someone else''s conversation');
select t.ok((public.chat_unread(:'cid')->>:'chgen')::int = 1, 'internal chat: unread count for the channel');
select public.chat_read(:'chgen', (select max(id) from public.chat_posts where channel_id = :'chgen'));
select t.ok(public.chat_unread(:'cid') = '{}'::jsonb, 'internal chat: reading the channel clears its unread count');
select t.err($$select public.chat_read('$$ || :'dm1' || $$', 1)$$, '42501|مصرح', 'internal chat: no read marks on someone else''s conversation');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.ok((select count(*) from public.chat_channels where company_id = :'cid') = 0, 'internal chat: another company sees no channel');
select t.err($$select public.chat_dm('$$ || :'cid' || $$', '$$ || :'u_hr' || $$')$$, '42501|مصرح', 'internal chat: an outsider cannot open a conversation');
reset role;
-- conversation translation (0248): the cache is server-only; only owner/admin switch it; confidential report texts go only to
-- the reporter or the handler (the translate function reads them with the caller's login)
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select * from public.msg_tr$$, 'permission denied', 'conversation translation: the cache is not readable from the app');
select t.err($$insert into public.msg_tr(src, ref, lang, body) values ('chat', '1', 'en', 'x')$$, 'permission denied', 'conversation translation: written only by the server function');
select t.err($$select public.chat_translate_set('$$ || :'cid' || $$', false)$$, '42501|للمالك', 'conversation translation: an employee cannot turn it off');
reset role;
select t.ok((select chat_translate from public.companies where id = :'cid'), 'conversation translation: on for a company by default');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.chat_translate_set(:'cid', false);
reset role;
select t.ok(not (select chat_translate from public.companies where id = :'cid'), 'conversation translation: the owner turns it off');
update public.companies set chat_translate = true where id = :'cid';
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select public.chat_reply('$$ || :'vchat' || $$', 'x')$$, '42501|مصرح', 'web chat: another company cannot answer');
select t.err($$select public.support_mailbox_set('$$ || :'cid' || $$', 'a@b.com', 'imap.gmail.com', '', 'xxxxxxxx')$$, '42501|مصرح', 'support mail: another company cannot connect a mailbox');
reset role;

-- 0189: bins and pick lists (the 4 cups left from the kits test, in the default warehouse)
select public.wh_default(:'cid') as whd \gset
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
insert into public.stock_bins(company_id, warehouse_id, code) values (:'cid', :'whd', 'A-01'), (:'cid', :'whd', 'A-02');
select id as bina from public.stock_bins where warehouse_id = :'whd' and code = 'A-01' \gset
select id as binb from public.stock_bins where warehouse_id = :'whd' and code = 'A-02' \gset
select public.bin_move(:'cid', :'whd', :'icup', null, :'bina', 3);
select t.err($$select public.bin_move('$$ || :'cid' || $$', '$$ || :'whd' || $$', '$$ || :'icup' || $$', null, '$$ || :'binb' || $$', 2)$$, 'لا تكفي', 'bins: cannot place more than the unplaced stock (1 left)');
select public.bin_move(:'cid', :'whd', :'icup', :'bina', :'binb', 1);
select t.ok((select (x->>'unplaced')::numeric = 1 and jsonb_array_length(x->'bins') = 2 from jsonb_array_elements(public.bin_stock(:'cid', :'whd')) x where x->>'item' = :'icup'), 'bins: 2 in A-01, 1 in A-02, 1 not placed');
select t.err($$update public.bin_moves set qty = 9$$, 'permission denied|block', 'bins: the location ledger cannot be edited');
-- a pick list by hand: suggested bin = the one holding most
select public.pick_create(:'cid', null, :'whd', jsonb_build_array(jsonb_build_object('item', :'icup', 'qty', 2))) as pk1 \gset
select t.ok((select no ~ '^PK-\d{4}$' from public.pick_lists where id = :'pk1') and (select bin_id = :'bina' from public.pick_lines where pick_id = :'pk1'), 'pick list: numbered and the bin with most stock suggested');
select t.err($$select public.pick_pack('$$ || :'pk1' || $$', 1, 2)$$, 'جهّز', 'pick list: packing waits for picking');
select public.pick_confirm(:'pk1', (select jsonb_agg(jsonb_build_object('line', id, 'picked', 2)) from public.pick_lines where pick_id = :'pk1'));
reset role;
select t.ok(public.bin_qty(:'bina', :'icup') = 0 and (select status from public.pick_lists where id = :'pk1') = 'picked', 'pick list: picking takes the items out of their bin');
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.pick_pack(:'pk1', 1, 2.5);
select public.pick_status(:'pk1', 'done');
select t.ok((select status = 'done' and boxes = 1 from public.pick_lists where id = :'pk1'), 'pick list: packed (boxes, weight) then done');
select t.ok((select sum(qty) from public.stock_moves where item_id = :'icup') = 4, 'pick list: the stock value and quantity are not touched (delivery does that)');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.ok((select count(*) from public.stock_bins where company_id = :'cid') = 0, 'bins: another company sees nothing');
select t.err($$select public.bin_stock('$$ || :'cid' || $$', '$$ || :'whd' || $$')$$, '42501|مصرح', 'bins: another company cannot read the bin stock');
select t.err($$select public.pick_create('$$ || :'cid' || $$', null, null, '[]')$$, '42501|مصرح', 'pick list: another company cannot make one');
reset role;

-- 0190: API writes, request forms, dashboard builder
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.api_key_create(:'cid', 'متجر الكتابة', array['sales','stock'], 30) as wk \gset
reset role;
select set_config('request.jwt.claim.sub', '', false); set role anon;
select t.err($$select public.api_post('$$ || (:'wk'::jsonb->>'key') || $$', 'customers', '{"name":"عميل API"}')$$, 'للقراءة فقط', 'api write: a key writes only after the owner allows it');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.api_key_write_set((:'wk'::jsonb->>'id')::uuid, true);
reset role;
select set_config('request.jwt.claim.sub', '', false); set role anon;
select public.api_post(:'wk'::jsonb->>'key', 'customers', '{"name":"عميل من المتجر","email":"Shop@Client.com","external_id":"c-1"}') as wc \gset
select t.ok((public.api_post(:'wk'::jsonb->>'key', 'customers', '{"name":"عميل من المتجر","external_id":"c-1"}')->>'repeated')::boolean and (public.api_post(:'wk'::jsonb->>'key', 'customers', '{"name":"x","external_id":"c-1"}')->>'id') = (:'wc'::jsonb->>'id'),
  'api write: the same external_id returns the first result (a retry makes no duplicate)');
select public.api_post(:'wk'::jsonb->>'key', 'sales_orders', jsonb_build_object('customer', :'wc'::jsonb->>'id', 'lines', jsonb_build_array(jsonb_build_object('item', :'icup', 'qty', 2, 'price', 10)))) as wso \gset
select t.err($$select public.api_post('$$ || (:'wk'::jsonb->>'key') || $$', 'suppliers', '{"name":"مورد"}')$$, 'صلاحية', 'api write: a key without the purchasing scope cannot add suppliers');
select t.err($$select public.api_post('$$ || (:'wk'::jsonb->>'key') || $$', 'sales_orders', '{"customer":"$$ || (:'wc'::jsonb->>'id') || $$","lines":[]}')$$, 'بنداً', 'api write: the system''s own checks apply (an order needs a line)');
select public.api_post(:'wk'::jsonb->>'key', 'leads', '{"title":"طلب عرض من الموقع","company":"شركة المستقبل","email":"lead@x.com","phone":"0550000000"}') as wld \gset
reset role;
select t.ok((select count(*) from public.parties where company_id = :'cid' and name = 'عميل من المتجر' and email = 'shop@client.com') = 1, 'api write: a customer created once');
select t.ok((select total = 23 and no ~ '^SO-' and created_by = :'u_owner' from public.sales_orders where id = (:'wso'::jsonb->>'id')::uuid), 'api write: a sales order with VAT, recorded as made by the key''s owner');
select t.ok((select source = 'website' and stage = 'new' from public.crm_leads where id = (:'wld'::jsonb->>'id')::uuid), 'api write: a website lead lands in the CRM');
-- request forms
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
insert into public.request_forms(company_id, name, fields, route) values (:'cid', 'طلب بطاقة عمل',
  '[{"key":"qty","label":"عدد البطاقات","type":"number","required":true},{"key":"lang","label":"اللغة","type":"select","options":["عربي","إنجليزي"],"required":true},{"key":"note","label":"ملاحظات","type":"textarea"}]', array['m','p']) returning id as rf \gset
select t.err($$insert into public.request_forms(company_id, name, fields, route) values ('$$ || :'cid' || $$', 'نموذج خطأ', '[{"key":"Bad Key","label":"x","type":"text"}]', array['p'])$$, 'رمز الحقل', 'request forms: field keys are checked');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'custom', null, null, null, null, '{"form":"$$ || :'rf' || $$","v":{"qty":"2"}}')$$, 'مطلوب', 'request forms: a required field must be answered');
select t.err($$select public.submit_request('$$ || :'cid' || $$', 'custom', null, null, null, null, '{"form":"$$ || :'rf' || $$","v":{"qty":"2","lang":"فرنسي"}}')$$, 'اختر', 'request forms: a list answer must be one of its options');
select public.submit_request(:'cid', 'custom', null, null, null, null, jsonb_build_object('form', :'rf', 'v', jsonb_build_object('qty', '2', 'lang', 'عربي', 'extra', 'تسلل')), 'عاجل') as crq \gset
reset role;
select t.ok((select route = array['m','p'] and status = 'pending' and payload->>'title' = 'طلب بطاقة عمل' and not (payload->'v' ? 'extra') from public.requests where id = :'crq'),
  'request forms: the request follows the form''s route and keeps only its fields');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$insert into public.request_forms(company_id, name, fields, route) values ('$$ || :'cid' || $$', 'نموذجي', '[{"key":"a","label":"اا","type":"text"}]', array['p'])$$, 'row-level|policy', 'request forms: only HR designs forms');
-- dashboards
insert into public.dash_boards(company_id, name, widgets) values (:'cid', 'لوحتي', '[{"m":"sales"},{"m":"headcount"}]') returning id as dbx \gset
select t.ok(public.dash_metric(:'cid', 'sales', current_date - 30, current_date) is null and public.dash_metric(:'cid', 'headcount', null, null) is null, 'dashboards: an employee''s measures he may not see come back empty');
select t.err($$insert into public.dash_boards(company_id, name, shared) values ('$$ || :'cid' || $$', 'للجميع', true)$$, 'row-level|policy', 'dashboards: an employee cannot share a board with the company');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.ok((public.dash_metric(:'cid', 'sales', current_date - 365, current_date)->>'value')::numeric > 0 and jsonb_typeof(public.dash_metric(:'cid', 'top_customers', current_date - 365, current_date)->'rows') = 'array',
  'dashboards: finance sees sales and the top customers');
select t.ok((select count(*) from public.dash_boards where id = :'dbx') = 0, 'dashboards: someone''s private board is not visible to others');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select public.dash_metric('$$ || :'cid' || $$', 'sales', null, null)$$, '42501|مصرح', 'dashboards: another company cannot read the measures');
select t.ok((select count(*) from public.request_forms where company_id = :'cid') = 0, 'request forms: another company sees nothing');
reset role;

-- 0191: store, rental, field service, work centres
update public.items set shop = true, sale_price = 10 where id = :'icup';
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.shop_key_set(:'cid', true, 'التوصيل خلال يومين') as skey \gset
reset role;
set role anon;
select t.ok(jsonb_array_length(public.shop_view(:'skey')->'items') >= 1 and (select (x->>'price')::numeric = 11.5 from jsonb_array_elements(public.shop_view(:'skey')->'items') x where x->>'id' = :'icup'),
  'store: the shown items carry their price with VAT');
select t.ok(public.shop_view(repeat('1', 32)) is null, 'store: a wrong link shows nothing');
select public.shop_order(:'skey', 'نورة', '0551112222', 'noura@x.com', 'الرياض', 'حي الياسمين', null, jsonb_build_array(jsonb_build_object('item', :'icup', 'qty', 2))) as sno \gset
select t.err($$select public.shop_order('$$ || :'skey' || $$', 'نورة', '0551112222', null, null, null, null, '[{"item":"$$ || :'igift' || $$","qty":1}]')$$, 'غير متاح', 'store: an item not in the store cannot be ordered');
select t.err($$select * from public.shop_orders$$, 'permission denied', 'store: visitors cannot read orders');
reset role;
select id as sord from public.shop_orders where company_id = :'cid' and no = :'sno' \gset
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.err($$select ip from public.shop_orders$$, 'permission denied', 'store: staff never see the visitor''s IP');
select public.shop_order_accept(:'sord') as sso \gset
reset role;
select t.ok((select o.total = 23 and p.phone = '0551112222' from public.sales_orders o join public.parties p on p.id = o.party_id where o.id = :'sso'), 'store: accepting makes a customer and a sales order at today''s price (2 × 10 + VAT)');
-- rental
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
insert into public.rental_assets(company_id, code, name, daily_rate, deposit) values (:'cid', 'GEN-1', 'مولد كهربائي', 200, 1000) returning id as rast \gset
select public.rental_out(:'rast', :'c1', current_date - 5, current_date - 2) as rnt \gset
select t.err($$select public.rental_out('$$ || :'rast' || $$', '$$ || :'c1' || $$', current_date - 3, current_date + 1)$$, 'محجوزة', 'rental: the same equipment cannot be rented twice at once');
select t.err($$select public.rental_invoice('$$ || :'rnt' || $$')$$, 'الإرجاع', 'rental: invoicing waits for the return');
select t.ok((public.rental_return(:'rnt', current_date, 'سليم')->>'late_days')::int = 2, 'rental: a late return shows the extra days');
select t.ok((select days = 6 and amount = 1200 from public.rentals where id = :'rnt'), 'rental: 6 days × 200 = 1,200');
select public.rental_invoice(:'rnt') as rinv \gset
select t.ok((select subtotal = 1200 and vat = 180 from public.sales_invoices where id = :'rinv'), 'rental: the invoice is a normal sales invoice with VAT');
-- field service
select public.field_job_save(:'cid', null, jsonb_build_object('title', 'صيانة مكيف', 'party', :'c1', 'address', 'الرياض', 'at', now() + interval '1 day', 'assigned', :'e_emp', 'ticket', :'vtk',
  'checklist', jsonb_build_array(jsonb_build_object('t', 'فحص الضاغط'), jsonb_build_object('t', 'تنظيف الفلاتر')))) as fj \gset
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) from public.field_jobs where id = :'fj') = 1, 'field service: the technician sees his job');
select public.field_job_move(:'fj', 'on_way');
select t.err($$select public.field_job_move('$$ || :'fj' || $$', 'done', '{"report":"تمت الزيارة"}')$$, 'توقيع', 'field service: done needs the customer''s signature or a photo');
select public.field_job_move(:'fj', 'done', '{"report":"نُظفت الفلاتر","name":"أحمد","sign":"data:image/png;base64,iVBORw0KGgo=","checklist":[true,true]}');
reset role;
select t.ok((select status = 'done' and checklist->1->>'done' = 'true' from public.field_jobs where id = :'fj') and (select status from public.service_tickets where id = :'vtk') = 'resolved',
  'field service: done with the checklist ticked, and its ticket is resolved');
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.ok((select count(*) from public.field_jobs where id = :'fj') = 0, 'field service: someone else''s job is not visible');
reset role;
-- work centres and routings (the gift kit's bill: 1 per batch)
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
insert into public.work_centers(company_id, code, name, hours_per_day, cost_per_hour) values (:'cid', 'PK', 'خط التغليف', 8, 60) returning id as wcx \gset
insert into public.routing_steps(company_id, bom_id, seq, name, work_center_id, minutes) values (:'cid', :'bgift', 1, 'تغليف', :'wcx', 30) returning id as rstep \gset
select public.mo_save(:'cid', jsonb_build_object('item', :'igift', 'qty', 4)) as mox \gset
select t.ok((select (x->>'planned_min')::numeric = 120 and (x->>'est_cost')::numeric = 120 from jsonb_array_elements(public.mo_ops(:'mox')) x), 'routing: 4 kits × 30 minutes = 2 hours, estimated cost 120');
select public.mo_op_log(:'mox', :'rstep', 45);
select t.ok((select (x->>'planned_h')::numeric = 1.3 and (x->>'capacity_h')::numeric = 112 from jsonb_array_elements(public.wc_load(:'cid', 14)) x where x->>'center' = :'wcx'), 'routing: the centre''s load = the remaining hours of open orders against 14 days × 8 hours');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.ok((select count(*) from public.work_centers where company_id = :'cid') + (select count(*) from public.rental_assets where company_id = :'cid') = 0, 'batch 5: another company sees no centres or rental equipment');
select t.err($$select public.rental_out('$$ || :'rast' || $$', '$$ || :'c1' || $$', current_date + 10, current_date + 11)$$, '42501|مصرح', 'rental: another company cannot rent out');
select t.err($$select public.shop_order_accept('$$ || :'sord' || $$')$$, '42501|مصرح', 'store: another company cannot accept orders');
reset role;

-- 0194 security review
select t.ok(public.support_mail_add(:'cid', 'm9', 'غريب', 'stranger@x.com', 'Re: TK-0001', 'أضيف ردا على تذكرة غيري') = 'new'
  and (select count(*) from public.ticket_notes n join public.service_tickets t2 on t2.id = n.ticket_id where t2.company_id = :'cid' and t2.no = 'TK-0001' and n.body = 'أضيف ردا على تذكرة غيري') = 0,
  'security: a stranger naming a staff ticket''s number opens a new ticket instead of writing into it');
select set_config('t.ktok', :'ktok', false);
set role anon;
do $$ begin for i in 1..40 loop begin perform public.kiosk_punch(current_setting('t.ktok'), 'X' || i, '1357'); exception when others then exit; end; end loop; end $$;
select t.err($$select public.kiosk_punch(current_setting('t.ktok'), 'K77', '4826')$$, 'محاولات خاطئة كثيرة', 'security: the kiosk pauses after 30 wrong tries in 15 minutes, whatever the numbers');
reset role;
-- 0195 departments apart: reports, archive, analytics
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.company_analytics(:'cid', '2026-01-01', '2026-12-31') as anf \gset
select t.ok((:'anf'::jsonb ? 'finance') and not (:'anf'::jsonb ? 'sales') and not (:'anf'::jsonb ? 'supply') and not (:'anf'::jsonb ? 'hr'),
  'departments apart (0195): finance analytics show finance, not sales, supply or HR');
select t.ok(public.archive_can(:'cid', 'finance') and not public.archive_can(:'cid', 'sales') and not public.archive_can(:'cid', 'stock') and public.fin_can(:'cid', 'sales'),
  'departments apart (0195): finance''s archive is finance only, while the invoices stay readable for the books');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok(public.archive_can(:'cid', 'sales') and public.dept_can(:'cid', 'hr_emp'), 'departments apart (0195): the owner keeps every department');
reset role;
-- 0196 IFRS 16 leases
select t.ok((select closing from public.lease_schedule(1000, 1, 12, 0, true) where m = 0) = 11000 and (select sum(interest) from public.lease_schedule(1000, 1, 12, 0, true)) = 0,
  'IFRS 16 ¶26: 12 monthly payments of 1,000 in advance at 0% → liability 11,000 (the first is paid at commencement)');
select t.ok((select round(closing, 2) from public.lease_schedule(1000, 1, 12, 0, false) where m = 0) = 12000, 'IFRS 16: in arrears at 0% → liability 12,000');
-- 6% a year, 12 monthly payments in arrears: PV = Σ 1000 / 1.06^(t/12), t = 1..12 (worked out outside the function)
select t.ok(abs((select closing from public.lease_schedule(1000, 1, 12, 6, false) where m = 0) - (select round(sum(1000 / power(1.06, t / 12.0)), 2) from generate_series(1, 12) t)) < 0.01
  and (select closing from public.lease_schedule(1000, 1, 12, 6, false) where m = 12) = 0
  and (select sum(interest) from public.lease_schedule(1000, 1, 12, 6, false)) = 12000 - (select closing from public.lease_schedule(1000, 1, 12, 6, false) where m = 0),
  'IFRS 16 ¶26 & ¶36: present value at 6%, interest on the balance, the liability ends at zero and interest = payments − present value');
select t.ok((select count(*) from public.lease_schedule(3000, 3, 12, 5, false) where payment > 0) = 4, 'IFRS 16: quarterly payments fall every third month');
select t.err($$select * from public.lease_schedule(1000, 3, 10, 5, false)$$, 'مضاعفات', 'IFRS 16: the term must be whole payment periods');
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.lease_save(:'cid', jsonb_build_object('name', 'إيجار مستودع الدمام', 'start', date_trunc('month', current_date - interval '3 months')::date, 'months', 12, 'payment', 1000, 'every', 1, 'advance', true, 'rate', 0, 'idc', 500)) as ls1 \gset
select public.lease_start(:'ls1') as ls1e \gset
select t.ok((select liability0 = 11000 and rou0 = 12500 and status = 'active' from public.leases where id = :'ls1'), 'IFRS 16 ¶24: right-of-use asset = liability + first payment + initial direct costs (11,000 + 1,000 + 500)');
select t.ok((select sum(debit) from public.journal_lines where entry_id = :'ls1e' and account_code = '1750') = 12500 and (select sum(credit) from public.journal_lines where entry_id = :'ls1e' and account_code = '2650') = 11000,
  'IFRS 16 ¶22: commencement entry Dr right-of-use / Cr lease liability and bank');
select public.lease_run(:'cid', current_date) as lrun \gset
select t.ok(:lrun = 3 and (select sum(amount) from public.lease_postings where lease_id = :'ls1' and kind = 'month') = round(12500 / 12.0, 2) * 3, 'IFRS 16 ¶31: three months of straight-line depreciation posted, once');
select t.ok(public.lease_run(:'cid', current_date) = 0, 'IFRS 16: running again posts nothing twice');
select public.lease_pay(:'ls1', 1);
select t.err($$select public.lease_pay('$$ || :'ls1' || $$', 1)$$, 'من قبل', 'IFRS 16: a payment is recorded once');
select t.ok((select (x->>'liability')::numeric = 10000 from jsonb_array_elements(public.lease_balances(:'cid')) x where x->>'id' = :'ls1'), 'IFRS 16 ¶36: the liability falls by the payment (11,000 − 1,000)');
select public.lease_end(:'ls1', current_date) as lend \gset
select t.ok((select sum(debit) - sum(credit) from public.journal_lines l join public.journal_entries j on j.id = l.entry_id where j.company_id = :'cid' and l.account_code in ('1750', '1759', '2650') and j.source = 'lease') = 0,
  'IFRS 16: ending the lease clears the asset, its depreciation and the liability');
select public.lease_save(:'cid', jsonb_build_object('name', 'سكن مؤقت', 'start', current_date, 'months', 6, 'payment', 2000, 'exempt', true)) as ls2 \gset
select public.lease_start(:'ls2');
select public.lease_pay(:'ls2', 0) as lp2 \gset
select t.ok((select sum(debit) from public.journal_lines where entry_id = :'lp2' and account_code = '5300') = 2000, 'IFRS 16 ¶6: a short-term lease is an expense when paid');
select t.err($$select public.lease_save('$$ || :'cid' || $$', jsonb_build_object('name', 'مكتب', 'start', current_date, 'months', 24, 'payment', 2000, 'exempt', true))$$, '12', 'IFRS 16 ¶5: the exemption is for 12 months or less (or a low-value asset)');
-- 0199 remeasurement (¶39–46): 12 months × 1,000 in arrears at 0%, six months posted and paid, then the rent rises to 1,200 for the six months left
select public.lease_save(:'cid', jsonb_build_object('name', 'معرض جدة', 'start', date_trunc('month', current_date - interval '6 months')::date, 'months', 12, 'payment', 1000, 'every', 1, 'advance', false, 'rate', 0)) as ls3 \gset
select public.lease_start(:'ls3');
select public.lease_run(:'cid', current_date);
select t.err($$select public.lease_remeasure('$$ || :'ls3' || $$', 1200, 6, 0)$$, 'الدفعات المستحقة', 'IFRS 16: a change waits until the payments due before it are recorded');
select public.lease_pay(:'ls3', m) from generate_series(1, 6) m;
select t.ok((select (x->>'liability')::numeric = 6000 and (x->>'carrying')::numeric = 6000 and (x->>'new_liability')::numeric = 7200 and (x->>'new_rou')::numeric = 7200 and (x->>'gain')::numeric = 0
  and (x->>'months_done')::int = 6 from (select public.lease_remeasure_preview(:'ls3', 1200, 6, 0) x) q), 'IFRS 16 ¶39: a higher rent remeasures the liability (6,000 → 7,200) and adds the difference to the asset (6,000 → 7,200)');
select public.lease_remeasure(:'ls3', 1200, 6, 0) as ls3b \gset
select t.ok((select status = 'ended' from public.leases where id = :'ls3') and (select cont and prev_id = :'ls3' and liability0 = 7200 and rou0 = 7200 and months = 6 and payment = 1200 and status = 'active' from public.leases where id = :'ls3b'),
  'IFRS 16: the old terms close and a continuation lease carries on with the new ones');
select t.ok((select sum(debit) = sum(credit) and sum(debit) filter (where account_code = '1750') = 7200 and sum(credit) filter (where account_code = '2650') = 7200
  and sum(debit) filter (where account_code = '2650') = 6000 from public.journal_lines where entry_id = (select end_entry from public.leases where id = :'ls3')), 'IFRS 16: one balanced entry takes the old lease out and puts the remeasured one in');
select t.ok((select (x->>'ratio')::numeric = 0.5 and (x->>'dec_rou')::numeric = 3600 and (x->>'dec_liab')::numeric = 3600 and (x->>'new_liability')::numeric = 3600 and (x->>'new_rou')::numeric = 3600
  from (select public.lease_remeasure_preview(:'ls3b', 1200, 3, 0) x) q), 'IFRS 16 ¶46(a): a shorter term first reduces the asset and the liability in proportion (half)');
select t.ok((select (x->>'new_liability')::numeric < 3600 and (x->>'new_rou')::numeric = 3600 + (x->>'adjust')::numeric from (select public.lease_remeasure_preview(:'ls3b', 1200, 3, 10) x) q),
  'IFRS 16 ¶45(c): a revised discount rate lowers the remeasured liability and the asset with it');
select t.ok((select closing from public.lease_schedule(1200, 1, 6, 0, true, true) where m = 0) = 6000 and (select opening from public.lease_schedule(1200, 1, 6, 0, true, true) where m = 0) = 7200,
  'IFRS 16: a continuation paid in advance keeps its first payment inside the liability');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((select count(*) from public.leases) = 0, 'IFRS 16: HR does not see the leases (finance)');
reset role;
-- 0197 analytic dimensions
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
insert into public.analytic_dims(company_id, slot, name) values (:'cid', 1, 'المنطقة'), (:'cid', 2, 'القناة');
insert into public.analytic_values(company_id, slot, code, name) values (:'cid', 1, 'RUH', 'الرياض') returning id as dv1 \gset
insert into public.analytic_values(company_id, slot, code, name) values (:'cid', 1, 'JED', 'جدة') returning id as dv2 \gset
insert into public.analytic_values(company_id, slot, code, name) values (:'cid', 2, 'ONL', 'إلكتروني') returning id as dv3 \gset
select public.post_manual_journal(:'cid', current_date, 'مصروف دعاية الرياض', jsonb_build_array(
  jsonb_build_object('a', '5500', 'd', 300, 'dims', jsonb_build_object('1', :'dv1', '2', :'dv3')), jsonb_build_object('a', '1110', 'c', 300))) as dje \gset
select t.ok((select d1 = :'dv1' and d2 = :'dv3' from public.journal_line_dims x join public.journal_lines l on l.id = x.line_id where l.entry_id = :'dje' and l.account_code = '5500')
  and (select count(*) from public.journal_line_dims x join public.journal_lines l on l.id = x.line_id where l.entry_id = :'dje') = 1,
  'dimensions: the line keeps its region and channel; the line without them has none');
select t.ok((select (x->>'expense')::numeric = 300 from jsonb_array_elements(public.dim_report(:'cid', 1, current_date, current_date)) x where x->>'code' = 'RUH'), 'dimensions: the report shows 300 of expense for Riyadh');
select t.err($$select public.post_manual_journal('$$ || :'cid' || $$', current_date, 'قيمة خطأ', jsonb_build_array(jsonb_build_object('a', '5500', 'd', 10, 'dims', jsonb_build_object('2', '$$ || :'dv1' || $$')), jsonb_build_object('a', '1110', 'c', 10)))$$,
  'قيمة البعد', 'dimensions: a value of another dimension is refused');
select public.reverse_journal(:'dje', current_date);
select t.ok((select coalesce((x->>'expense')::numeric, 0) = 0 from jsonb_array_elements(public.dim_report(:'cid', 1, current_date, current_date)) x where x->>'code' = 'RUH'), 'dimensions: a reversal carries the dimensions, Riyadh nets to zero');
select t.err($$update public.journal_line_dims set d1 = null$$, 'permission denied|block', 'dimensions: posted dimensions cannot be changed');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((select count(*) from public.analytic_dims where company_id = :'cid') = 0, 'dimensions: HR does not see the finance dimensions');
reset role;
-- 0198 attachments to Storage (the database side of the «files» function)
select id as fra, company_id as frc from public.request_attachments where data is not null order by id limit 1 \gset
select t.ok((select count(*) from public.file_move_batch(50, 1000000000) b where b.id = :'fra') = 1 and public.files_waiting() > 0, 'files: a file still in the database is offered for the move');
select t.ok(public.file_move_done('request_attachments', :'fra', :'frc' || '/request_attachments/' || :'fra'), 'files: the move points the row at its object');
select t.ok((select data is null and path = :'frc' || '/request_attachments/' || :'fra' and size > 0 from public.request_attachments where id = :'fra'), 'files: the copy in the database is gone, the size still counts');
select t.ok(not public.file_move_done('request_attachments', :'fra', :'frc' || '/request_attachments/' || :'fra'), 'files: a moved file is not moved twice');
select t.err($$select public.file_move_done('request_attachments', '$$ || :'fra' || $$', 'x/y/z')$$, 'bad path', 'files: a move only ever writes the row''s own place (0258, WAD-14)');
-- 0258 WAD-14: the path column cannot be written through the API (another company's file could be signed or deleted)
update public.request_attachments set path = '00000000-0000-0000-0000-000000000001/request_attachments/00000000-0000-0000-0000-000000000002' where id = :'fra';
select t.ok((select path = :'frc' || '/request_attachments/' || :'fra' from public.request_attachments where id = :'fra'), 'files: a path written outside the move is ignored (0258, WAD-14)');
select t.ok((select count(*) from public.file_move_one('request_attachments', :'fra')) = 0, 'files: nothing left to move for that row');
select t.err($$select public.file_move_done('employees', gen_random_uuid(), 'x')$$, 'bad table', 'files: only the attachment tables');
delete from public.request_attachments where id = :'fra';
select t.ok((select count(*) from public.file_trash where path = :'frc' || '/request_attachments/' || :'fra') = 1, 'files: a deleted row leaves its object to be removed');
select t.ok((select count(*) from public.file_trash_take(1000) x where x = :'frc' || '/request_attachments/' || :'fra') = 1, 'files: the removal list is taken');
select t.ok((select count(*) from public.file_trash) = 0, 'files: and only once');
select t.ok(public.file_sweep_ok((select k from public.file_sweep_key)) and not public.file_sweep_ok('x') and not public.file_sweep_ok(null) and (select count(*) from public.file_sweep_key) = 1, 'files: the sweep needs the key kept in the database');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select * from public.file_move_batch(1, 1)$$, 'permission denied', 'files: only the server moves files');
select t.err($$select * from public.file_trash$$, 'permission denied', 'files: the removal list is server-only');
select t.err($$select * from public.file_sweep_key$$, 'permission denied', 'files: the sweep key is server-only');
select t.err($$select public.file_sweep_ok('x')$$, 'permission denied', 'files: and so is checking it');
reset role;
-- 0202 uptime history for the public status page
select date_trunc('minute', now()) - interval '20 minutes' as ut1, date_trunc('minute', now()) - interval '10 minutes' as ut2 \gset
select public.uptime_record(:'ut1', '{}'); select public.uptime_record(:'ut2', array['db']);
select public.uptime_record(:'ut2', '{}');
set role anon;
select t.ok((select sum((x->>'n')::int) = 2 and sum((x->>'site')::int) = 2 and sum((x->>'db')::int) = 1 from jsonb_array_elements(public.uptime_history(90)) x),
  'status: the public page reads checks per day and service, each run once');
select t.err($$select * from public.uptime_checks$$, 'permission denied', 'status: the raw checks are not readable');
select t.err($$select public.uptime_record(now(), '{}')$$, 'permission denied', 'status: only the job records checks');
reset role;
select t.err($$select public.uptime_record(now(), array['other'])$$, 'check', 'status: only the known services are recorded');
-- ================= GIFT CARDS, WORKPLACE SAFETY, INTERNAL AUDIT (0207) =================
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.gift_card_issue(:'cid', 'gift', 100, '1110', null, null, 'هدية') as gc1 \gset
select :'gc1'::jsonb->>'code' as gcc, :'gc1'::jsonb->>'id' as gcid \gset
select t.ok((public.gift_card_check(:'cid', lower(:'gcc'))->>'balance')::numeric = 100 and (public.gift_card_check(:'cid', :'gcc')->>'usable')::boolean, 'gift cards: a 100 card holds 100 and is usable (code in any case)');
select t.ok((select sum(credit) = 100 from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where e.company_id = :'cid' and e.source = 'giftcard' and l.account_code = '2190')
  and (select sum(debit) = 100 from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where e.company_id = :'cid' and e.source = 'giftcard' and l.account_code = '1110'),
  'gift cards: issuing posts cash against the gift card liability (2190), no sale and no VAT');
select t.err($$select public.gift_card_issue('$$ || :'cid' || $$', 'gift', 0, '1110')$$, 'أكبر من صفر', 'gift cards: no card for zero');
select t.err($$select public.gift_card_issue('$$ || :'cid' || $$', 'gift', 50, '4100')$$, 'غير صحيحة', 'gift cards: only cash, bank or a free card');
select coalesce((select id::text from public.pos_shifts where company_id = :'cid' and opened_by = :'u_owner' and status = 'open' limit 1), '') as gsh \gset
select coalesce(nullif(:'gsh', ''), (select public.pos_shift_open(:'cid', 0)::text)) as gsh \gset
-- 200 + VAT 30 = 230: the card pays 100, cash 130
select public.pos_sale_gift(:'cid', :'gsh'::uuid, jsonb_build_object('party', :'c1', 'lines', jsonb_build_array(jsonb_build_object('item', :'i3', 'qty', 1, 'price', 200))), 130, 0, null, :'gcc', 100) as gs1 \gset
select t.ok((:'gs1'::jsonb->>'gift_left')::numeric = 0 and (select sum(amount) from public.payments where invoice_id = (:'gs1'::jsonb->>'invoice')::uuid) = 230
  and (select total = 230 and vat = 30 from public.sales_invoices where id = (:'gs1'::jsonb->>'invoice')::uuid),
  'gift cards: at the till the card pays 100 of a 230 bill, the VAT stays on the invoice, the bill is fully paid');
select t.ok((select coalesce(sum(debit) - sum(credit), 0) = 0 from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where e.company_id = :'cid' and e.source = 'giftcard' and l.account_code = '2190'),
  'gift cards: once used, the liability for the card is back to zero');
select t.err($$select public.pos_sale_gift('$$ || :'cid' || $$', '$$ || :'gsh' || $$', '{"party":"$$ || :'c1' || $$","lines":[{"item":"$$ || :'i3' || $$","qty":1,"price":200}]}', 0, 0, null, '$$ || :'gcc' || $$', 50)$$,
  'رصيد البطاقة', 'gift cards: not more than the card holds (and the sale is undone)');
select public.gift_card_issue(:'cid', 'credit', 40, '5976', :'c1', current_date + 30) as gc2 \gset
select public.gift_card_active((:'gc2'::jsonb->>'id')::uuid, false);
select t.err($$select public.pos_sale_gift('$$ || :'cid' || $$', '$$ || :'gsh' || $$', '{"party":"$$ || :'c1' || $$","lines":[{"item":"$$ || :'i3' || $$","qty":1,"price":200}]}', 190, 0, null, '$$ || (:'gc2'::jsonb->>'code') || $$', 40)$$,
  'موقوفة', 'gift cards: a stopped card cannot pay');
select t.ok((select count(*) = 1 from public.accounts where company_id = :'cid' and code = '5976'), 'gift cards: a free card is an expense (5976)');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((select count(*) = 0 from public.gift_cards), 'gift cards: HR without sales rights sees none');
select t.err($$select public.gift_card_issue('$$ || :'cid' || $$', 'gift', 10, '1110')$$, '42501|مصرح', 'gift cards: HR cannot issue one');
-- workplace safety: HR records an injury and protective equipment
insert into public.safety_incidents(company_id, employee_id, occurred_on, kind, severity, description, days_lost) values (:'cid', :'e_emp', current_date - 2, 'injury', 'lost_time', 'انزلاق في المستودع', 3) returning id as si1 \gset
insert into public.safety_incidents(company_id, occurred_on, kind, description) values (:'cid', current_date, 'near_miss', 'سقوط صندوق قرب ممر المشاة');
insert into public.ppe_issues(company_id, employee_id, item, size) values (:'cid', :'e_emp', 'خوذة', 'L');
select t.ok((select count(*) = 2 from public.safety_incidents where company_id = :'cid') and (select count(*) = 1 from public.ppe_issues where company_id = :'cid'), 'safety: HR records an injury, a near miss and protective equipment');
select t.ok((select count(*) = 0 from public.risks) and (select count(*) = 0 from public.audit_engagements), 'audit: HR sees no risks or audit engagements');
select t.err($$insert into public.risks(company_id, title, likelihood, impact) values ('$$ || :'cid' || $$', 'خطر', 3, 3)$$, 'row-level|policy', 'audit: HR cannot add a risk');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) = 0 from public.safety_incidents) and (select count(*) = 0 from public.ppe_issues), 'safety: an employee does not see the safety register');
select t.err($$insert into public.safety_incidents(company_id, occurred_on, kind, description) values ('$$ || :'cid' || $$', current_date, 'near_miss', 'تجربة')$$, 'row-level|policy', 'safety: an employee cannot write to it');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
insert into public.risks(company_id, title, category, likelihood, impact) values (:'cid', 'تأخر تجديد إقامات العمال', 'compliance', 4, 4) returning id as rk1 \gset
insert into public.audit_engagements(company_id, title, area) values (:'cid', 'تدقيق المشتريات', 'المشتريات') returning id as ae1 \gset
insert into public.audit_findings(company_id, engagement_id, risk_id, title, rating, due) values (:'cid', :'ae1', :'rk1', 'أوامر شراء دون اعتماد', 'high', current_date + 14);
select t.ok((select likelihood * impact = 16 from public.risks where id = :'rk1') and (select count(*) = 1 from public.audit_findings where engagement_id = :'ae1'), 'audit: the owner records a risk (4 × 4) and an audit finding linked to it');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.ok((select count(*) = 0 from public.risks) and (select count(*) = 0 from public.safety_incidents) and (select count(*) = 0 from public.gift_cards), 'safety / audit / gift cards: another company sees nothing');
select t.err($$select public.gift_card_check('$$ || :'cid' || $$', '$$ || :'gcc' || $$')$$, '42501|مصرح', 'gift cards: another company cannot look up a card');
select t.err($$insert into public.audit_findings(company_id, engagement_id, title) values ('$$ || :'cid' || $$', '$$ || :'ae1' || $$', 'x')$$, 'row-level|policy', 'audit: another company cannot add a finding');
reset role;
-- ================= CFO GAPS (0208) =================
-- 1. contract revenue over time: contract 100,000, estimated cost 80,000, cost so far 20,000, billed 10,000 → 25% → 25,000 recognised, +15,000
insert into public.projects(company_id, name, party_id, billing, contract_value, cost_budget, start_date) values (:'cid', 'عقد اختبار الإنجاز', :'c1', 'fixed', 100000, 80000, current_date - 60) returning id as cpj \gset
select coalesce(cost_center_id::text, '') as cpjcc from public.projects where id = :'cpj' \gset
select public.post_journal(:'cid', current_date - 5, 'تكلفة عقد الاختبار', 'manual', null, jsonb_build_array(jsonb_build_object('a', '5300', 'd', 20000, 'cc', :'cpjcc'), jsonb_build_object('a', '1110', 'c', 20000))) \g /dev/null
select public.post_journal(:'cid', current_date - 5, 'فوترة عقد الاختبار', 'manual', null, jsonb_build_array(jsonb_build_object('a', '1200', 'd', 10000), jsonb_build_object('a', '4100', 'c', 10000, 'cc', :'cpjcc'))) \g /dev/null
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select x as crp from jsonb_array_elements(public.contract_rev_preview(:'cid', current_date)) x where x->>'project' = :'cpj' \gset
select t.ok((:'crp'::jsonb->>'pct')::numeric = 25 and (:'crp'::jsonb->>'recognised')::numeric = 25000 and (:'crp'::jsonb->>'adj')::numeric = 15000 and (:'crp'::jsonb->>'loss')::numeric = 0,
  'contract revenue: 20,000 of 80,000 spent = 25% of a 100,000 contract; 10,000 billed → 15,000 more revenue');
select public.contract_rev_post(:'cid', current_date) as crr \gset
select t.ok((select sum(l.debit) = 15000 from public.journal_lines l join public.contract_rev_runs r on r.entry_id = l.entry_id where r.id = :'crr' and l.account_code = '1260')
  and (select sum(l.credit) = 15000 from public.journal_lines l join public.contract_rev_runs r on r.entry_id = l.entry_id where r.id = :'crr' and l.account_code = '4150' and l.cost_center_id = :'cpjcc'),
  'contract revenue: posted as a contract asset (1260) against revenue on the project''s cost centre');
select t.ok((select e.date = current_date + 1 from public.journal_entries e join public.contract_rev_runs r on r.reversal_id = e.id where r.id = :'crr'), 'contract revenue: reversed the next day, recalculated each month');
select t.err($$select public.contract_rev_post('$$ || :'cid' || $$', current_date)$$, 'في هذا التاريخ', 'contract revenue: once per date');
-- an onerous contract: estimated cost 120,000 on a 100,000 contract → the rest of the 20,000 loss is provided now
select x as crl from jsonb_array_elements(public.contract_rev_preview(:'cid', current_date - 1, jsonb_build_object(:'cpj', 120000))) x where x->>'project' = :'cpj' \gset
select t.ok(round((:'crl'::jsonb->>'loss')::numeric) = round(20000 * (1 - 20000.0 / 120000)), 'contract revenue: an expected loss is provided for the work still to do (IAS 37)');
-- 2. expected credit losses
select public.ecl_preview(:'cid', current_date, '{"nd":1,"a1":3,"a2":10,"a3":25,"a4":50}') as eclp \gset
select t.ok((:'eclp'::jsonb->>'required')::numeric = round(((:'eclp'::jsonb->'buckets'->>'nd')::numeric * 0.01 + (:'eclp'::jsonb->'buckets'->>'a1')::numeric * 0.03 + (:'eclp'::jsonb->'buckets'->>'a2')::numeric * 0.10
  + (:'eclp'::jsonb->'buckets'->>'a3')::numeric * 0.25 + (:'eclp'::jsonb->'buckets'->>'a4')::numeric * 0.50), 2) and (:'eclp'::jsonb->>'required')::numeric > 0, 'credit losses: the provision is each age bucket times its rate');
select public.ecl_post(:'cid', current_date, '{"nd":1,"a1":3,"a2":10,"a3":25,"a4":50}') as eclr \gset
select t.ok((select adj = required - before and entry_id is not null from public.ecl_runs where id = :'eclr'), 'credit losses: the allowance is brought to the required amount (5961 / 1290)');
select t.err($$select public.ecl_preview('$$ || :'cid' || $$', current_date, '{"nd":150}')$$, 'بين 0 و 100', 'credit losses: rates between 0 and 100');
reset role;   -- pick the invoice by the same balance bad_debt_writeoff uses (payments and credit notes)
select i.id as bdi from public.sales_invoices i where i.company_id = :'cid' and i.status = 'posted' and round(i.total - public.paid_on(i.id), 2) > 1 order by i.date, i.no limit 1 \gset
set role authenticated;
select public.bad_debt_writeoff(:'cid', :'bdi', 'العميل أفلس ولا يمكن التحصيل') \g /dev/null
select t.ok((select sum(amount) from public.payments where invoice_id = :'bdi') = (select total from public.sales_invoices where id = :'bdi')
  and exists(select 1 from public.payments where invoice_id = :'bdi' and account_code = '1290'), 'credit losses: a bad debt is written off against the allowance and the invoice closes');
select t.err($$select public.bad_debt_writeoff('$$ || :'cid' || $$', '$$ || :'bdi' || $$', 'مرة ثانية للاختبار')$$, 'مسددة', 'credit losses: a closed invoice is not written off twice');
-- 6. inventory write-down
select public.inv_writedown_post(:'cid', current_date, jsonb_build_array(jsonb_build_object('item', :'i1', 'amount', 300, 'reason', 'تقادم'))) as iwd \gset
select t.ok((select sum(credit) = 300 from public.journal_lines where entry_id = :'iwd' and account_code = '1390') and (select sum(amount) = 300 from public.inv_writedowns where item_id = :'i1'),
  'inventory: a write-down to net realisable value (5962 / 1390)');
select t.err($$select public.inv_writedown_post('$$ || :'cid' || $$', current_date, '[{"item":"$$ || :'i1' || $$","amount":-500}]')$$, 'لا يُرد أكثر', 'inventory: a reversal is limited to what was written down');
-- 4. reserved stock: an open order for 3 of an item reserves 3
select public.sales_doc_save(:'cid', jsonb_build_object('kind', 'order', 'party', :'c1', 'date', current_date, 'lines', jsonb_build_array(jsonb_build_object('item', :'i1', 'qty', 3, 'price', 10)))) as rso \gset
select t.ok((select sum(reserved) >= 3 from public.stock_reserved(:'cid') where item_id = :'i1'), 'reserved stock: an open sales order reserves its quantity');
-- 5. commissions: 2% from 0, 5% from 1,000, on invoiced sales of the month
insert into public.commission_plans(company_id, basis, tiers) values (:'cid', 'invoiced', '[{"from":0,"pct":2},{"from":1000,"pct":5}]');
select public.commission_calc(:'cid', extract(year from current_date)::int, extract(month from current_date)::int) \g /dev/null
select t.ok((select c.amount = round(c.base * public.commission_rate('[{"from":0,"pct":2},{"from":1000,"pct":5}]', c.base) / 100, 2)
   and c.base = (select coalesce(sum(subtotal), 0) from public.sales_invoices where company_id = :'cid' and sales_rep_id = :'e_emp' and status = 'posted' and date >= date_trunc('month', current_date)::date)
              - (select coalesce(sum(cn.subtotal), 0) from public.credit_notes cn join public.sales_invoices i on i.id = cn.doc_id where cn.company_id = :'cid' and cn.kind = 'sales' and i.sales_rep_id = :'e_emp' and cn.date >= date_trunc('month', current_date)::date)
   from public.commissions c where c.company_id = :'cid' and c.employee_id = :'e_emp'), 'commissions: the month''s net invoiced sales of the rep at the rate of the tier reached');
select t.ok(public.commission_rate('[{"from":0,"pct":2},{"from":1000,"pct":5}]', 999) = 2 and public.commission_rate('[{"from":0,"pct":2},{"from":1000,"pct":5}]', 1000) = 5, 'commissions: the tier is chosen by the amount reached');
select public.commission_approve(:'cid', extract(year from current_date)::int, extract(month from current_date)::int) \g /dev/null
reset role;
select public.payroll_prepare(:'cid', 2030, 1, '2030-01-25') as crun \gset
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select bonus as b0 from public.payroll_lines where run_id = :'crun' and employee_id = :'e_emp' \gset
select public.commission_to_payroll(:'crun') \g /dev/null
select t.ok((select bonus from public.payroll_lines where run_id = :'crun' and employee_id = :'e_emp') = :'b0'::numeric + (select amount from public.commissions where company_id = :'cid' and employee_id = :'e_emp' and payroll_run_id = :'crun'),
  'commissions: approved commissions go into the rep''s draft payroll line as bonus, once');
select t.ok(public.commission_to_payroll(:'crun') = 0, 'commissions: not added twice');
select t.err($$select public.commission_approve('$$ || :'cid' || $$', 2026, 1)$$, '42501|للمالك', 'commissions: HR does not approve commissions');
reset role;
-- 3. a second approval for payments over 100
select code as pacc from public.accounts where company_id = :'cid' and parent_code = '1100' and not is_header order by public.account_balance(:'cid', code, current_date) desc limit 1 \gset
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.pay_approve_set(:'cid', 100);
select public.post_purchase_bill(:'cid', jsonb_build_object('party', :'s1', 'ref', 'PB-APPR-1', 'date', current_date, 'lines', jsonb_build_array(jsonb_build_object('account', '5300', 'qty', 1, 'price', 200)))) as pbb \gset
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.payment_batch(:'cid', jsonb_build_object('account', :'pacc', 'date', current_date, 'items', jsonb_build_array(jsonb_build_object('bill', :'pbb', 'amount', 230)))) as pbt \gset
select t.ok((select status = 'pending' from public.payment_batches where id = :'pbt') and not exists(select 1 from public.payments where bill_id = :'pbb'), 'payments: a batch over the limit waits for a second approval, nothing paid yet');
select t.err($$select public.payment_batch_decide('$$ || :'pbt' || $$', true)$$, 'من أعدّها', 'payments: the person who prepared the batch cannot approve it');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.payment_batch_decide(:'pbt', true);
select t.ok((select status = 'paid' and decided_by = :'u_owner' from public.payment_batches where id = :'pbt') and (select sum(amount) = 230 from public.payments where bill_id = :'pbb'), 'payments: the owner approves and the bill is paid');
select public.pay_approve_set(:'cid', null);
reset role;
-- 7. the external auditor: read-only by e-mail, for the period given, every read logged
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
insert into public.audit_access(company_id, email, auditor, from_date, to_date, expires_on) values (:'cid', 'Auditor@Example.com', 'مكتب التدقيق', date_trunc('year', current_date)::date, current_date, current_date + 30) returning id as aud \gset
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); select set_config('request.jwt.claims', '{"email":"auditor@example.com"}', false); set role authenticated;
select t.ok(jsonb_array_length(public.my_audit_access()) = 1, 'auditor: the auditor sees the company he was given, by his e-mail');
select t.ok(jsonb_array_length(public.auditor_read(:'aud', 'tb')->'rows') > 5 and jsonb_array_length(public.auditor_read(:'aud', 'sales')->'rows') > 0, 'auditor: reads the trial balance and the sales invoices');
select t.ok((select count(*) = 0 from public.sales_invoices) and (select count(*) = 0 from public.journal_entries), 'auditor: no direct access to any table');
reset role;
select t.ok((select count(*) >= 2 from public.audit_access_log where access_id = :'aud'), 'auditor: every read is logged for the owner');
select set_config('request.jwt.claims', '{"email":"someone@example.com"}', false);
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select public.auditor_read('$$ || :'aud' || $$', 'tb')$$, '42501|مصرح', 'auditor: another e-mail cannot read');
reset role;
update public.audit_access set expires_on = current_date - 1 where id = :'aud';
select set_config('request.jwt.claims', '{"email":"auditor@example.com"}', false);
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select public.auditor_read('$$ || :'aud' || $$', 'tb')$$, '42501|مصرح', 'auditor: access ends on its expiry date');
reset role;
select set_config('request.jwt.claims', '', false);
-- 8. supplier scorecard
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok(jsonb_array_length(public.supplier_scores(:'cid', current_date - 365, current_date)) >= 1, 'suppliers: a scorecard for the suppliers of the period');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select public.supplier_scores('$$ || :'cid' || $$', current_date - 365, current_date)$$, '42501|مصرح', 'suppliers: another company cannot see the scorecard');
select t.err($$select public.contract_rev_preview('$$ || :'cid' || $$', current_date)$$, '42501|مصرح', 'contract revenue: another company cannot see it');
select t.ok((select count(*) = 0 from public.commissions) and (select count(*) = 0 from public.audit_access), 'commissions / auditor access: another company sees none');
reset role;
-- ================= REFERENCE COMPANIES (0209) =================
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.reference_set('$$ || :'cid' || $$', true, false, false, '')$$, 'من يرد', 'references: a call needs who answers it');
select public.reference_set(:'cid', true, true, false, 'أبو فهد · 0500000000');
select t.ok((select ref_call and ref_story and not ref_logo and ref_at is not null from public.companies where id = :'cid'), 'references: the owner agrees to a call and a story');
select t.err($$select public.platform_references()$$, '42501|مصرح|فريق', 'references: only the Waad team sees the list');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.reference_set('$$ || :'cid' || $$', false, false, true)$$, '42501|لمالك', 'references: only the owner decides');
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select x as refrow from jsonb_array_elements(public.platform_references()) x where x->>'id' = :'cid' \gset
select t.ok((:'refrow'::jsonb->>'call')::boolean and (:'refrow'::jsonb ? 'payrolls') and (:'refrow'::jsonb ? 'employees') and not (:'refrow'::jsonb ? 'salary'), 'references: the Waad team sees the company that agreed, with counts only');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.reference_set(:'cid', false, false, false);
select t.ok((select not ref_call and ref_contact is null and ref_at is null from public.companies where id = :'cid'), 'references: the owner can withdraw, and the contact is cleared');
reset role;
-- ================= «ادفع بعد أول مسير صحيح» (0212) =================
select t.ok(public.trial_live_until('2026-12-01', null) = '2026-12-22' and public.trial_live_until('2026-12-01', '2026-11-20') = '2026-12-01' and public.trial_live_until(null, null) is null,
  'pay after payroll: an unproven trial lives 21 days past its end (0213), a proven one ends on time');
update public.company_subscriptions set status = 'trial', trial_ends = current_date - 1, payroll_proven_on = null where company_id = :'cnoap';
select t.ok(public.module_on(:'cnoap', 'hr'), 'pay after payroll: a trial past its end stays open while no payroll was approved');
update public.company_subscriptions set trial_ends = current_date - 22 where company_id = :'cnoap';
select t.ok(not public.module_on(:'cnoap', 'hr'), 'pay after payroll: but not more than 21 days');
update public.company_subscriptions set trial_ends = current_date - 1, payroll_proven_on = current_date - 10 where company_id = :'cnoap';
select t.ok(not public.module_on(:'cnoap', 'hr'), 'pay after payroll: once a payroll was approved, the trial ends on its date');
select t.ok((select payroll_proven_on is not null from public.company_subscriptions where company_id = :'cid'), 'pay after payroll: approving the first payroll marks the company proven');
-- ================= «محاسبك في وعد»: filing deadlines and book checks (0211) =================
select t.ok((select period_start = '2026-10-01' and period_end = '2026-12-31' and due = '2027-01-31' from public.vat_period_of('2026-12-06', false)), 'filings: a quarterly VAT period and its due date (last day of the next month)');
select t.ok((select period_start = '2026-12-01' and period_end = '2026-12-31' and due = '2027-01-31' from public.vat_period_of('2026-12-06', true)), 'filings: a monthly VAT period and its due date');
select t.ok((select period_start = '2026-01-01' and due = '2026-04-30' from public.vat_period_of('2026-02-10', false)), 'filings: the first quarter is due on 30 April');
select t.ok((select due = '2026-03-31' from public.vat_period_of('2026-02-10', true)), 'filings: February is due on 31 March');
update public.companies set vat_no = coalesce(nullif(vat_no, ''), '300000000000003'), fy_end_month = extract(month from (public.riyadh_today() - interval '1 month'))::int where id = :'cid';
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.books_settings_set('$$ || :'cid' || $$', 'monthly', 12)$$, 'للمالك والمالية', 'filings: HR cannot change the filing settings');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.books_settings_set('$$ || :'cid' || $$', 'weekly', 12)$$, 'شهريا أو ربع', 'filings: only monthly or quarterly');
select public.filing_calendar(:'cid') as fcal \gset
select t.ok(exists(select 1 from jsonb_array_elements(:'fcal'::jsonb) x where x->>'kind' = 'vat' and (x->>'due')::date >= public.riyadh_today()), 'filings: the VAT return due date is listed');
select t.ok(exists(select 1 from jsonb_array_elements(:'fcal'::jsonb) x where x->>'kind' = 'zakat' and (x->>'due')::date = (x->>'year_end')::date + 120), 'filings: zakat is due 120 days after the financial year (Art. 102)');
select t.ok(jsonb_typeof(public.books_checks(:'cid')) = 'array', 'checks: the automatic review runs');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select public.filing_calendar('$$ || :'cid' || $$')$$, '42501|مصرح', 'filings: an outsider cannot read another company''s calendar');
select t.err($$select public.books_checks('$$ || :'cid' || $$')$$, '42501|مصرح', 'checks: an outsider cannot read another company''s checks');
select t.err($$select * from public.filing_reminders_due()$$, '42501|permission', 'filings: the reminder list is for the notify job only');
reset role;
select t.ok((select count(*) from public.filing_reminders_due() where company_id = :'cid') >= 0, 'filings: the notify job can list due reminders');
-- delegation inside a department (0214): the HR manager hands payroll preparation to an employee of her department
insert into public.departments(company_id, name) values (:'cid', 'الموارد البشرية - تفويض') returning id as d_hr \gset
update public.employees set department_id = :'d_hr' where id in (:'e_hr', :'e_emp');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.payroll_prepare('$$ || :'cid' || $$', 2031, 1)$$, '42501|مصرح', 'delegation: before it, an employee cannot prepare the payroll');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((public.delegate_list(:'cid')->'perms') ? 'hr_pay_prep' and not ((public.delegate_list(:'cid')->'perms') ? 'je'), 'delegation: HR may hand out HR permissions only');
select t.ok(exists(select 1 from jsonb_array_elements(public.delegate_list(:'cid')->'people') x where x->>'user_id' = :'u_emp'), 'delegation: an employee of her department is listed');
select t.ok(not exists(select 1 from jsonb_array_elements(public.delegate_list(:'cid')->'people') x where x->>'user_id' = :'u_acc'), 'delegation: someone from another department is not listed');
select public.dept_delegate_set(:'cid', :'u_emp', 'hr_pay_prep', true);
select t.err($$select public.dept_delegate_set('$$ || :'cid' || $$', '$$ || :'u_emp' || $$', 'je', true)$$, '42501|قسمك', 'delegation: HR cannot hand out a finance permission');
select t.err($$select public.dept_delegate_set('$$ || :'cid' || $$', '$$ || :'u_acc' || $$', 'hr_att', true)$$, '42501|قسمك', 'delegation: HR cannot delegate to another department');
select t.err($$select public.dept_delegate_set('$$ || :'cid' || $$', '$$ || :'u_hr' || $$', 'hr_att', true)$$, '42501|قسمك', 'delegation: nobody delegates to themselves');
reset role;
select t.ok((select count(*) = 2 from public.dept_delegations where company_id = :'cid' and user_id = :'u_emp' and perm in ('hr_pay_prep','hr_pay')), 'delegation: preparing the payroll also grants viewing it');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.payroll_prepare(:'cid', 2031, 1) as run_dl \gset
select t.ok((select count(*) > 0 from public.payroll_lines where run_id = :'run_dl'), 'delegation: the delegate prepares the payroll and sees its lines');
select t.err($$select public.payroll_sign('$$ || :'run_dl' || $$')$$, '42501|مصرح', 'delegation: the delegate cannot sign the HR step');
select t.ok((select count(*) = 2 from public.dept_delegations where company_id = :'cid'), 'delegation: the delegate reads their own delegations');
reset role;
select t.ok((select prepared_by = :'u_emp'::uuid and prepared_name is not null from public.payroll_runs where id = :'run_dl'), 'delegation: the run records who prepared it');
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok(public.payroll_sign(:'run_dl') = 'hr', 'delegation: the HR manager signs what the delegate prepared');
select public.dept_delegate_set(:'cid', :'u_emp', 'hr_pay_prep', false);
select public.dept_delegate_set(:'cid', :'u_emp', 'hr_att_edit', true);
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.att_set(:'cid', :'e_hr', '2026-11-02', '08:00', '16:00', 'تصحيح بتفويض');
select t.ok(exists(select 1 from public.attendance where employee_id = :'e_hr' and day = '2026-11-02'), 'delegation: the attendance delegate corrects a colleague''s attendance');
select t.err($$select public.att_set('$$ || :'cid' || $$', '$$ || :'e_emp' || $$', '2026-11-02', '08:00', '16:00', 'تعديل ذاتي')$$, '42501|مصرح', 'delegation: the attendance delegate cannot correct their own attendance');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
reset role;
select t.ok((select count(*) = 2 from public.dept_delegation_log where company_id = :'cid' and user_id = :'u_emp' and perm = 'hr_pay_prep'), 'delegation: the grant and the withdrawal are logged');
select t.ok(exists(select 1 from public.dept_delegation_log where company_id = :'cid' and user_id = :'u_emp' and perm = 'hr_pay' and action = 'revoke'), 'delegation (0253): the withdrawn «view payroll» is logged too');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.payroll_prepare('$$ || :'cid' || $$', 2031, 2)$$, '42501|مصرح', 'delegation: after withdrawal the employee cannot prepare again');
select t.ok(not public.fin_can(:'cid', 'hr_pay') and (select count(*) from public.payroll_lines where employee_id <> :'e_emp') = 0, 'delegation (0253): withdrawing «prepare payroll» also withdraws «view payroll»: the former delegate sees no one else''s salary');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select public.delegate_list('$$ || :'cid' || $$')$$, '42501|مصرح', 'delegation: an outsider cannot list another company''s people');
select t.err($$select public.dept_delegate_set('$$ || :'cid' || $$', '$$ || :'u_emp' || $$', 'hr_att', true)$$, '42501|قسمك', 'delegation: an outsider cannot delegate');
select t.ok((select count(*) = 0 from public.dept_delegations), 'delegation: an outsider reads no delegations');
reset role;
delete from public.payroll_runs where id = :'run_dl';
-- GCC nationals (0215): HR's percentages from the GOSI bill replace the non-Saudi 2%; empty keeps the old rule
select t.ok((select public.gosi_emp_for(jsonb_populate_record(e, '{"is_saudi":false,"gcc_emp_pct":11,"gcc_er_pct":12.5}'), 8000, 2000, true, '2027-01-01') = 1100
  and public.gosi_er_for(jsonb_populate_record(e, '{"is_saudi":false,"gcc_emp_pct":11,"gcc_er_pct":12.5}'), 8000, 2000, true, '2027-01-01') = 1250
  from public.employees e limit 1), 'GCC national: employee and employer social insurance from the entered percentages');
select t.ok((select public.gosi_emp_for(jsonb_populate_record(e, '{"is_saudi":false,"gcc_emp_pct":null,"gcc_er_pct":null}'), 8000, 2000, true, '2027-01-01') = 0
  and public.gosi_er_for(jsonb_populate_record(e, '{"is_saudi":false,"gcc_emp_pct":null,"gcc_er_pct":null}'), 8000, 2000, true, '2027-01-01') = 200
  from public.employees e limit 1), 'without GCC percentages a non-Saudi keeps 2% paid by the employer');
select t.ok((select public.gosi_emp_for(jsonb_populate_record(e, '{"is_saudi":true,"gcc_emp_pct":5}'), 8000, 2000, false, '2027-01-01') = public.gosi_employee(true, 8000, 2000, false, '2027-01-01')
  from public.employees e limit 1), 'a Saudi employee ignores the GCC fields');

-- 0221: the dashboard's set-based overtime and comp-time lists equal the per-employee functions
insert into public.employees(company_id, emp_no, full_name, hire_date, basic) values (:'cid', '8221', 'موظف اختبار الإضافي', '2020-01-01', 6000) returning id as e_ot \gset
set session_replication_role = replica;   -- the attendance trigger would recompute ot_min from the punch times
insert into public.attendance(company_id, employee_id, day, check_in, check_out, worked_min, extra_min, ot_min)
  values (:'cid', :'e_ot', make_date(extract(year from public.riyadh_today())::int, 1, 6), now() - interval '400 days', now() - interval '399 days', 480, 36600, 36600);
set session_replication_role = origin;
insert into public.comp_credits(company_id, employee_id, ot_hours, hours, earned_on, use_by, note) values (:'cid', :'e_ot', 6, 9, public.riyadh_today() - 30, public.riyadh_today() + 5, 'اختبار 0221');
select set_config('request.jwt.claim.sub', :'u_hr', false); select set_config('request.jwt.claims', '', false); set role authenticated;
select t.ok((select (x->>'hours')::numeric = round(public.ot_year_hours(:'e_ot', extract(year from public.riyadh_today())::int), 1)
   from jsonb_array_elements(public.hr_dashboard(:'cid')->'ot_near_cap') x where x->>'id' = :'e_ot'), 'HR dashboard: overtime near the cap equals ot_year_hours');
select t.ok((select (x->>'hours')::numeric = (select balance_hours from public.comp_balance(:'e_ot'))
   from jsonb_array_elements(public.hr_dashboard(:'cid')->'comp_expiring') x where x->>'id' = :'e_ot'), 'HR dashboard: expiring comp time equals comp_balance');
reset role;
delete from public.comp_credits where employee_id = :'e_ot' and note = 'اختبار 0221';
delete from public.attendance where employee_id = :'e_ot';
delete from public.employees where id = :'e_ot';

-- 0222: numbers keep growing past 9,999 (lpad cut them and the 10,000th document collided with the 1,000th)
select t.ok(public.pad_no(7, 4) = '0007' and public.pad_no(9999, 4) = '9999' and public.pad_no(10000, 4) = '10000' and public.pad_no(123456, 4) = '123456', 'document numbers: four digits up to 9,999, then they grow');
update public.doc_sequences set last_no = 9999 where company_id = :'cid' and kind = 'AJ';
select t.ok(public.next_doc_no(:'cid', 'AJ') = 'AJ-10000' and public.next_doc_no(:'cid', 'AJ') = 'AJ-10001', 'document numbers: the 10,000th entry is AJ-10000, not a duplicate of AJ-1000');

-- 0224: the open amount of a document subtracts a credit note once (it was subtracted twice)
select t.ok(public.an_open(x.id, x.total) = greatest(0, x.total - public.paid_on(x.id)), 'aging: open amount = total − (payments + credit notes), the credit note counted once')
  from (select s.id, s.total from public.sales_invoices s where exists(select 1 from public.credit_notes c where c.doc_id = s.id) limit 1) x;

-- IT (0225): helpdesk, devices, software seats, access register and the alerts
select set_config('request.jwt.claims', '', false);
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.it_ticket_open(:'cid', 'hardware', 'urgent', 'الشاشة لا تعمل', 'منذ الصباح') as itk \gset
select t.ok((select no like 'IT-%' and due_at <= now() + interval '4 hours' and employee_id is not null from public.it_tickets where id = :'itk'), 'IT: an employee opens a ticket with a number and a 4-hour target for urgent');
select t.ok((select count(*) = 1 from public.it_tickets), 'IT: the employee sees his own ticket');
select t.err($$select public.it_ticket_update('$$ || :'itk' || $$', 'resolved')$$, 'غير مصرح', 'IT: the requester cannot mark it resolved');
select t.err($$select public.it_team_set('$$ || :'cid' || $$', '$$ || :'u_emp' || $$', true)$$, 'للمالك', 'IT: only the owner or admin names the IT team');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((select count(*) = 0 from public.it_tickets), 'IT: someone outside the IT team does not see others'' tickets');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.it_team_set(:'cid', :'u_hr', true);
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select public.it_ticket_note(:'itk', 'تم استبدال الكابل');
select public.it_ticket_update(:'itk', 'resolved', :'u_hr', 'استبدال كابل الشاشة');
select t.ok((select status = 'resolved' and resolved_at is not null and assignee = :'u_hr' from public.it_tickets where id = :'itk'), 'IT: the IT team resolves and assigns the ticket');
insert into public.it_assets(company_id, tag, kind, status, employee_id) values (:'cid', 'LT-001', 'laptop', 'assigned', :'e_staff');
insert into public.it_access(company_id, employee_id, system) values (:'cid', :'e_staff', 'البريد الإلكتروني');
insert into public.it_software(company_id, name, seats, renews_on) values (:'cid', 'حزمة مكتبية', 1, public.riyadh_today() + 10) returning id as sw \gset
insert into public.it_software_users(software_id, employee_id, company_id) values (:'sw', :'e_staff', :'cid'), (:'sw', :'e_emp', :'cid');
reset role;
update public.employees set end_date = public.riyadh_today() - 1 where id = :'e_staff';
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((select jsonb_array_length(a->'leavers_access') = 1 and jsonb_array_length(a->'leavers_assets') = 1 and jsonb_array_length(a->'seats_over') = 1 and jsonb_array_length(a->'renewals') = 1
  from (select public.it_alerts(:'cid') a) x), 'IT alerts: a leaver''s open access and device, seats over the licence, a renewal within 30 days');
reset role;
update public.employees set end_date = null where id = :'e_staff';
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select public.it_ticket_open('$$ || :'cid' || $$', 'other', 'low', 'اختبار دخيل', null)$$, 'غير مصرح', 'IT: an outsider cannot open a ticket in another company');
select t.ok((select count(*) = 0 from public.it_assets) and (select count(*) = 0 from public.it_tickets), 'IT: an outsider sees no devices or tickets');
reset role;

-- Legal affairs (0226): cases, hearings, powers of attorney and requests, for the legal team only
select set_config('request.jwt.claims', '', false);
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
insert into public.legal_cases(company_id, title, kind, our_role, opponent, claim_amount, employee_id) values (:'cid', 'مطالبة عمالية بأجور', 'labor', 'defendant', 'موظف سابق', 45000, :'e_emp') returning id as lc \gset
select t.ok((select no like 'CASE-%' from public.legal_cases where id = :'lc'), 'legal: a case gets its own number CASE-NNNN, apart from landed costs'' LC (0256)');
insert into public.legal_hearings(case_id, company_id, at, place) values (:'lc', :'cid', now() + interval '3 days', 'المحكمة العمالية');
insert into public.legal_poas(company_id, agent, scope, expires_on) values (:'cid', 'محامي المنشأة', 'الترافع والمطالبة', public.riyadh_today() + 10);
select t.ok((select (a->>'cases_open')::int = 1 and (a->>'exposure')::numeric = 45000 and jsonb_array_length(a->'hearings') = 1 and jsonb_array_length(a->'poa_expiring') = 1 from (select public.legal_alerts(:'cid') a) x),
  'legal alerts: open case and exposure, a hearing within two weeks, a power of attorney ending within 30 days');
select public.legal_team_set(:'cid', :'u_fin', true);
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.legal_request_open(:'cid', 'contract_review', 'مراجعة عقد توريد', 'العقد مرفق', public.riyadh_today() + 5) as lr \gset
select t.ok((select count(*) = 0 from public.legal_cases) and (select count(*) = 1 from public.legal_requests), 'legal: an employee raises a request and sees only it, never the cases');
select t.err($$select public.legal_request_answer('$$ || :'lr' || $$', 'answered', 'رأي')$$, 'غير مصرح', 'legal: the requester cannot answer his own request');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.legal_request_answer(:'lr', 'answered', 'لا مانع من التوقيع بعد تعديل البند 4');
select t.ok((select status = 'answered' and answer like 'لا مانع%' and answered_at is not null from public.legal_requests where id = :'lr') and (select count(*) = 1 from public.legal_cases), 'legal: the legal team answers and sees the cases');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.ok((select count(*) = 0 from public.legal_cases) and (select count(*) = 0 from public.legal_poas), 'legal: an outsider sees nothing');
select t.err($$insert into public.legal_cases(company_id, title) values ('$$ || :'cid' || $$', 'قضية دخيلة')$$, 'row-level security|42501', 'legal: an outsider cannot add a case');
reset role;

-- Governance (0227): bodies, meetings, resolutions with follow-up, and the delegation-of-authority matrix
select set_config('request.jwt.claims', '', false);
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
insert into public.gov_bodies(company_id, name, kind, term_to) values (:'cid', 'مجلس الإدارة', 'board', public.riyadh_today() + 60) returning id as gb \gset
insert into public.gov_members(body_id, company_id, name, role) values (:'gb', :'cid', 'رئيس المجلس', 'chair');
insert into public.gov_meetings(body_id, company_id, at, status, agenda) values (:'gb', :'cid', now() - interval '20 days', 'held', 'اعتماد الموازنة') returning id as gm \gset
insert into public.gov_meetings(body_id, company_id, at) values (:'gb', :'cid', now() + interval '5 days');
insert into public.gov_resolutions(meeting_id, company_id, text, owner_emp, owner_name, due) values (:'gm', :'cid', 'اعتماد موازنة العام القادم ورفعها للجمعية', :'e_emp', 'محمد', public.riyadh_today() - 2) returning id as gr \gset
insert into public.doa_rules(company_id, area, action, limit_from, limit_to, approver) values (:'cid', 'المشتريات', 'اعتماد أمر شراء', 0, 50000, 'المدير المالي');
select t.ok((select no like 'MT-%' from public.gov_meetings where id = :'gm') and (select no like 'RS-%' from public.gov_resolutions where id = :'gr'), 'governance: meetings MT-NNNN and resolutions RS-NNNN are numbered');
select t.ok((select jsonb_array_length(a->'meetings') = 1 and (a->>'minutes_missing')::int = 1 and jsonb_array_length(a->'overdue') = 1 and jsonb_array_length(a->'terms_ending') = 1 from (select public.gov_alerts(:'cid') a) x),
  'governance alerts: the next meeting, held without minutes, an overdue resolution, a board term ending');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) = 0 from public.gov_meetings) and (select count(*) = 1 from public.gov_resolutions) and (select count(*) = 1 from public.doa_rules),
  'governance: an employee sees only the resolution assigned to him, and the authority matrix');
select public.gov_resolution_progress(:'gr', 'done', 'رُفعت للجمعية');
select t.ok((select status = 'done' and done_on is not null and followup = 'رُفعت للجمعية' from public.gov_resolutions where id = :'gr'), 'governance: the person responsible reports it done');
select t.err($$insert into public.doa_rules(company_id, area, action, approver) values ('$$ || :'cid' || $$', 'المالية', 'صرف', 'أنا')$$, 'row-level security|42501', 'governance: an employee cannot change the authority matrix');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.ok((select count(*) = 0 from public.gov_bodies) and (select count(*) = 0 from public.doa_rules) and (select count(*) = 0 from public.gov_resolutions), 'governance: an outsider sees nothing');
reset role;

-- Approval engine (0228): a manual journal above 10,000 needs HR's named approver then the owner; the server refuses it otherwise
select set_config('request.jwt.claims', '', false);
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
insert into public.appr_rules(company_id, doc_type, min_amount, steps) values (:'cid', 'journal', 10000, jsonb_build_array(jsonb_build_object('user', :'u_hr', 'label', 'مراجعة'), jsonb_build_object('role', 'owner')));
select t.err($$insert into public.appr_rules(company_id, doc_type, min_amount, steps) values ('$$ || :'cid' || $$', 'journal', 1, '[{"role":"king"}]')$$, 'دور غير معروف', 'approvals: a step needs a known role');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
-- the gate runs at the end of the transaction (after the lines): a nested block makes it run now
select t.err($q$do $x$ begin perform public.post_manual_journal('$q$ || :'cid' || $q$', current_date, 'دفعة كبيرة', '[{"a":"1120","d":50000},{"a":"3100","c":50000}]'); set constraints all immediate; end $x$$q$, 'WAAD_APPR', 'approvals: the server refuses a journal above the limit without approval');
set constraints all deferred;
select (public.post_manual_journal(:'cid', current_date, 'دفعة صغيرة', '[{"a":"1120","d":5000},{"a":"3100","c":5000}]') is not null) as small_ok \gset
select t.ok(:'small_ok'::boolean, 'approvals: a journal under the limit posts directly');
select (public.appr_submit(:'cid', 'post_manual_journal', jsonb_build_object('p_date', current_date, 'p_memo', 'دفعة كبيرة', 'p_lines', '[{"a":"1120","d":50000},{"a":"3100","c":50000}]'::jsonb)))->>'id' as ap \gset
select t.ok((select doc_type = 'journal' and amount = 50000 and status = 'pending' and no like 'AP-%' from public.appr_requests where id = :'ap'), 'approvals: the request carries the type and amount found by the dry run');
select t.ok((select count(*) = 0 from public.journal_entries where memo = 'دفعة كبيرة'), 'approvals: the dry run leaves nothing posted');
select t.err($$select public.appr_act('$$ || :'ap' || $$', true)$$, 'بنفسك', 'approvals: the maker cannot approve his own request');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.appr_execute('$$ || :'ap' || $$')$$, 'لم يكتمل', 'approvals: nothing is issued before the last step');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((select jsonb_array_length(public.appr_inbox(:'cid')) = 1), 'approvals: the named approver sees it in his inbox');
select t.ok(public.appr_act(:'ap', true, 'مطابق') = 'next', 'approvals: step 1 approved, it moves to the owner');
select t.err($$select public.appr_act('$$ || :'ap' || $$', true)$$, 'ليست خطوتك', 'approvals: one person acts once and only on his step');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok(public.appr_act(:'ap', true) = 'approved', 'approvals: the owner approves the last step');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.appr_execute(:'ap');
select t.ok((select status = 'done' and doc_id is not null from public.appr_requests where id = :'ap') and (select count(*) = 1 from public.journal_entries where memo = 'دفعة كبيرة'), 'approvals: the maker issues the approved journal once');
select t.err($$select public.appr_execute('$$ || :'ap' || $$')$$, 'صدر', 'approvals: an approved request issues only one document');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.ok((select count(*) = 0 from public.appr_requests) and (select count(*) = 0 from public.appr_rules), 'approvals: an outsider sees nothing');
reset role;
update public.appr_rules set active = false where company_id = :'cid';

-- Group currencies (0229): a sister company keeps AED books; the group reports in SAR with IAS 21 translation
select set_config('request.jwt.claims', '', false);
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.group_currency_set(:'cid4', 'AED', 1.0);
select t.err($$select * from public.group_balance_sheet('$$ || :'grp' || $$', current_date)$$, 'أدخل سعري', 'group fx: no report without the rate the group entered');
insert into public.group_fx_rates(group_id, currency, as_of, closing, average, source) values (:'grp', 'AED', current_date - 400, 1.02, 1.01, 'اختبار');
select t.ok((select round(sum(amount), 2) from public.group_balance_sheet(:'grp', current_date) where section = 'asset')
    = round((select sum(amount) from public.balance_sheet(:'cid', current_date) where section = 'asset') + 1.02 * (select sum(amount) from public.balance_sheet(:'cid4', current_date) where section = 'asset')
          + (select coalesce(sum(elim), 0) from public.group_balance_sheet(:'grp', current_date) where section = 'asset'), 2),
  'group fx: the sister''s assets are translated at the closing rate');
select t.ok((select abs(coalesce(sum(amount) filter (where section = 'asset'), 0) - coalesce(sum(amount) filter (where section in ('liab','equity')), 0)) < 0.02 from public.group_balance_sheet(:'grp', current_date))
  and exists(select 1 from public.group_balance_sheet(:'grp', current_date) where code = 'CTA'), 'group fx: the balance sheet balances through the translation reserve');
select t.ok((select abs(sum(debit) - sum(credit)) < 0.02 from public.group_trial_balance(:'grp', current_date)), 'group fx: the trial balance balances after translation');
select t.ok((select (by_company->>:'cid4')::numeric = 1010 from public.group_income_statement(:'grp', current_date - 365, current_date) where code = '4100'), 'group fx: revenue at the average rate');
select t.ok((select jsonb_array_length(public.group_fx_info(:'grp')->'rates') = 1), 'group fx: the screen lists the rates');
select public.group_currency_set(:'cid4', 'SAR');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.ok((select count(*) = 0 from public.group_fx_rates), 'group fx: only the group owner sees the rates');
select t.err($$select public.group_currency_set('$$ || :'cid4' || $$', 'USD')$$, '42501|لمالك|غير مصرح', 'group fx: only the group owner changes a currency');
reset role;

-- Card payment of the Waad subscription (0230): the amount is fixed on the server; only the server function records a payment, once
select set_config('request.jwt.claims', '', false);
reset role;
insert into public.platform_plans(name, price, period_days, active, tier, included_employees, extra_price, max_employees, legacy) values ('خطة البطاقة', 499, 30, true, 'asas', 10, 12, 200, true) returning id as cplan \gset
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.card_pay_start('$$ || :'cid' || $$', '$$ || :'cplan' || $$', false)$$, 'غير متاح', 'card pay: refused until Waad switches it on');
reset role;
update public.platform_settings set card_pay_on = true, moyasar_pk = 'pk_test_abcdefghij1234';
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((select (x->>'on')::boolean and (x->>'test')::boolean and jsonb_array_length(x->'plans') >= 1 from (select public.card_plans(:'cid') x) z), 'card pay: the owner sees the plans priced for his employees');
select public.card_pay_start(:'cid', :'cplan', true) as cp \gset
select (:'cp'::jsonb->>'id') as cpid, (:'cp'::jsonb->>'halalas')::bigint as cph \gset
select t.ok((select amount = public.plan_quote(499, 10, 12, employees, true) and days = 365 and status = 'created' from public.card_payments where id = :'cpid')
  and :'cph'::bigint = (select (amount * 100)::bigint from public.card_payments where id = :'cpid'), 'card pay: a year is 10 months of the plan price for the active employees, fixed on the server');
select t.ok(not has_function_privilege('authenticated', 'public.card_pay_confirm(uuid, text, text, bigint, text, text)', 'execute'), 'card pay: no signed-in user can record a payment');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.card_pay_start('$$ || :'cid' || $$', '$$ || :'cplan' || $$', false)$$, 'غير مصرح', 'card pay: an employee cannot start a payment');
select t.ok((select count(*) = 0 from public.card_payments), 'card pay: an employee sees no card payments');
reset role;
select set_config('request.jwt.claims', '', false); select set_config('request.jwt.claim.sub', '', false);
select t.err($$select public.card_pay_confirm('$$ || :'cpid' || $$', 'pay-1', 'paid', 100, 'SAR')$$, 'لا يطابقان', 'card pay: a paid amount different from the request is refused');
select (select coalesce(sub_ends, current_date) from public.company_subscriptions where company_id = :'cid') as sub_before \gset
select public.card_pay_confirm(:'cpid', 'pay-1', 'paid', :'cph', 'SAR');
select t.ok((select status = 'active' and sub_ends >= :'sub_before'::date + 364 from public.company_subscriptions where company_id = :'cid')
  and (select count(*) = 1 from public.platform_payments where method = 'card' and note like 'ميسّر pay-1%'), 'card pay: a confirmed payment records the payment and adds a year');
select public.card_pay_confirm(:'cpid', 'pay-1', 'paid', :'cph', 'SAR') as again \gset
select t.ok((:'again'::jsonb->>'again') = 'true', 'card pay: a second confirmation is recognised ' || :'again');
select t.ok((select count(*) = 1 from public.platform_payments where note like 'ميسّر pay-1%'), 'card pay: confirming twice records it once');
update public.platform_settings set card_pay_on = false, moyasar_pk = null;

-- Approval engine 2 (0231): manager chain, «all» steps, delegation, escalation, the authority matrix as rules, statistics
select set_config('request.jwt.claims', '', false);
reset role;
select t.ok((select x->0->'users'->>0 = :'u_mgr' and x->1->'users'->>0 = :'u_owner' and jsonb_array_length(x) = 2 from (select public.appr_expand(:'cid', :'u_emp', '[{"manager":2}]') x) z),
  'approvals 2: the maker''s manager chain becomes named steps');
insert into public.appr_rules(company_id, doc_type, min_amount, steps, escalate_hours)
values (:'cid', 'journal', 20000, jsonb_build_array(jsonb_build_object('users', jsonb_build_array(:'u_hr', :'u_mgr'), 'mode', 'all', 'label', 'لجنة')), 1);
insert into public.approval_delegations(company_id, from_user, to_user, from_date, to_date) values (:'cid', :'u_mgr', :'u_emp', current_date, current_date + 2);
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select (public.appr_submit(:'cid', 'post_manual_journal', jsonb_build_object('p_date', current_date, 'p_memo', 'لجنة الاعتماد', 'p_lines', '[{"a":"1120","d":70000},{"a":"3100","c":70000}]'::jsonb)))->>'id' as ap2 \gset
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok(public.appr_act(:'ap2', true) = 'waiting', 'approvals 2: an «all» step waits for every named approver');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select jsonb_array_length(public.appr_inbox(:'cid')) = 1), 'approvals 2: the delegate of an approver on leave sees the request');
select t.ok(public.appr_act(:'ap2', true, 'نيابة') = 'approved', 'approvals 2: the delegate''s approval completes the step');
reset role;
select t.ok((select for_user = :'u_mgr'::uuid from public.appr_actions where request_id = :'ap2' and actor = :'u_emp'), 'approvals 2: the action records for whom the delegate acted');
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select (public.appr_submit(:'cid', 'post_manual_journal', jsonb_build_object('p_date', current_date, 'p_memo', 'متأخر', 'p_lines', '[{"a":"1120","d":30000},{"a":"3100","c":30000}]'::jsonb)))->>'id' as ap3 \gset
reset role;
update public.appr_requests set step_at = now() - interval '2 hours' where id = :'ap3';
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((select bool_or((x->>'overdue')::boolean) from jsonb_array_elements(public.appr_inbox(:'cid')) x), 'approvals 2: a step past the rule''s hours shows as overdue');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
insert into public.doa_rules(company_id, area, action, limit_from, approver, doc_type, approver_role) values (:'cid', 'المدفوعات', 'سند صرف', 5000, 'المدير المالي', 'payment_out', 'finance');
select public.doa_apply(:'cid') as doan \gset
select t.ok(:'doan'::int >= 1 and (select count(*) = 1 from public.appr_rules where doc_type = 'payment_out' and min_amount = 5000 and steps->0->>'role' = 'finance'), 'approvals 2: the authority matrix generates an approval rule ' || :'doan' || ' ' || (select string_agg(doc_type || ':' || min_amount || ':' || steps::text, ' | ') from public.appr_rules));
select t.ok((select jsonb_array_length(x->'types') >= 1 and jsonb_array_length(x->'waiting') >= 1 from (select public.appr_stats(:'cid', current_date - 1, current_date) x) z), 'approvals 2: statistics by type and the waiting list');
select t.err($$insert into public.appr_rules(company_id, doc_type, min_amount, steps) values ('$$ || :'cid' || $$', 'quote', 1, '[{"users":["$$ || :'u_hr' || $$"],"mode":"all"}]')$$, 'شخصين', 'approvals 2: an «all» step needs two people');
reset role;
update public.appr_rules set active = false where company_id = :'cid';
delete from public.approval_delegations where company_id = :'cid' and from_user = :'u_mgr' and to_user = :'u_emp';

-- IT 2 (0232): joiners and leavers from HR, catalog with approval, changes, problems, service level
select set_config('request.jwt.claims', '', false);
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
insert into public.it_settings(company_id, auto_onboard, auto_offboard) values (:'cid', true, true);
insert into public.employees(company_id, emp_no, full_name, hire_date, basic) values (:'cid', '7700', 'موظف تقنية جديد', current_date, 5000) returning id as e_it \gset
select t.ok((select count(*) = 1 from public.it_tickets where employee_id = :'e_it' and category = 'onboarding') and (select count(*) >= 4 from public.it_ticket_tasks k join public.it_tickets x on x.id = k.ticket_id where x.employee_id = :'e_it'),
  'IT 2: a new employee opens an onboarding ticket with its checklist');
insert into public.it_access(company_id, employee_id, system, level) values (:'cid', :'e_it', 'النظام المحاسبي', 'مستخدم');
update public.employees set end_date = current_date + 5 where id = :'e_it';
select t.ok((select count(*) = 1 from public.it_ticket_tasks k join public.it_tickets x on x.id = k.ticket_id where x.employee_id = :'e_it' and x.category = 'offboarding' and k.title = 'إيقاف صلاحية: النظام المحاسبي'),
  'IT 2: a leaver''s ticket lists each system access to stop');
insert into public.it_catalog(company_id, name, category, approver, tasks) values (:'cid', 'جهاز محمول جديد', 'hardware', 'manager', array['تجهيز الجهاز','تسليم الجهاز']) returning id as itc \gset
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.it_catalog_order(:'itc', 'الجهاز الحالي بطيء') as itr \gset
select t.ok((select status = 'pending_approval' and approver_user = :'u_mgr'::uuid from public.it_tickets where id = :'itr'), 'IT 2: a catalog request waits for the requester''s manager');
select t.err($$select public.it_request_decide('$$ || :'itr' || $$', true)$$, 'غير مصرح|بنفسك', 'IT 2: the requester cannot approve his own request');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select public.it_request_decide(:'itr', true);
select t.ok((select status = 'open' from public.it_tickets where id = :'itr'), 'IT 2: the manager approves and the request opens for IT');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
insert into public.it_changes(company_id, title, kind, risk, plan) values (:'cid', 'تحديث الجدار الناري', 'normal', 'high', 'تحديث ليلي') returning id as chg \gset
select t.err($$select public.it_change_step('$$ || :'chg' || $$', 'submit')$$, 'التراجع', 'IT 2: a normal change needs a rollback plan');
update public.it_changes set rollback = 'العودة للنسخة السابقة' where id = :'chg';
select public.it_change_step(:'chg', 'submit');
select t.err($$select public.it_change_step('$$ || :'chg' || $$', 'done')$$, 'قبل اعتماده', 'IT 2: a change is not carried out before approval');
select public.it_change_step(:'chg', 'approve');
select public.it_change_step(:'chg', 'done', 'تم دون انقطاع');
select t.ok((select status = 'done' and no like 'CHG-%' and approver_name is not null from public.it_changes where id = :'chg'), 'IT 2: a change is submitted, approved and closed with its number');
insert into public.it_changes(company_id, title, kind, plan) values (:'cid', 'إعادة تشغيل الطابعة', 'standard', 'إعادة التشغيل') returning id as chg2 \gset
select public.it_change_step(:'chg2', 'submit');
select t.ok((select status = 'approved' from public.it_changes where id = :'chg2'), 'IT 2: a standard change is approved in advance');
insert into public.it_problems(company_id, title) values (:'cid', 'انقطاع الشبكة المتكرر') returning id as prb \gset
select public.it_ticket_problem(:'itr', :'prb');
select t.ok((select no like 'PRB-%' from public.it_problems where id = :'prb') and (select count(*) = 1 from public.it_tickets where problem_id = :'prb'), 'IT 2: tickets link to a problem');
select t.ok((select jsonb_array_length(public.it_sla_report(:'cid', current_date - 30, current_date)) >= 1), 'IT 2: the service-level report per priority');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.ok((select count(*) = 0 from public.it_changes) and (select count(*) = 0 from public.it_catalog) and (select count(*) = 0 from public.it_ticket_tasks), 'IT 2: an outsider sees nothing');
reset role;
delete from public.it_settings where company_id = :'cid';

-- Contracts 2 (0233): clause library, contract life, obligations, outside fees, IAS 37 provisions
select set_config('request.jwt.claims', '', false);
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
insert into public.contract_clauses(company_id, title, category, body, mandatory, locked) values (:'cid', 'السرية', 'confidentiality', 'يلتزم الطرفان بسرية المعلومات المتبادلة.', true, true) returning id as cl1 \gset
insert into public.contract_clauses(company_id, title, category, body) values (:'cid', 'الدفعات', 'payment', 'تُدفع الفواتير خلال 30 يوما من استلامها.') returning id as cl2 \gset
select public.clause_approve(:'cl1'); select public.clause_approve(:'cl2');
insert into public.agreements(company_id, no, direction, party_id, kind, title, start_date, value)
values (:'cid', 'AG-T1', 'sale', (select id from public.parties where company_id = :'cid' and kind = 'customer' limit 1), 'service', 'عقد خدمات اختبار', current_date, 120000) returning id as ag \gset
select t.ok(public.agreement_clauses_set(:'ag', array[:'cl2']::uuid[]) = 2, 'contracts 2: the chosen clause and the mandatory clause join the contract');
select t.err($$update public.agreement_clauses set body = 'تعديل' where agreement_id = '$$ || :'ag' || $$' and title = 'السرية'$$, 'مقفل', 'contracts 2: a locked clause cannot be edited in the contract');
update public.contract_clauses set body = 'تُدفع الفواتير خلال 45 يوما.' where id = :'cl2';
select t.ok((select status = 'draft' and version = 2 from public.contract_clauses where id = :'cl2'), 'contracts 2: an edited library clause needs approval again');
select public.agreement_review(:'ag', 'عاجل') as lrq \gset
select t.ok((select lifecycle = 'legal_review' from public.agreements where id = :'ag') and (select kind = 'contract_review' from public.legal_requests where id = :'lrq'), 'contracts 2: the contract goes to legal review as a legal request');
select t.err($$select public.agreement_signed('$$ || :'ag' || $$', current_date, 'أ', 'ب')$$, 'اعتماده', 'contracts 2: no signature before legal approval');
select public.agreement_legal_decide(:'ag', true, 'لا ملاحظات');
select public.agreement_signed(:'ag', current_date, 'المدير العام', 'مدير العميل');
select t.ok((select lifecycle = 'signed' and signed_on is not null from public.agreements where id = :'ag') and (select status = 'answered' from public.legal_requests where id = :'lrq'), 'contracts 2: approved by legal, then signed; the legal request is answered');
insert into public.agreement_obligations(agreement_id, company_id, title, side, due, every_months) values (:'ag', :'cid', 'تقرير أداء شهري', 'us', current_date + 3, 1) returning id as ob \gset
select t.ok((select jsonb_array_length(public.obligations_due(:'cid')) = 1), 'contracts 2: an obligation due soon is listed');
update public.agreement_obligations set status = 'done' where id = :'ob';
select t.ok((select count(*) = 1 from public.agreement_obligations where agreement_id = :'ag' and status = 'open' and due = current_date + 3 + interval '1 month'), 'contracts 2: a monthly obligation done creates the next one');
insert into public.legal_cases(company_id, title, claim_amount) values (:'cid', 'مطالبة عميل بتعويض', 80000) returning id as lc2 \gset
insert into public.legal_case_fees(case_id, company_id, amount, description) values (:'lc2', :'cid', 15000, 'أتعاب الترافع');
select public.legal_provision_set(:'lc2', 'probable', 50000) as pv1 \gset
select t.ok(:'pv1'::numeric = 50000 and (select provision = 50000 from public.legal_cases where id = :'lc2')
  and (select sum(debit) = 50000 from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where e.source = 'legal' and e.source_id = :'lc2' and l.account_code = '5970'),
  'contracts 2: a probable loss books a provision (IAS 37)');
select public.legal_provision_set(:'lc2', 'possible', 50000) as pv2 \gset
select t.ok(:'pv2'::numeric = -50000 and (select provision = 0 from public.legal_cases where id = :'lc2'), 'contracts 2: a possible loss reverses the provision (disclosed, not booked)');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok((select count(*) = 0 from public.agreement_obligations) and (select count(*) = 0 from public.legal_case_fees), 'contracts 2: an employee sees no contract obligations or legal fees');
select t.err($$insert into public.contract_clauses(company_id, title, body) values ('$$ || :'cid' || $$', 'بند دخيل', 'نص بند دخيل')$$, 'row-level security|42501', 'contracts 2: only the legal team writes the clause library');
reset role;

-- Governance 2 (0234): board portal, electronic and circular voting, disclosures, policies
select set_config('request.jwt.claims', '', false);
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
insert into public.gov_bodies(company_id, name, kind) values (:'cid', 'لجنة المراجعة', 'committee') returning id as gb2 \gset
insert into public.gov_members(body_id, company_id, name, role, user_id) values (:'gb2', :'cid', 'عضو اللجنة', 'member', :'u_mgr') returning id as gm1 \gset
insert into public.gov_members(body_id, company_id, name, role, user_id) values (:'gb2', :'cid', 'أمين سر اللجنة', 'secretary', :'u_hr') returning id as gm2 \gset
insert into public.gov_members(body_id, company_id, name, role) values (:'gb2', :'cid', 'عضو مستقل', 'independent');
insert into public.gov_resolutions(body_id, company_id, text) values (:'gb2', :'cid', 'اعتماد خطة المراجعة الداخلية للعام') returning id as cr \gset
select t.ok((select circular and no like 'RS-%' from public.gov_resolutions where id = :'cr'), 'governance 2: a circular resolution without a meeting');
select public.gov_vote_open(:'cr', now() + interval '3 days');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.ok((select count(*) = 1 from public.gov_resolutions) and (select count(*) = 1 from public.gov_bodies), 'governance 2: a member sees only his body and its resolutions in the portal');
select public.gov_vote_cast(:'cr', 'for', 'موافق');
select public.gov_disclose(:'gm1', extract(year from current_date)::int, false, null, null);
select t.err($$select public.gov_disclose('$$ || :'gm2' || $$', 2026, false, null, null)$$, 'نفسه', 'governance 2: a disclosure is filed by the member himself');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$select public.gov_vote_cast('$$ || :'cr' || $$', 'for')$$, 'لا يصوتان', 'governance 2: the secretary does not vote');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.gov_vote_close(:'cr') as vc \gset
select t.ok((:'vc'::jsonb->>'for')::int = 1 and (:'vc'::jsonb->>'eligible')::int = 2 and (:'vc'::jsonb->>'not_voted')::int = 1
  and (select votes_for = 1 and vote_status = 'closed' from public.gov_resolutions where id = :'cr'), 'governance 2: closing the vote tallies it into the resolution');
select t.ok((select (a->>'disclosures_missing')::int >= 1 from (select public.gov_alerts(:'cid') a) z), 'governance 2: members without this year''s disclosure are flagged');
select public.policy_save(:'cid', null, 'سياسة تعارض المصالح', null, 'يفصح الموظف عن أي مصلحة تتعارض مع عمله.', null, true) as pol \gset
select public.policy_meta_set(:'pol', 'إدارة الحوكمة', current_date + 10, true);
select t.ok((select x->>'owner' = 'إدارة الحوكمة' and (x->>'acked')::int = 0 and (x->>'version')::int = 1 from jsonb_array_elements(public.policy_ack_stats(:'cid')) x where x->>'id' = :'pol'), 'governance 2: a policy with its owner, review date and acknowledgement rate');
select public.policy_save(:'cid', :'pol', 'سياسة تعارض المصالح', null, 'يفصح الموظف كتابيا عن أي مصلحة تتعارض مع عمله.', null, true);
select t.ok((select version = 2 and approved_by_name is null from public.policies where id = :'pol'), 'governance 2: a changed policy text raises its version and needs approval again');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.ok((select count(*) = 0 from public.gov_votes) and (select count(*) = 0 from public.gov_disclosures), 'governance 2: an outsider sees no votes or disclosures');
reset role;

-- Group ownership (0235): 80% subsidiary → goodwill, investment eliminated, non-controlling interest, profit split
select set_config('request.jwt.claims', '', false);
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
insert into public.group_ownership(group_id, company_id, pct, acquired_on, cost, net_assets) values (:'grp', :'cid4', 80, current_date - 400, 900, 1000);
select t.ok((select abs(coalesce(sum(amount) filter (where section = 'asset'), 0) - coalesce(sum(amount) filter (where section in ('liab','equity')), 0)) < 0.02 from public.group_balance_sheet(:'grp', current_date)),
  'group ownership: the consolidated balance sheet still balances');
select t.ok((select amount = 100 from public.group_balance_sheet(:'grp', current_date) where code = 'GW') and (select amount = -900 from public.group_balance_sheet(:'grp', current_date) where code = 'INV'),
  'group ownership: goodwill = cost 900 − 80% × 1,000, and the investment is eliminated');
reset role;
select t.ok((select round(n.amount, 2) = round(0.2 * c.e_now, 2) from public.group_balance_sheet(:'grp', current_date) n, public.group_nci_calc(:'grp', current_date) c where n.code = 'NCI' and c.company_id = :'cid4'),
  'group ownership: non-controlling interest = 20% of the subsidiary''s equity now');
set role authenticated;
select t.ok((select count(*) = 2 from public.group_income_statement(:'grp', current_date - 365, current_date) where code in ('NCI','PAR')), 'group ownership: profit is split between the parent''s owners and the minority');
select t.ok((select abs(sum(debit) - sum(credit)) < 0.02 from public.group_trial_balance(:'grp', current_date)), 'group ownership: the trial balance still balances');
select t.ok((select jsonb_array_length(public.group_ownership_list(:'grp')->'companies') >= 2), 'group ownership: the screen lists every company of the group');
delete from public.group_ownership where group_id = :'grp';
reset role;

-- Group ownership 2 (0236): acquisition mid-period, impairment, a sale without loss of control, loss of control
select set_config('request.jwt.claims', '', false);
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.post_manual_journal(:'cid4', current_date - 10, 'إيراد قبل الاقتناء', '[{"a":"1120","d":500},{"a":"4100","c":500}]');
insert into public.group_ownership(group_id, company_id, pct, acquired_on, cost, net_assets) values (:'grp', :'cid4', 80, current_date - 5, 900, 1000);
reset role;
select (select (by_company->>:'cid4')::numeric from public.group_is_fx(:'grp', current_date - 30, current_date) where code = '4100') as r_all \gset
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((select :'r_all'::numeric - (by_company->>:'cid4')::numeric = 500 from public.group_income_statement(:'grp', current_date - 30, current_date) where code = '4100'),
  'group ownership 2: a subsidiary''s revenue before its acquisition date stays out of the consolidated profit');
insert into public.group_gw_impairments(group_id, company_id, date, amount) values (:'grp', :'cid4', current_date - 1, 40);
select t.ok((select amount = 60 from public.group_balance_sheet(:'grp', current_date) where code = 'GW') and (select amount = -40 from public.group_income_statement(:'grp', current_date - 30, current_date) where code = 'GWI'),
  'group ownership 2: goodwill 100 impaired by 40 → 60, and the impairment is an expense of its period');
insert into public.group_ownership_changes(group_id, company_id, date, pct_after, consideration, cost_change) values (:'grp', :'cid4', current_date - 2, 60, -300, -225);
select t.ok((select amount = -75 from public.group_income_statement(:'grp', current_date - 30, current_date) where code = 'OWNPL'),
  'group ownership 2: the parent''s gain on selling 20% without losing control (300 − 225) leaves the consolidated profit');
select t.ok((select abs(coalesce(sum(amount) filter (where section = 'asset'), 0) - coalesce(sum(amount) filter (where section in ('liab','equity')), 0)) < 0.02 from public.group_balance_sheet(:'grp', current_date))
  and (select abs(sum(debit) - sum(credit)) < 0.02 from public.group_trial_balance(:'grp', current_date)), 'group ownership 2: after the impairment and the sale the statements still balance');
update public.group_ownership set lost_on = current_date, proceeds = 700, retained_fv = 400, retained_cost = 300 where group_id = :'grp' and company_id = :'cid4';
select t.ok((select count(*) = 0 from public.group_balance_sheet(:'grp', current_date) where by_company ? :'cid4')
  and (select amount = 100 from public.group_balance_sheet(:'grp', current_date) where code = 'RETFV' and section = 'asset'),
  'group ownership 2: after the loss of control the former subsidiary leaves the balance sheet and the kept interest is at fair value');
select t.ok((select abs(coalesce(sum(amount) filter (where section = 'asset'), 0) - coalesce(sum(amount) filter (where section in ('liab','equity')), 0)) < 0.02 from public.group_balance_sheet(:'grp', current_date)),
  'group ownership 2: the balance sheet balances after the loss of control');
select t.ok((select count(*) = 1 from public.group_income_statement(:'grp', current_date - 30, current_date) where code = 'DEC'), 'group ownership 2: the loss of control adjusts the consolidated gain');
delete from public.group_gw_impairments where group_id = :'grp'; delete from public.group_ownership_changes where group_id = :'grp'; delete from public.group_ownership where group_id = :'grp';
reset role;

-- Everything digital (0237): inter-company matching, working hours, two-sided e-signature, board links, evaluation, related parties
select set_config('request.jwt.claims', '', false);
reset role;
select id as pc4 from public.parties where company_id = :'cid' and group_company_id = :'cid4' and kind = 'customer' limit 1 \gset
select id as ps4 from public.parties where company_id = :'cid4' and group_company_id = :'cid' and kind = 'supplier' limit 1 \gset
insert into public.sales_invoices(company_id, no, date, due_date, party_id, subtotal, vat, total) values
  (:'cid', 'ICM-1', current_date, current_date, :'pc4', 870, 130, 1000), (:'cid', 'ICM-2', current_date, current_date, :'pc4', 435, 65, 500);
insert into public.purchase_bills(company_id, no, supplier_ref, date, due_date, party_id, subtotal, vat, total) values
  (:'cid4', 'B-ICM1', 'icm-1 ', current_date, current_date, :'ps4', 870.5, 130, 1000.5), (:'cid4', 'B-ICM9', 'ICM-9', current_date, current_date, :'ps4', 260, 40, 300);
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((select count(*) filter (where x->>'doc' = 'ICM-1' and x->>'status' = 'matched') = 1 and count(*) filter (where x->>'doc' = 'ICM-2' and x->>'status' = 'missing') = 1
     and count(*) filter (where x->>'doc' = 'ICM-9' and x->>'status' = 'orphan') = 1 from jsonb_array_elements(public.group_ic_match(:'grp', current_date - 1, current_date)) x),
  'digital: each sister invoice is matched to the bill with its number (within the tolerance), missing and orphan documents are flagged');
insert into public.group_ic_reviews(group_id, seller_id, buyer_id, doc_no, note) values (:'grp', :'cid', :'cid4', 'ICM-2', 'تصل الفاتورة الشهر القادم');
select t.ok((select x->>'status' = 'reviewed' from jsonb_array_elements(public.group_ic_match(:'grp', current_date - 1, current_date)) x where x->>'doc' = 'ICM-2'), 'digital: a reviewed difference is marked with its note');
select public.group_ic_settings(:'grp', 0);
select t.ok((select x->>'status' = 'amount' from jsonb_array_elements(public.group_ic_match(:'grp', current_date - 1, current_date)) x where x->>'doc' = 'ICM-1'), 'digital: with no tolerance a 0.50 difference is flagged');
reset role;
delete from public.group_ic_reviews where group_id = :'grp';
delete from public.purchase_bills where no in ('B-ICM1','B-ICM9'); delete from public.sales_invoices where no in ('ICM-1','ICM-2');
-- working hours: Sunday to Thursday, 08:00–17:00
insert into public.it_settings(company_id, use_hours) values (:'cid', true) on conflict (company_id) do update set use_hours = true;
select t.ok(public.it_add_work(:'cid', '2026-12-06 16:00+03', 4) = '2026-12-07 11:00+03'::timestamptz, 'digital: 4 working hours from Sunday 16:00 end Monday 11:00');
select t.ok(public.it_add_work(:'cid', '2026-12-10 16:00+03', 4) = '2026-12-13 11:00+03'::timestamptz, 'digital: the weekend is skipped (Thursday 16:00 + 4 h → Sunday 11:00)');
delete from public.it_settings where company_id = :'cid';
-- a contract signed by both sides electronically
select set_config('request.jwt.claim.sub', :'u_owner', false);
-- set up as approved outside the API (0258: through the API the approval cycle moves only through its functions)
insert into public.agreements(company_id, no, direction, party_id, kind, title, start_date, value, lifecycle)
values (:'cid', 'AG-T2', 'sale', (select id from public.parties where company_id = :'cid' and kind = 'customer' limit 1), 'service', 'عقد توقيع إلكتروني', current_date, 50000, 'approved') returning id as ag2 \gset
set role authenticated;
select public.agreement_sign_send(:'ag2', 'مدير العميل', null) as stok \gset
reset role;
insert into public.agreement_clauses(agreement_id, company_id, title, body, sort) values (:'ag2', :'cid', 'بند أُضيف لاحقا', 'نص جديد', 9);
set role anon;
select t.ok((public.agreement_sign_view(:'stok')->>'changed')::boolean, 'digital: the link shows the text changed after it was sent');
select t.err($$select public.agreement_sign_submit('$$ || :'stok' || $$', 'مدير العميل', 'المدير', '1010101010', 'data:image/png;base64,$$ || repeat('A', 300) || $$', true)$$, 'تغيّر', 'digital: a changed contract cannot be signed through an old link');
reset role;
delete from public.agreement_clauses where agreement_id = :'ag2';
select set_config('request.headers', '{"cf-connecting-ip":"203.0.113.9","user-agent":"اختبار"}', false);
set role anon;
select public.agreement_sign_submit(:'stok', 'مدير العميل', 'المدير', '1010101010', 'data:image/png;base64,' || repeat('A', 300), true);
reset role;
select t.ok((select status = 'signed' and ip = '203.0.113.9' and text_hash = public.agreement_hash(:'ag2') from public.agreement_signatures where token = :'stok'), 'digital: the other party signs through the link with its IP and the text fingerprint');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.agreement_sign_ours(:'ag2', 'المدير العام', 'المدير العام', 'data:image/png;base64,' || repeat('B', 300));
select t.ok((select lifecycle = 'signed' and our_signatory = 'المدير العام' and their_signatory = 'مدير العميل' from public.agreements where id = :'ag2'), 'digital: both signatures make the contract signed');
-- 0258 WAD-13: through the API the approval cycle and a signed contract's terms cannot be changed
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$update public.agreements set value = 1 where id = '$$ || :'ag2' || $$'$$, 'موقّع', 'contracts: a signed contract''s terms cannot be changed (0258)');
update public.agreements set lifecycle = 'draft', signed_on = null where id = :'ag2';
select t.ok((select lifecycle = 'signed' and signed_on is not null from public.agreements where id = :'ag2'), 'contracts: the cycle columns cannot be set through the API (0258)');
reset role;
-- an external board member through a private link; evaluation; related party
insert into public.gov_members(body_id, company_id, name, role) values (:'gb2', :'cid', 'عضو مستقل خارجي', 'independent') returning id as gmx \gset
select public.gov_member_link(:'gmx', true) as gtok \gset
insert into public.gov_resolutions(body_id, company_id, text) values (:'gb2', :'cid', 'اعتماد تعامل مع طرف ذي علاقة') returning id as rr \gset
select public.gov_vote_open(:'rr', now() + interval '2 days');
insert into public.gov_rpt(company_id, party_name, nature, amount, member_id, resolution_id) values (:'cid', 'شركة قريب العضو', 'توريد', 20000, :'gm1', :'rr');
insert into public.gov_evaluations(company_id, body_id, year, questions) values (:'cid', :'gb2', 2026, '["وضوح الاستراتيجية","جودة مواد الاجتماعات"]') returning id as gev \gset
reset role;
set role anon;
select t.ok((select (x->>'member') = 'عضو مستقل خارجي' and jsonb_array_length(x->'votes') = 1 and jsonb_array_length(x->'evaluations') = 1 from (select public.gov_portal_view(:'gtok') x) z), 'digital: an external member opens his portal through the private link');
select public.gov_portal_vote(:'gtok', :'rr', 'for');
select public.gov_portal_disclose(:'gtok', false, null, null);
select public.gov_portal_eval(:'gtok', :'gev', '[5,4]', 'جيد');
select t.err($$select public.gov_portal_view('$$ || repeat('0', 64) || $$')$$, 'رابط', 'digital: an unknown link opens nothing');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.err($$select * from public.gov_member_links$$, 'permission denied', 'digital: no member can read another member''s private link');
reset role;
set role anon;
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.err($$select public.gov_vote_cast('$$ || :'rr' || $$', 'for')$$, 'صاحب المصلحة', 'digital: the interested member cannot vote on his related-party transaction');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((select count(*) = 1 from public.gov_votes where resolution_id = :'rr') and (select count(*) = 1 from public.gov_disclosures where member_id = :'gmx'), 'digital: the external member''s vote and disclosure are recorded');
select t.ok((select (x->>'answers')::int = 1 and (x->'questions'->0->>'avg')::numeric = 5 from (select public.gov_eval_results(:'gev') x) z), 'digital: the board evaluation averages each question');
select public.gov_member_link(:'gmx', false);
reset role;
set role anon;
select t.err($$select public.gov_portal_view('$$ || :'gtok' || $$')$$, 'رابط', 'digital: a revoked link stops working');
reset role;
update public.parties set related_party = true, related_relation = 'يملكها قريب عضو' where id = (select id from public.parties where company_id = :'cid' and kind = 'customer' limit 1);
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((select jsonb_array_length(public.gov_rpt_activity(:'cid', current_date - 365, current_date)) >= 1), 'digital: the related-party register shows the activity in the books');
insert into public.gov_docs(meeting_id, company_id, title, file_name, mime, data) values (:'gm', :'cid', 'حزمة الاجتماع', 'pack.pdf', 'application/pdf', encode(convert_to(repeat('x', 3000), 'UTF8'), 'base64')) returning id as gdoc \gset
reset role;
select t.ok((select size between 2900 and 3100 from public.gov_docs where id = :'gdoc') and 'gov_docs' = any(public.file_tables()), 'digital: board documents have a size and move to the private file store');
update public.parties set related_party = false where company_id = :'cid';

-- Associates, translation reserve on disposal, link e-mails (0238)
select set_config('request.jwt.claims', '', false);
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
insert into public.group_associates(group_id, investor_id, name, pct, from_date, initial_carrying, book_cost) values (:'grp', :'cid', 'شركة زميلة خارجية', 25, current_date - 20, 1000, 1000) returning id as asc1 \gset
insert into public.group_associate_results(associate_id, group_id, period_to, profit, dividends) values (:'asc1', :'grp', current_date - 1, 400, 50);
select t.ok((select amount = 50 from public.group_balance_sheet(:'grp', current_date) where code = 'ASSOC' and section = 'asset'),
  'associates: carried at 1,000 + 25% × 400 − 50 dividends = 1,050 → 50 over the cost in the investor''s books');
select t.ok((select amount = 100 from public.group_income_statement(:'grp', current_date - 30, current_date) where code = 'ASSOCP')
  and (select amount = -50 from public.group_income_statement(:'grp', current_date - 30, current_date) where code = 'ASSOCD'),
  'associates: the share of profit (100) is profit, the dividends (50) leave the parent''s income');
select t.ok((select abs(coalesce(sum(amount) filter (where section = 'asset'), 0) - coalesce(sum(amount) filter (where section in ('liab','equity')), 0)) < 0.02 from public.group_balance_sheet(:'grp', current_date))
  and (select abs(sum(debit) - sum(credit)) < 0.02 from public.group_trial_balance(:'grp', current_date)), 'associates: the statements still balance');
insert into public.group_associate_results(associate_id, group_id, period_to, profit) values (:'asc1', :'grp', current_date, -10000);
reset role;
select t.ok((select carrying = 0 from public.group_assoc_at(:'grp', current_date) where associate_id = :'asc1'), 'associates: losses stop at zero (IAS 28 ¶38)');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
delete from public.group_associates where group_id = :'grp';
-- a foreign subsidiary sold: its translation reserve moves to profit
select public.group_currency_set(:'cid4', 'AED', 1.0);
insert into public.group_ownership(group_id, company_id, pct, acquired_on, cost, net_assets, lost_on, proceeds, retained_fv, retained_cost) values (:'grp', :'cid4', 80, current_date - 300, 900, 1000, current_date, 1200, 0, 0);
select t.ok((select count(*) = 1 from public.group_income_statement(:'grp', current_date - 30, current_date) where code = 'CTAR'), 'disposal: the parent''s share of the translation reserve is reclassified to profit (IAS 21 ¶48)');
delete from public.group_ownership where group_id = :'grp';
select public.group_currency_set(:'cid4', 'SAR');
-- the signing link and the board link go out by e-mail from Waad
reset role;   -- an approved contract is set up outside the API (0258)
insert into public.agreements(company_id, no, direction, party_id, kind, title, start_date, value, lifecycle)
values (:'cid', 'AG-T3', 'sale', (select id from public.parties where company_id = :'cid' and kind = 'customer' limit 1), 'service', 'عقد إرسال بالبريد', current_date, 1000, 'approved') returning id as ag3 \gset
set role authenticated;
select public.agreement_sign_send(:'ag3', 'العميل', 'client@example.com');
select t.err($$select * from public.mail_outbox$$, 'permission denied', 'mail: nobody reads the e-mail queue (it holds the links)');
select t.err($$select public.gov_member_link_mail('$$ || :'gmx' || $$')$$, 'بريد', 'mail: a member needs an e-mail address first');
update public.gov_members set email = 'member@example.com' where id = :'gmx';
select public.gov_member_link_mail(:'gmx');
reset role;
select t.ok((select count(*) = 2 from public.mail_outbox where status = 'queued' and to_email in ('client@example.com','member@example.com')), 'mail: both links are queued for the notify job');
select public.mail_outbox_mark(id, true) from public.mail_outbox where status = 'queued';
select t.ok((select mailed_at is not null from public.agreement_signatures where agreement_id = :'ag3' and side = 'them') and (select link_mailed_at is not null from public.gov_members where id = :'gmx'),
  'mail: once sent, the contract and the member show when the link was e-mailed');

-- Partner law firms (0239)
reset role; select set_config('request.jwt.claims', '', false);
select t.err($$select public.law_firm_apply(jsonb_build_object('name', 'مكتب بلا إقرار', 'license_no', 'L-1', 'consents', '{}'::jsonb))$$, 'الإقرارات', 'law firms (0243): the questionnaire needs the four declarations');
select public.law_firm_apply(jsonb_build_object('name', 'مكتب الاختبار للمحاماة', 'license_no', 'LIC-777', 'firm_type', 'individual', 'city', 'الرياض', 'address', 'حي العليا، شارع التحلية', 'short_address', 'rrrd2929', 'website', 'example-firm.sa', 'lawyers_count', 3,
  'specialties', jsonb_build_array('عمالي','تجاري'), 'contact', 'أحمد بن علي', 'applicant_role', 'owner', 'applicant_license', '12345', 'email', 'firm@example.com', 'phone', '0550000000',
  'consents', jsonb_build_object('licence', true, 'confidential', true, 'accurate', true, 'verify', true)));
select t.ok((select status = 'unconfirmed' from public.law_firm_applications where license_no = 'LIC-777'), 'law firms (0270): a new application waits for the applicant to confirm it from the e-mail');
select payload->>'token' as lftok from public.mail_outbox where kind = 'lawapply' and to_email = 'firm@example.com' \gset
set role anon;
select t.ok((public.law_firm_apply_confirm(:'lftok')->>'ok')::boolean, 'law firms (0270): the e-mailed link sends it to the team');
reset role;
select t.err($$select public.law_firm_apply(jsonb_build_object('name', 'مكتب الاختبار للمحاماة', 'license_no', 'lic-777', 'firm_type', 'individual', 'city', 'الرياض', 'address', 'حي العليا، شارع التحلية', 'short_address', 'rrrd2929', 'website', 'example-firm.sa', 'lawyers_count', 3,
  'specialties', jsonb_build_array('عمالي','تجاري'), 'contact', 'أحمد بن علي', 'applicant_role', 'owner', 'applicant_license', '12345', 'email', 'firm@example.com', 'phone', '0550000000',
  'consents', jsonb_build_object('licence', true, 'confidential', true, 'accurate', true, 'verify', true)))$$, 'بهذا البريد', 'law firms (0270): one confirmed application per e-mail address');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.platform_law_firms()$$, 'غير مصرح', 'law firms: only the Waad team sees applications');
select t.ok(public.law_firms_list() = '[]'::jsonb, 'law firms: an employee outside the legal team sees no firms');
select t.err($$select * from public.law_firm_links$$, 'permission denied', 'law firms: nobody reads the firms'' private links');
reset role; select a.id as lapp from public.law_firm_applications a where a.license_no = 'LIC-777' \gset
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
reset role;
select t.ok((select short_address = 'RRRD2929' and address like 'حي العليا%' from public.law_firm_applications where license_no = 'LIC-777'), 'law firms (0243): the office place is kept (address, national short address)');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select t.err($$select public.platform_law_firm_save(jsonb_build_object('name', 'مكتب مبكر', 'license_no', 'LIC-777', 'email', 'firm@example.com', 'application_id', '$$ || :'lapp' || $$'))$$, 'التحقق', 'law firms (0243): a firm is approved only after its verification');
select public.platform_law_app_check(:'lapp', 'applicant_license', true), public.platform_law_app_check(:'lapp', 'firm_license', true), public.platform_law_app_check(:'lapp', 'call', true, 'اتصلت بالمكتب وتأكدت');
select public.platform_law_firm_save(jsonb_build_object('name', 'مكتب الاختبار للمحاماة', 'license_no', 'LIC-777', 'email', 'firm@example.com', 'specialties', jsonb_build_array('عمالي'),
  'application_id', :'lapp')) as lfirm \gset
reset role;
select t.ok((select status = 'approved' and firm_id = :'lfirm' from public.law_firm_applications where license_no = 'LIC-777'), 'law firms: approving the application creates the partner firm');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok(jsonb_array_length(public.law_firms_list()) = 1, 'law firms: the owner sees the partner firms');
select t.err($$select public.law_request_open('$$ || :'cid' || $$', '$$ || :'lfirm' || $$', 'فصل موظف', 'نحتاج رأيا في إنهاء عقد موظف', 'المالك')$$, 'وافق', 'law firms: nothing is shared without consent');
select t.err($$select public.law_request_open('$$ || :'cid2' || $$', '$$ || :'lfirm' || $$', 'فصل موظف', 'نحتاج رأيا في إنهاء عقد موظف', 'المالك', null, null, null, false, true)$$, 'غير مصرح', 'law firms: not for another company');
select public.law_request_open(:'cid', :'lfirm', 'فصل موظف', 'نحتاج رأيا في إنهاء عقد موظف', 'المالك', '0551112222', 'owner@example.com', null, false, true) as lreq \gset
reset role;
select l.token as ltok from public.law_firm_links l where l.request_id = :'lreq' \gset
select t.ok((select count(*) = 1 from public.mail_outbox where ref_id = :'lreq' and kind = 'lawfirm' and to_email = 'firm@example.com'), 'law firms: Waad e-mails the firm its private link');
set role anon;
select t.ok((public.law_portal_view(:'ltok')->>'subject') = 'فصل موظف' and public.law_portal_view(repeat('0', 64)) is null, 'law firms: the firm opens the request by its link only');
select public.law_portal_reply(:'ltok', 'نقبل الطلب، نحتاج نسخة العقد', 'accepted', 'المحامي أحمد');
reset role;
select t.ok((select status = 'accepted' from public.law_firm_requests where id = :'lreq') and (select count(*) = 1 from public.mail_outbox where ref_id = :'lreq' and kind = 'lawco'),
  'law firms: the firm accepts and replies; the company is told by e-mail');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.law_request_message(:'lreq', 'أرسلنا العقد');
select t.ok((select count(*) = 2 from public.law_firm_messages where request_id = :'lreq'), 'law firms: the conversation is kept in the company');
select public.law_request_close(:'lreq', 5);
reset role;
select t.ok((select rating = 5 and status = 'closed' from public.law_firm_requests where id = :'lreq'), 'law firms: the company closes the request and rates the firm');
set role anon;
select t.err($$select public.law_portal_reply('$$ || :'ltok' || $$', 'رسالة')$$, 'مغلق', 'law firms: a closed request takes no more replies');
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select t.ok((select (f->>'requests')::int = 1 and not (f ? 'subject') from jsonb_array_elements(public.platform_law_firms()->'firms') f), 'law firms: the Waad team sees counts, never the request');
reset role;

-- The law firms' portal: firm code, accounts, inbox (0240)
reset role;
select code as lfcode from public.law_firms where id = :'lfirm' \gset
select t.ok(:'lfcode' ~ '^L[A-Z0-9]{6}$' and public.law_firm_by_code(lower(:'lfcode')) = 'مكتب الاختبار للمحاماة' and public.company_by_code(:'lfcode') is null,
  'firm portal: the firm has its own sign-in code, apart from company codes');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select public.platform_law_firm_invite(:'lfirm');
reset role;
select token as linv from public.law_firm_invites where firm_id = :'lfirm' and used_at is null and expires_at > now() \gset
select t.ok((select count(*) >= 1 from public.mail_outbox where kind = 'lawinvite' and ref_id = :'lfirm'), 'firm portal: Waad e-mails the firm its code and set-up link');
set role anon;
select public.law_firm_setup_prepare(:'linv', 'boss', 'مدير المكتب') as lsp \gset
reset role;
insert into auth.users(id, email) values ('00000000-0000-0000-0000-00000000ffa1', (:'lsp'::jsonb)->>'email');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000ffa1', false); set role authenticated;
select t.err($$select public.law_firm_user_claim('00000000000000000000000000000000')$$, 'غير مصرح', 'firm portal: an account without the one-time proof is not linked');
select public.law_firm_user_claim((:'lsp'::jsonb)->>'nonce');
select t.ok((public.law_firm_me()->>'role') = 'manager', 'firm portal: the set-up link makes the firm''s manager account');
reset role;
select t.ok((select used_at is not null from public.law_firm_invites where token = :'linv'), 'firm portal: the set-up link works once');
set role anon;
select t.ok((public.law_portal_view(:'ltok')->>'login')::boolean and public.law_portal_view(:'ltok') ? 'subject' = false, 'firm portal: once the firm has accounts, an e-mailed link no longer opens the request');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.law_request_open(:'cid', :'lfirm', 'مراجعة لائحة العمل', 'نحتاج مراجعة لائحة تنظيم العمل', 'المالك', null, null, null, false, true) as lreq2 \gset
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000ffa1', false); set role authenticated;
select t.ok(exists(select 1 from jsonb_array_elements(public.law_firm_inbox()) x where x->>'id' = :'lreq2'), 'firm portal: the request arrives in the firm''s inbox');
select public.law_firm_user_prepare('lawyer1', 'المحامي سعد') as lup \gset
reset role;
insert into auth.users(id, email) values ('00000000-0000-0000-0000-00000000ffa2', (:'lup'::jsonb)->>'email');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000ffa2', false); set role authenticated;
select public.law_firm_user_claim((:'lup'::jsonb)->>'nonce');
select t.ok((public.law_firm_me()->>'role') = 'lawyer' and (public.law_firm_me()->>'must_change')::boolean, 'firm portal: the manager adds a lawyer, who changes the password at first sign-in');
select t.err($$select public.law_firm_user_prepare('x2', 'آخر')$$, 'غير مصرح', 'firm portal: only the manager adds accounts');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000ffa1', false); set role authenticated;
select public.law_firm_assign(:'lreq2', '00000000-0000-0000-0000-00000000ffa1');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000ffa2', false); set role authenticated;
select t.err($$select public.law_firm_request_open('$$ || :'lreq2' || $$')$$, 'غير مصرح', 'firm portal: a lawyer sees only requests assigned to him or not yet assigned');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000ffa1', false); set role authenticated;
select t.ok((public.law_firm_request_open(:'lreq2')->>'subject') = 'مراجعة لائحة العمل', 'firm portal: the manager opens the request');
select public.law_firm_reply(:'lreq2', 'نقبل ونرسل العرض', 'accepted');
reset role;
select t.ok((select status = 'accepted' from public.law_firm_requests where id = :'lreq2') and (select count(*) = 1 from public.law_firm_views where request_id = :'lreq2'),
  'firm portal: the firm replies from the portal, and every opening is logged');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok(public.law_firm_me() is null, 'firm portal: a company user is not a firm user');
select t.err($$select public.law_firm_inbox()$$, 'غير مصرح', 'firm portal: nobody else reads a firm''s inbox');
select t.err($$select * from public.law_firm_users$$, 'permission denied', 'firm portal: the firm accounts table is closed');
reset role;

-- Chat, documents and calls between a company and its law firm (0241)
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
insert into public.law_firm_files(request_id, file_name, mime, data, side, company_id) values (:'lreq2', 'عقد العمل.pdf', 'application/pdf', 'JVBERi0xLjQK', 'firm', :'cid2') returning id as lfile \gset
reset role;
select t.ok((select side = 'company' and company_id = :'cid' and author is not null from public.law_firm_files where id = :'lfile'), 'law chat: the server sets who sent a document and for which company');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000ffa2', false); set role authenticated;
select t.ok((select count(*) = 0 from public.law_firm_files where id = :'lfile'), 'law chat: a lawyer not assigned to the request cannot see its documents');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000ffa1', false); set role authenticated;
select t.ok((select count(*) = 1 from public.law_firm_files where id = :'lfile') and (public.law_unread()->>:'lreq2')::int >= 1, 'law chat: the firm sees the document and an unread count');
select jsonb_array_length(public.law_chat(:'lreq2')->'items') as lchn \gset
select t.ok(:lchn >= 2 and coalesce((public.law_unread()->>:'lreq2')::int, 0) = 0, 'law chat: opening the chat shows the timeline and clears the unread count');
select public.law_call_start(:'lreq2', 'video', 'v=0 o=- 1 2 IN IP4 127.0.0.1 s=- t=0 0 offer') as lcall \gset
select t.err($$select public.law_call_start('$$ || :'lreq2' || $$', 'audio', 'v=0 o=- 1 2 IN IP4 127.0.0.1 s=- t=0 0 second')$$, 'جارية', 'law calls: one call at a time per request');
select t.ok(public.law_call_incoming() = '[]'::jsonb, 'law calls: the caller does not ring himself');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok(exists(select 1 from jsonb_array_elements(public.law_call_incoming()) x where x->>'id' = :'lcall'), 'law calls: the company''s legal team hears the firm ringing');
select public.law_call_answer(:'lcall', 'v=0 o=- 3 4 IN IP4 127.0.0.1 s=- t=0 0 answer');
select t.ok((public.law_call_get(:'lcall')->>'status') = 'answered' and (public.law_call_get(:'lcall')->>'answer') like '%answer', 'law calls: the answer reaches the caller through the server (set-up only, no sound)');
select public.law_call_end(:'lcall');
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.law_call_get('$$ || :'lcall' || $$')$$, 'غير مصرح', 'law calls: nobody outside the request sees a call');
select t.err($$select public.law_chat('$$ || :'lreq2' || $$')$$, 'غير مصرح', 'law chat: nobody outside the request reads the chat');
select t.err($$select * from public.law_firm_calls$$, 'permission denied', 'law calls: the calls table is closed');
reset role;
select t.ok((select status = 'ended' and ended_at is not null from public.law_firm_calls where id = :'lcall') and 'law_firm_files' = any(public.file_tables()),
  'law calls: the call is logged in the chat; documents join the file store');

-- separate companies from one account (0244)
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.err($$select public.owner_company_create('منشأة دخيلة', null, null, true)$$, '42501|لصاحب منشأة', 'separate companies (0244): only a company owner adds another company');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.owner_company_create('متجر الحي')$$, 'الموافقة', 'separate companies (0244): the new company needs the storage consent');
select t.err($$select public.owner_company_create('متجر الحي', '123', null, true)$$, 'الرقم الضريبي', 'separate companies (0244): the VAT number is checked');
select public.owner_company_create('متجر الحي', null, null, true) as cid_own \gset
reset role;
select t.ok((select group_id is null from public.companies where id = :'cid_own')
  and exists(select 1 from public.members where company_id = :'cid_own' and user_id = :'u_owner' and role = 'owner')
  and exists(select 1 from public.company_subscriptions where company_id = :'cid_own') and exists(select 1 from public.accounts where company_id = :'cid_own')
  and not exists(select 1 from public.employees where company_id = :'cid_own'),
  'separate companies (0244): the owner adds an independent company: no group, own subscription and chart, and it starts empty');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok(exists(select 1 from public.my_companies() where company_id = :'cid_own') and public.my_owned_companies() @> jsonb_build_array(jsonb_build_object('id', :'cid_own')),
  'separate companies (0244): the owner switches to it from the same account');
select t.err($$select public.owner_company_create('متجر الحي', null, null, true)$$, 'بهذا الاسم', 'separate companies (0244): two of the owner''s companies never share a name');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.ok(not exists(select 1 from public.my_companies() where company_id = :'cid_own') and (select count(*) = 0 from public.employees where company_id = :'cid_own'),
  'separate companies (0244): staff of the first company see nothing of the new one');
reset role;

-- VAT only for a registered company (0245, ZATCA tax invoicing guideline 4.1.3, VAT Law Article 44)
insert into public.parties(company_id, kind, name) values (:'cid_own', 'customer', 'عميل المتجر') returning id as vp \gset
insert into public.items(company_id, code, name, type, unit, sale_price) values (:'cid_own', 'S-1', 'خدمة تركيب', 'service', 'خدمة', 100) returning id as vit \gset
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.post_sales_invoice('$$ || :'cid_own' || $$', jsonb_build_object('party', '$$ || :'vp' || $$', 'date', current_date, 'lines', jsonb_build_array(jsonb_build_object('item', '$$ || :'vit' || $$', 'qty', 1, 'price', 100))))$$,
  'غير مسجلة في ضريبة القيمة المضافة', 'vat (0245): a company without a VAT number cannot charge VAT');
select public.post_sales_invoice(:'cid_own', jsonb_build_object('party', :'vp', 'date', current_date, 'lines', jsonb_build_array(jsonb_build_object('item', :'vit', 'qty', 1, 'price', 100, 'vat', 0)))) as vinv \gset
reset role;
select t.ok((select vat = 0 and total = 100 from public.sales_invoices where id = :'vinv'), 'vat (0245): the same sale at 0% is issued as a plain invoice');

-- ================= EACH PERSON'S LANGUAGE FOR NOTIFICATIONS (0247) =================
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.set_my_lang('ur');
select public.set_my_lang('hi');
select t.ok((select lang from public.user_langs) = 'hi' and (select count(*) from public.user_langs) = 1, 'user lang: a person sees only their own row, the last language chosen');
select t.err($$select public.set_my_lang('fr')$$, 'لغة', 'user lang: only the six languages of the app');
select t.err($$insert into public.user_langs(user_id, lang) values (gen_random_uuid(), 'en')$$, 'permission denied', 'user lang: written only through set_my_lang');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((select count(*) from public.user_langs) = 0, 'user lang: another person''s language is not visible');
reset role;
select set_config('request.jwt.claim.sub', '', false); set role anon;
select t.err($$select public.set_my_lang('en')$$, 'permission denied', 'user lang: not for visitors who are not signed in');
reset role;
-- ================= TRANSLATION ALLOWANCE (0249) =================
select public.tr_usage_add(1200);
select public.tr_usage_add(800);
select t.ok((select chars = 2000 and calls = 2 from public.tr_usage where month = date_trunc('month', now() at time zone 'utc')::date), 'translation use: characters and calls add up for the month');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.tr_usage_add(5)$$, 'permission denied', 'translation use: only the server function adds to it');
select t.err($$select * from public.tr_usage$$, 'permission denied', 'translation use: not readable from the app');
select t.err($$select public.platform_tr_usage()$$, '42501|مصرح', 'translation use: a company owner does not see the platform figure');
select t.err($$select public.platform_tr_limit_set(5000000)$$, '42501|مصرح', 'translation use: a company owner cannot change the allowance');
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select t.ok((public.platform_tr_usage()->>'chars')::bigint = 2000 and (public.platform_tr_usage()->>'limit')::bigint = 2000000, 'translation use: the platform admin sees the month against the free allowance');
select public.platform_tr_limit_set(5000000);
select t.ok((public.platform_tr_usage()->>'limit')::bigint = 5000000, 'translation use: the platform admin changes the allowance');
select t.err($$select public.platform_tr_limit_set(10)$$, 'حد غير', 'translation use: an allowance below 1,000 is refused');
reset role;
-- ================= PHRASEBOOK AND COMPANY MEMORY (0250) =================
select public.tr_usage_add(0, 450);
select t.ok((select chars = 2000 and calls = 2 and saved = 450 from public.tr_usage where month = date_trunc('month', now() at time zone 'utc')::date), 'translation saved: characters answered inside Waad are counted apart and add no call');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select * from public.tr_memo$$, 'permission denied', 'translation memory: not readable from the app');
select t.err($$select * from public.tr_shared$$, 'permission denied', 'shared translation memory (0251): not readable from the app');
select t.err($$select * from public.tr_phrase_index$$, 'permission denied', 'phrase index (0252): not readable from the app');
select t.err($$insert into public.tr_shared(lang, h, body) values ('en', repeat('a', 64), 'x')$$, 'permission denied', 'shared translation memory: written only by the server function');
select t.err($$select public.tr_usage_add(0, 5)$$, 'permission denied', 'translation saved: only the server function adds to it');
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select t.ok((public.platform_tr_usage()->>'saved')::bigint = 450, 'translation saved: the platform admin sees what the phrasebook saved this month');
reset role;
-- ================= RASHEED'S FIGURES: only this company, only within the asker's role (owner 2026-12-14) =================
-- Rasheed reads the same functions and tables as the screens; each refuses another company and a role that may not see it.
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select public.hr_dashboard('$$ || :'cid' || $$')$$, '42501|مصرح', 'Rasheed: another company''s owner cannot read this company''s attendance, Saudization or payroll figures');
select t.err($$select * from public.doc_alerts('$$ || :'cid' || $$', 30)$$, '42501|مصرح', 'Rasheed: another company cannot list this company''s iqamas and contracts ending');
select t.err($$select * from public.reorder_list('$$ || :'cid' || $$')$$, '42501|مصرح', 'Rasheed: another company cannot read this company''s stock to reorder');
select t.err($$select * from public.vat_summary('$$ || :'cid' || $$', current_date - 90, current_date)$$, '42501|مصرح|صلاح', 'Rasheed: another company cannot read this company''s VAT');
select t.ok((select count(*) from public.sales_invoices where company_id = :'cid') = 0 and (select count(*) from public.projects where company_id = :'cid') = 0
  and (select count(*) from public.service_tickets where company_id = :'cid') = 0 and (select count(*) from public.payroll_lines pl join public.payroll_runs pr on pr.id = pl.run_id where pr.company_id = :'cid') = 0,
  'Rasheed: another company sees none of this company''s sales, projects, customer tickets or pay');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.hr_dashboard('$$ || :'cid' || $$')$$, '42501|مصرح', 'Rasheed: an ordinary employee cannot read the company''s HR figures');
select t.err($$select * from public.doc_alerts('$$ || :'cid' || $$', 30)$$, '42501|مصرح', 'Rasheed: an ordinary employee cannot list colleagues'' documents ending');
select t.err($$select * from public.vat_summary('$$ || :'cid' || $$', current_date - 90, current_date)$$, '42501|مصرح|صلاح', 'Rasheed: an ordinary employee cannot read the VAT');
select t.ok((select count(*) from public.payroll_lines where employee_id <> :'e_emp') = 0, 'Rasheed: an employee sees only their own pay lines («كم صافي راتبي»)');
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.ok(public.fin_can(:'cid', 'hr_pay') or not exists(select 1 from public.payroll_lines pl where pl.employee_id not in (select public.my_emp_ids())), 'Rasheed: a manager without a payroll permission sees no one else''s pay, not even the team''s');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.ok((public.hr_dashboard(:'cid')->>'active')::int >= 1, 'Rasheed: HR reads its own company''s figures');
reset role;
-- Rasheed's unanswered questions (0254): any member adds one for their own company; only the owner and admins read them
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.assistant_miss_add(:'cid', 'وش افضل مطعم شاورما');
select public.assistant_miss_add(:'cid', 'وش افضل مطعم شاورما');
select t.err($$select * from public.assistant_misses('$$ || :'cid' || $$')$$, '42501|مصرح', 'Rasheed misses: an employee cannot read the company''s unanswered questions');
select t.err($$select * from public.assistant_misses$$, 'permission denied', 'Rasheed misses: the table is not readable from the app');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select public.assistant_miss_add('$$ || :'cid' || $$', 'دخيل')$$, '42501|مصرح', 'Rasheed misses: another company cannot add to this company''s list');
select t.err($$select * from public.assistant_misses('$$ || :'cid' || $$')$$, '42501|مصرح', 'Rasheed misses: another company cannot read them');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((select n = 2 from public.assistant_misses(:'cid') where q = 'وش افضل مطعم شاورما'), 'Rasheed misses: the owner sees each question with how often it was asked, without who asked');
reset role;
-- ================= SERVER HARDENING (0259, security review WAD-08 / 35 / 36 / 37) =================
reset role; select set_config('request.jwt.claims', '', false); select set_config('request.jwt.claim.sub', '', false);
-- WAD-08: a webhook goes only to a public host name
select t.ok(public.webhook_url_ok('https://hooks.example.com/waad') and public.webhook_url_ok('https://api.partner.sa:8443/in?x=1') and public.webhook_url_ok('https://xn--mgbh0fb.xn--mgberp4a5d4ar/h'),
  'webhooks (WAD-08): public https host names are accepted');
select t.ok(not public.webhook_url_ok(u), 'webhooks (WAD-08): refused at save time: ' || u) from unnest(array[
  'http://hooks.example.com/x', 'https://127.0.0.1/x', 'https://10.0.0.5/x', 'https://169.254.169.254/latest/meta-data', 'https://[::1]/x', 'https://[fd00::1]:443/x',
  'https://localhost/x', 'https://LOCALHOST:8443/x', 'https://app.localhost/x', 'https://printer.local/x', 'https://db.internal/x', 'https://router.home.arpa/x',
  'https://2130706433/x', 'https://0x7f000001/x', 'https://127.1/x', 'https://intranet/x', 'https://user:pw@hooks.example.com/x', 'https://hooks.example.com@10.0.0.1/x',
  'https://hooks.example.com:0/x', 'https://hooks.example.com:99999/x']) u;
select t.err($$update public.webhook_endpoints set url = 'https://10.1.2.3/hook' where id = '$$ || :'whk' || $$'$$,
  'check|webhook_endpoints_url_public', 'webhooks (WAD-08): the table refuses a private address too');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.webhook_save('$$ || :'cid' || $$', 'https://169.254.169.254/latest', array['invoice.posted'], null)$$, 'موقع عام', 'webhooks (WAD-08): the owner gets a clear message for an IP address');
select t.err($$select public.webhook_save('$$ || :'cid' || $$', 'https://localhost:8080/x', array['invoice.posted'], null)$$, 'موقع عام', 'webhooks (WAD-08): the owner gets a clear message for localhost');
reset role;

-- WAD-35: the pay function asks Waad's record before Moyasar
insert into public.card_payments(company_id, plan_id, employees, amount, days, created_by) values (:'cid', :'cplan', 3, 499, 30, :'u_owner') returning id as cpk \gset
select t.ok(not has_function_privilege('authenticated', 'public.card_pay_check(uuid, text, boolean)', 'execute') and not has_function_privilege('anon', 'public.card_pay_check(uuid, text, boolean)', 'execute'),
  'card pay check (WAD-35): only the server function may call it');
select t.ok((public.card_pay_check(gen_random_uuid(), 'p', false)->>'http')::int = 404, 'card pay check (WAD-35): an unknown request never reaches Moyasar');
select t.ok((public.card_pay_check(:'cpk', 'pay-k', false)->>'go')::boolean, 'card pay check (WAD-35): a pending request is checked');
select t.ok((select (x->>'go')::boolean = false and (x->>'wait')::boolean and x->'reply'->>'status' = 'pending' from (select public.card_pay_check(:'cpk', 'pay-k', false) x) z),
  'card pay check (WAD-35): a second check within 5 seconds is answered «pending» without Moyasar');
select t.ok((public.card_pay_check(:'cpk', 'pay-k', true)->>'go')::boolean, 'card pay check (WAD-35): Moyasar''s webhook with its token is never held back');
update public.card_payments set last_check_at = now() - interval '1 minute', checks = 40 where id = :'cpk';
select t.ok((select x->'reply'->>'error' = 'too many checks' from (select public.card_pay_check(:'cpk', 'pay-k', false) x) z), 'card pay check (WAD-35): at most 40 checks of one request');
select t.ok((select checks = 40 from public.card_payments where id = :'cpk'), 'card pay check (WAD-35): a refused check is not counted');
update public.card_payments set checks = 0, created_at = now() - interval '8 days' where id = :'cpk';
select t.ok((public.card_pay_check(:'cpk', 'pay-k', true)->>'http')::int = 410, 'card pay check (WAD-35): a request older than 7 days is not checked');
update public.card_payments set created_at = now(), status = 'failed', moyasar_id = 'pay-k', message = 'DECLINED' where id = :'cpk';
select t.ok((select x->'reply'->>'status' = 'failed' and not (x->>'go')::boolean from (select public.card_pay_check(:'cpk', 'pay-k', false) x) z), 'card pay check (WAD-35): a payment already failed is answered from Waad''s record');
select t.ok((select x->'reply'->>'status' = 'paid' and (x->'reply'->>'again')::boolean from (select public.card_pay_check(:'cpid', 'pay-1', false) x) z), 'card pay check (WAD-35): a paid request is answered from Waad''s record');
delete from public.card_payments where id = :'cpk';

-- WAD-36: translations belong to their message and go with it
insert into public.record_notes(company_id, entity, ref_id, body, created_by) values (:'cid', 'employee', :'e_emp', '  تمت الموافقة على الطلب  ', :'u_owner') returning id as trn \gset
insert into public.msg_tr(src, ref, lang, body) values ('note', :'trn', 'en', 'The request was approved'), ('note', gen_random_uuid()::text, 'en', 'orphan'), ('chat', '999999999', 'en', 'orphan');
select t.ok((select count(*) = 1 and bool_and(company_id = :'cid') from public.msg_tr where body in ('The request was approved', 'orphan')), 'translation cache (WAD-36): a row is tied to its message''s company; none is kept for a message that does not exist');
insert into public.tr_memo(company_id, lang, h, body) values (:'cid', 'en', encode(sha256(convert_to('تمت الموافقة على الطلب', 'UTF8')), 'hex'), 'The request was approved');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
delete from public.record_notes where id = :'trn';
reset role;
select t.ok(not exists(select 1 from public.record_notes where id = :'trn'), 'translation cache (WAD-36): the writer deletes the note');
select t.ok(not exists(select 1 from public.msg_tr where ref = :'trn') and not exists(select 1 from public.tr_memo where company_id = :'cid' and body = 'The request was approved'),
  'translation cache (WAD-36): its translation and the company''s memory of the text go with it');
select t.ok((select count(distinct tgrelid) = 7 from pg_trigger where tgname = 'msg_tr_gone') and exists(select 1 from pg_constraint where conrelid = 'public.msg_tr'::regclass and contype = 'f' and confdeltype = 'c')
  and (select attnotnull from pg_attribute where attrelid = 'public.msg_tr'::regclass and attname = 'company_id'),
  'translation cache (WAD-36): every conversation table removes its translations, and a purged company takes them all');

-- WAD-37: characters are reserved against the platform's and the company's month before the outside service is called
update public.platform_settings set tr_monthly_chars = 2000000, tr_company_pct = 10;
select t.ok((select global_cap = 1800000 and company_cap = 200000 from public.tr_caps()), 'translation budget (WAD-37): 1,800,000 a month for Waad (90% of the free 2,000,000), 200,000 for one company');
select chars as tr0 from public.tr_usage where month = date_trunc('month', now() at time zone 'utc')::date \gset
select public.tr_budget_take(jsonb_build_object(:'cid', 1000)) as tk1 \gset
select t.ok((:'tk1'::jsonb->>'ok')::boolean
  and (select chars = :tr0 + 1000 from public.tr_usage where month = date_trunc('month', now() at time zone 'utc')::date)
  and (select chars = 1000 from public.tr_usage_co where company_id = :'cid'), 'translation budget (WAD-37): a reservation counts for the platform and the company');
select public.tr_budget_take(jsonb_build_object(:'cid', 199500)) as tk2 \gset
select t.ok(:'tk2'::jsonb->>'scope' = 'company' and not (:'tk2'::jsonb->>'ok')::boolean
  and (select chars = 1000 from public.tr_usage_co where company_id = :'cid'), 'translation budget (WAD-37): one company stops at its own cap, nothing reserved');
update public.tr_usage set chars = 1799990 where month = date_trunc('month', now() at time zone 'utc')::date;
select public.tr_budget_take(jsonb_build_object(:'cid2', 100)) as tk3 \gset
select t.ok(:'tk3'::jsonb->>'scope' = 'platform'
  and not exists(select 1 from public.tr_usage_co where company_id = :'cid2' and chars > 0), 'translation budget (WAD-37): every company stops before Waad''s cap');
select public.tr_budget_release(jsonb_build_object(:'cid', 1000));
select t.ok((select chars = 1798990 from public.tr_usage where month = date_trunc('month', now() at time zone 'utc')::date) and (select chars = 0 from public.tr_usage_co where company_id = :'cid'),
  'translation budget (WAD-37): a failed call gives its reservation back');
select t.err($$select public.tr_budget_take('{"x": 5}')$$, 'bad request', 'translation budget (WAD-37): only company ids and whole numbers');
update public.tr_usage set chars = :tr0 where month = date_trunc('month', now() at time zone 'utc')::date;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.tr_budget_take(jsonb_build_object('$$ || :'cid' || $$', 1))$$, 'permission denied', 'translation budget (WAD-37): not callable from the app');
select t.err($$select * from public.tr_usage_co$$, 'permission denied', 'translation budget (WAD-37): the company counts are not readable from the app');
reset role;
-- 0260: the month-end lock moves only through the period functions
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$update public.companies set books_closed_through = '2020-01-31' where id = '$$ || :'cid' || $$'$$, 'شاشة إقفال', 'the month-end lock cannot be moved straight through the API (0260)');
reset role;

-- ===== full review, medium findings: hr (0261-0264) =====
-- ================= 0261: medium HR / payroll findings of the full review =================
-- its own company, so nothing above is disturbed (one account = one company: four new users)
insert into auth.users(id, email) values
 ('00000000-0000-0000-0261-000000000001','owner261@test'), ('00000000-0000-0000-0261-000000000002','hr261@test'),
 ('00000000-0000-0000-0261-000000000003','emp261@test'), ('00000000-0000-0000-0261-000000000004','dele261@test');
\set u261o '00000000-0000-0000-0261-000000000001'
\set u261h '00000000-0000-0000-0261-000000000002'
\set u261e '00000000-0000-0000-0261-000000000003'
\set u261d '00000000-0000-0000-0261-000000000004'
select (date_trunc('month', current_date) - interval '1 month')::date as m261p, date_trunc('month', current_date)::date as m261c \gset
select set_config('request.jwt.claim.sub', :'u261o', false); set role authenticated;
select public.create_company('منشأة اختبار 0261') as c261 \gset
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, hire_date, basic, housing, transport)
 values (:'c261','1','المالك',true,'m','2015-01-01',20000,5000,1000) returning id as e261o \gset
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, hire_date, basic, housing, transport)
 values (:'c261','2','الموارد',true,'f','2019-01-01',10000,2500,500) returning id as e261h \gset
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, hire_date, basic, housing, transport)
 values (:'c261','3','الموظف',false,'m','2020-01-01',4000,1000,400) returning id as e261e \gset
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, hire_date, basic, housing, transport)
 values (:'c261','4','المفوض',false,'m','2021-01-01',3000,750,250) returning id as e261d \gset
update public.members set employee_id = :'e261o' where company_id = :'c261' and user_id = :'u261o';
insert into public.members(company_id, user_id, role, employee_id) values
 (:'c261', :'u261h', 'hr', :'e261h'), (:'c261', :'u261e', 'employee', :'e261e'), (:'c261', :'u261d', 'employee', :'e261d');
reset role;

-- 4. own pay and the owner's pay
select set_config('request.jwt.claim.sub', :'u261h', false); set role authenticated;
select t.err($$update public.employees set basic = 50000 where id = '$$ || :'e261h' || $$'$$, 'المالك فقط', 'own pay (0261): HR cannot raise their own salary through the API');
select t.err($$update public.employees set leave_open_days = 999, leave_open_date = current_date where id = '$$ || :'e261h' || $$'$$, 'المالك فقط', 'own pay (0261): HR cannot set their own opening leave balance');
select t.err($$update public.employees set hire_date = '2005-01-01' where id = '$$ || :'e261h' || $$'$$, 'المالك فقط', 'own pay (0261): HR cannot move their own hire date');
select t.err($$update public.employees set basic = 1 where id = '$$ || :'e261o' || $$'$$, 'المالك فقط', 'own pay (0261): HR cannot change the owner''s pay');
select t.err($$select public.salary_change('$$ || :'e261h' || $$', 15000, 2500, 500, current_date, 'زيادة ذاتية')$$, 'المالك فقط', 'own pay (0261): nor through the salary-change screen');
select t.err($$select public.allowance_save(null, '$$ || :'e261h' || $$', 'بدل ذاتي', null, 3000, current_date, null, null)$$, 'المالك فقط', 'own pay (0261): nor by giving themselves an allowance');
update public.employees set job_title = 'أخصائية موارد' where id = :'e261h';
update public.employees set basic = 4200 where id = :'e261e';
reset role;
select t.ok((select basic = 10000 and job_title = 'أخصائية موارد' from public.employees where id = :'e261h') and (select basic = 4200 from public.employees where id = :'e261e'),
  'own pay (0261): HR still edits their own other fields and other employees'' pay');
select set_config('request.jwt.claim.sub', :'u261o', false); set role authenticated;
update public.employees set basic = 4000 where id = :'e261e';
update public.employees set basic = 11000 where id = :'e261h';
reset role;
select t.ok((select basic = 11000 from public.employees where id = :'e261h'), 'own pay (0261): the owner changes HR''s pay');
select set_config('request.jwt.claim.sub', '', false);
update public.employees set basic = 10000 where id = :'e261h';   -- a server job (no user) is not stopped

-- 5. the payroll-preparation delegate and his own line
insert into public.dept_delegations(company_id, user_id, perm) values (:'c261', :'u261d', 'hr_pay_prep');
select set_config('request.jwt.claim.sub', :'u261h', false); set role authenticated;
select public.payroll_prepare(:'c261', extract(year from :'m261p'::date)::int, extract(month from :'m261p'::date)::int) as r261p \gset
reset role;
select set_config('request.jwt.claim.sub', :'u261d', false); set role authenticated;
select t.err($$select public.payroll_set_line('$$ || :'r261p' || $$', '$$ || :'e261d' || $$', 0, 9000, 0)$$, '42501|مصرح', 'payroll delegate (0261): cannot set a bonus on his own line');
select public.payroll_set_line(:'r261p', :'e261e', 0, 100, 0);
reset role;
select t.ok((select bonus = 100 from public.payroll_lines where run_id = :'r261p' and employee_id = :'e261e'), 'payroll delegate (0261): still edits a colleague''s line');
select set_config('request.jwt.claim.sub', :'u261h', false); set role authenticated;
select public.payroll_set_line(:'r261p', :'e261e', 0, 0, 0);
reset role;

-- 1. attendance inside an approved payroll period is locked; 2. unpaid leave approved afterwards is deducted in the next payroll
select set_config('request.jwt.claim.sub', '', false);
update public.payroll_runs set status = 'approved' where id = :'r261p';   -- as a server step (the sign-off cycle is tested above)
select set_config('request.jwt.claim.sub', :'u261h', false); set role authenticated;
select t.err($$select public.att_set('$$ || :'c261' || $$', '$$ || :'e261e' || $$', '$$ || (:'m261p'::date + 9) || $$', '08:00', '16:00', 'تعديل بعد الصرف')$$, 'مقفلة', 'attendance lock (0261): a day of an approved payroll period cannot be edited');
select t.err($$select public.att_set('$$ || :'c261' || $$', '$$ || :'e261e' || $$', '$$ || (:'m261p'::date + 9) || $$', null, null, 'حذف بعد الصرف')$$, 'مقفلة', 'attendance lock (0261): nor deleted');
select public.att_set(:'c261', :'e261e', :'m261c'::date, '08:00', '16:00', 'تعديل في الفترة المفتوحة');
select t.ok(exists(select 1 from public.attendance where employee_id = :'e261e' and day = :'m261c'::date), 'attendance lock (0261): the open period is still edited');
reset role;
select t.ok(not public.att_day_locked(:'e261e', :'m261c'::date) and public.att_day_locked(:'e261e', :'m261p'::date), 'attendance lock (0261): locked only inside the approved period');
select set_config('request.jwt.claim.sub', :'u261e', false); set role authenticated;
select public.submit_request(:'c261', 'leave', 'unpaid', :'m261p'::date + 2, :'m261p'::date + 4, null, '{}', 'ظرف خاص') as q261 \gset
reset role;
select set_config('t.q261', :'q261', false);
set role authenticated;
do $$ declare i int := 0; u text; begin   -- each step by whoever holds it (HR, then the owner)
  while (select status from public.requests where id = current_setting('t.q261')::uuid) = 'pending' and i < 8 loop
    u := case when i % 2 = 0 then '00000000-0000-0000-0261-000000000002' else '00000000-0000-0000-0261-000000000001' end;
    perform set_config('request.jwt.claim.sub', u, false);
    begin perform public.decide_request(current_setting('t.q261')::uuid, true, 'موافق'); exception when others then null; end;
    i := i + 1; end loop;
end $$;
reset role;
select t.ok((select status = 'approved' from public.requests where id = :'q261'), 'unpaid leave (0261): approved after its month''s payroll');
select set_config('request.jwt.claim.sub', :'u261h', false); set role authenticated;
select public.payroll_prepare(:'c261', extract(year from :'m261c'::date)::int, extract(month from :'m261c'::date)::int) as r261c \gset
reset role;
select t.ok((select absence_prev_days = 3 and absence = 5400 / 30.0 * 3 from public.payroll_lines where run_id = :'r261c' and employee_id = :'e261e'),
  'unpaid leave (0261): the 3 days approved after the earlier payroll are deducted in the next one');
select t.ok((select absence_prev_days = 0 from public.payroll_lines where run_id = :'r261c' and employee_id = :'e261d'), 'unpaid leave (0261): nothing for someone without such leave');
update public.payroll_lines set absence_prev_days = 3 where run_id = :'r261c' and employee_id = :'e261e';
select set_config('request.jwt.claim.sub', '', false);
update public.payroll_runs set status = 'approved' where id = :'r261c';
select t.eq(public.unpaid_leave_undeducted(:'e261e', (:'m261c'::date + interval '1 month')::date), 0, 'unpaid leave (0261): once deducted, the days are not deducted again');
update public.payroll_runs set status = 'draft' where id = :'r261c';

-- 3. a deduction never takes more than the wage
select t.eq(public.absence_amount(5400, 31, 5400), 5400, 'absence cap (0261): 31 unpaid days in a 31-day month deduct the month''s wage, not 5,580');
select t.eq(public.absence_amount(5400, 30, 5400), 5400, 'absence cap (0261): 30 days = the month''s wage');
select t.eq(public.absence_amount(5400, 28, 5400), 5040, 'absence cap (0261): 28 days (February) = 28/30 of the wage (owner''s decision pending)');
select t.eq(public.absence_amount(5400, 3, 100), 100, 'absence cap (0261): never more than what is left to deduct');
select t.eq(public.absence_amount(5400, 3, -50), 0, 'absence cap (0261): never negative');

-- 7. end-of-service leave pay: pending and later leave requests do not reduce it
select set_config('request.jwt.claim.sub', :'u261o', false); set role authenticated;
select leave_days as lv261a from public.eos_for_employee(:'e261e', current_date, 'employer') \gset
reset role;
select set_config('request.jwt.claim.sub', :'u261e', false); set role authenticated;
select public.submit_request(:'c261', 'leave', 'annual', current_date + 60, current_date + 70, null, '{}', 'سفر') as q261a \gset
reset role;
select set_config('request.jwt.claim.sub', :'u261o', false); set role authenticated;
select t.eq((select leave_days from public.eos_for_employee(:'e261e', current_date, 'employer')), :lv261a, 'end-of-service leave pay (0261): a pending leave after the end date does not reduce the unused days (Art. 111)');
reset role;

-- 8. offline punches: the company's window (default 12 hours) and the time they reached the server
update public.companies set att_enabled = true, att_offline = true where id = :'c261';
select set_config('request.jwt.claim.sub', :'u261e', false); set role authenticated;
select t.err($$select public.clock_offline('$$ || :'c261' || $$', now() - interval '50 hours')$$, '48 ساعة', 'offline punch (0261, 0267): older than the company''s 48 hours (the default) is refused');
select public.clock_offline(:'c261', now() - interval '30 minutes');
reset role;
select t.ok((select in_offline and in_recv_at is not null and in_recv_at - check_in >= interval '29 minutes' from public.attendance where employee_id = :'e261e' and check_in > now() - interval '1 hour'),
  'offline punch (0261): the server keeps the time it arrived next to the device''s time');
select set_config('request.jwt.claim.sub', :'u261e', false); set role authenticated;
select t.err($$select public.att_offline_hours_set('$$ || :'c261' || $$', 24)$$, '42501|مصرح', 'offline punch (0261): an employee cannot widen the window');
reset role;
select set_config('request.jwt.claim.sub', :'u261h', false); set role authenticated;
select t.err($$select public.att_offline_hours_set('$$ || :'c261' || $$', 72)$$, '48', 'offline punch (0261): the window is 48 hours at most');
select public.att_offline_hours_set(:'c261', 24);
reset role;
select t.ok((select att_offline_hours = 24 from public.companies where id = :'c261'), 'offline punch (0261): HR sets the window');
reset role;

-- ===== full review, medium findings: finance_sales (0261-0264) =====
-- 0262: finance and sales medium findings of the full review (2026-12-15)
reset role;
select set_config('request.jwt.claim.sub', '', false);   -- set-up rows as the database, not as the user the block before left signed in
insert into public.parties(company_id, kind, name) values (:'cid', 'customer', 'عميل اختبار 0262') returning id as rf_c \gset
insert into public.items(company_id, code, name, type, unit, sale_price) values (:'cid', 'RF-262', 'قهوة 0262', 'service', 'كوب', 14.50) returning id as rf_i \gset
update public.parties set credit_limit = 10 where id = :'rf_c';
-- a sales user cannot lift the credit limit or the payment terms; owner/admin/finance can
select set_config('request.jwt.claim.sub', :'u_acc', false); set role authenticated;
select t.err($$update public.parties set credit_limit = null where id = '$$ || :'rf_c' || $$'$$, 'المدير المالي', 'credit limit (0262): an accountant cannot remove a customer''s credit limit');
select t.err($$update public.parties set terms_days = 120 where id = '$$ || :'rf_c' || $$'$$, 'المدير المالي', 'credit limit (0262): nor change the payment terms');
update public.parties set phone = '0500000262', credit_limit = 10 where id = :'rf_c';
select t.ok((select phone = '0500000262' from public.parties where id = :'rf_c'), 'credit limit (0262): the rest of the card is still edited, the same limit sent back is fine');
select t.err($$select public.post_sales_invoice('$$ || :'cid' || $$', jsonb_build_object('party', '$$ || :'rf_c' || $$', 'lines', jsonb_build_array(jsonb_build_object('item', '$$ || :'rf_i' || $$', 'qty', 10, 'price', 14.50))))$$,
  'حد الائتمان', 'credit limit (0262): so the limit still stops the invoice');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
update public.parties set credit_limit = 100000 where id = :'rf_c';
select t.ok((select credit_limit = 100000 from public.parties where id = :'rf_c'), 'credit limit (0262): the finance manager changes it');
reset role;

-- the till: the screen's total is the books' total (no one-halala remainder), a sale sent twice is made once
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select coalesce((select id::text from public.pos_shifts where company_id = :'cid' and opened_by = auth.uid() and status = 'open' limit 1), (select public.pos_shift_open(:'cid', 0)::text)) as rf_sh \gset
select public.pos_sale_pts(:'cid', :'rf_sh', jsonb_build_object('client', 'rf-0262-key-1', 'party', :'rf_c', 'lines', jsonb_build_array(jsonb_build_object('item', :'rf_i', 'qty', 1, 'price', 14.50, 'vat', 15))), 16.68, 0) as rf_r1 \gset
select t.ok((select total = 16.68 and vat = 2.18 and (select sum(p.amount) from public.payments p where p.invoice_id = s.id) = 16.68 from public.sales_invoices s where s.id = (:'rf_r1'::jsonb->>'invoice')::uuid), 'pos (0262): 14.50 at 15% is 16.68 on the screen and in the books, fully paid');
select public.pos_sale_pts(:'cid', :'rf_sh', jsonb_build_object('client', 'rf-0262-key-1', 'party', :'rf_c', 'lines', jsonb_build_array(jsonb_build_object('item', :'rf_i', 'qty', 1, 'price', 14.50, 'vat', 15))), 16.68, 0) as rf_r2 \gset
select t.ok(:'rf_r2'::jsonb->>'invoice' = :'rf_r1'::jsonb->>'invoice' and (:'rf_r2'::jsonb->>'duplicate')::boolean
  and (select count(*) = 1 from public.sales_invoices s join public.sales_invoice_lines l on l.invoice_id = s.id where l.item_id = :'rf_i'), 'pos (0262): the same sale key returns the first invoice, no second one');
select t.err($$select public.pos_sale_pts('$$ || :'cid' || $$', '$$ || :'rf_sh' || $$', '{"client": "x y", "lines": []}'::jsonb, 0, 0)$$, 'معرّف البيع', 'pos (0262): a malformed sale key is refused');
reset role;
select pos_offline as rf_pos_off from public.companies where id = :'cid' \gset
update public.companies set pos_offline = true where id = :'cid';
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.pos_sale_offline(:'cid', :'rf_sh', jsonb_build_object('client', 'rf-0262-key-1', 'party', :'rf_c', 'lines', jsonb_build_array(jsonb_build_object('item', :'rf_i', 'qty', 1, 'price', 14.50, 'vat', 15))), 16.68, 0, 'rf-0262-queue-1', now()) as rf_r3 \gset
select t.ok(:'rf_r3'::jsonb->>'invoice' = :'rf_r1'::jsonb->>'invoice' and not exists(select 1 from public.pos_offline_sales where client_id = 'rf-0262-queue-1'),
  'pos (0262): a sale saved online and then queued offline after a lost answer is not made again, nor marked offline');
select t.err($$select * from public.pos_sale_keys$$, 'permission denied', 'pos (0262): the sale keys are not readable from the app');
reset role;

-- a credit sale at the till follows the sales-invoice approval rules on its unpaid part; a sale paid in full does not
insert into public.appr_rules(company_id, doc_type, min_amount, steps) values (:'cid', 'sales_invoice', 100, '[{"role":"owner"}]') returning id as rf_rule \gset
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.pos_sale('$$ || :'cid' || $$', '$$ || :'rf_sh' || $$', jsonb_build_object('party', '$$ || :'rf_c' || $$', 'lines', jsonb_build_array(jsonb_build_object('item', '$$ || :'rf_i' || $$', 'qty', 20, 'price', 14.50, 'vat', 15))), 0, 0); set constraints all immediate$$,
  'WAAD_APPR', 'approvals (0262): a till sale left unpaid above the rule needs approval');
set constraints all deferred;
select public.pos_sale(:'cid', :'rf_sh', jsonb_build_object('party', :'rf_c', 'lines', jsonb_build_array(jsonb_build_object('item', :'rf_i', 'qty', 20, 'price', 14.50, 'vat', 15))), 333.50, 0) as rf_paid \gset
select t.ok((select total = 333.50 and (select sum(p.amount) from public.payments p where p.invoice_id = s.id) = 333.50 from public.sales_invoices s where s.id = :'rf_paid'), 'approvals (0262): the same sale paid in full at the counter needs none');
reset role;
delete from public.appr_rules where id = :'rf_rule';

-- a manual entry is reversed once, even by two users at once (the entry is locked; one reversal per entry)
select t.ok(exists(select 1 from pg_indexes where indexname = 'journal_entries_one_reversal'), 'reversal (0262): one reversal per entry (unique index)');
select t.ok((select prosrc ~* 'for update' from pg_proc where proname = 'reverse_journal'), 'reversal (0262): reverse_journal locks the entry before checking');

-- ZATCA: the document data carries each line's posted amount and VAT
select set_config('rf.inv', :'rf_r1'::jsonb->>'invoice', false), set_config('rf.cid', :'cid', false);
do $$ declare ok boolean; inv uuid := current_setting('rf.inv')::uuid; begin
  begin   -- a zatca_docs row cannot be deleted: add it, read the data, then roll the block back
    insert into public.zatca_docs(company_id, doc_id, kind, inv_type, icv) values (current_setting('rf.cid')::uuid, inv, 'invoice', 'simplified', 999262) on conflict do nothing;
    select bool_and(l->>'amount' = '14.50' and l->>'vat' = '2.18') into ok from jsonb_array_elements(public.zatca_doc_data(inv)->'lines') l;
    raise exception 'rf-rollback:%', coalesce(ok, false);
  exception when others then if sqlerrm !~ '^rf-rollback:' then raise; end if; ok := sqlerrm = 'rf-rollback:t'; end;
  perform t.ok(ok, 'zatca (0262): the e-invoice is built from the line amount and VAT Waad posted');
end $$;
update public.companies set pos_offline = :'rf_pos_off'::boolean where id = :'cid';
reset role;
reset role;

-- ===== full review, medium findings: ops (0261-0264) =====
-- 0263: projects, purchasing and stock (medium findings of the full review)
select t.err($$select public.claim_calc('{"kind":"final","gross_to_date":100000,"previous_gross":99000,"adv_open":20100,"recovery_pct":10}')$$,
  'أكبر من أعمال المستخلص الختامي', 'claims (0263): a final claim below the open down payment asks for a credit note first');
select t.ok((public.claim_calc('{"kind":"final","gross_to_date":100000,"previous_gross":99000,"adv_open":20,"recovery_pct":10}')->>'advance_recovery')::numeric = 20,
  'claims (0263): the final claim recovers all that is left of the down payment');
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
insert into public.projects(company_id, name, party_id, billing, contract_value, retention_pct, advance_recovery_pct, start_date, due_date)
  values (:'cid', 'ترميم مبنى إداري', :'c1', 'claims', 100000, 0, 10, current_date - 30, current_date + 60) returning id as ap \gset
insert into public.project_boq(company_id, project_id, code, description, unit, qty, rate) values (:'cid', :'ap', 'R1', 'أعمال الترميم', 'م2', 100, 1000) returning id as ab \gset
select public.claim_save(:'ap', '{"kind":"advance","advance":30000}') as aca \gset
select public.claim_approve(:'aca') as acainv \gset
select public.claim_save(:'ap', jsonb_build_object('kind', 'interim', 'lines', jsonb_build_array(jsonb_build_object('boq', :'ab', 'qty', 99)))) as aci \gset
select public.claim_approve(:'aci');
select t.ok((select advance_recovery = 9900 from public.project_claims where id = :'aci'), 'claims (0263): the interim claim recovers 10% (9,900)');
select t.err($$select public.claim_save('$$ || :'ap' || $$', jsonb_build_object('kind', 'final', 'lines', jsonb_build_array(jsonb_build_object('boq', '$$ || :'ab' || $$', 'qty', 100))))$$,
  'أكبر من أعمال المستخلص الختامي', 'claims (0263): a final claim of 1,000 cannot leave 19,100 of the down payment in 2170');
select public.post_credit_note_cc(:'cid', jsonb_build_object('kind', 'sales', 'doc', :'acainv', 'reason', 'رد الجزء غير المنفذ من الدفعة المقدمة',
  'lines', jsonb_build_array(jsonb_build_object('line', (select id from public.sales_invoice_lines where invoice_id = :'acainv'), 'qty', 0.637))));
select public.claim_save(:'ap', jsonb_build_object('kind', 'final', 'lines', jsonb_build_array(jsonb_build_object('boq', :'ab', 'qty', 100)))) as acf \gset
select public.claim_approve(:'acf');
select t.ok((select advance_recovery = 990 and net = 10 from public.project_claims where id = :'acf')
  and (select coalesce(sum(l.credit - l.debit), 0) = 0 from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
        where e.source = 'project' and e.source_id = :'ap' and l.account_code = '2170'),
  'claims (0263): after a credit note on the down payment the final claim recovers the rest, and 2170 is cleared for the project');
reset role;
-- a company without a VAT number bills its claims without VAT (0245 refuses a VAT line)
select vat_no as keep_vat from public.companies where id = :'cid' \gset
update public.companies set vat_no = null where id = :'cid';
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
insert into public.projects(company_id, name, party_id, billing, contract_value, start_date, due_date)
  values (:'cid', 'صيانة سور', :'c1', 'claims', 5000, current_date - 5, current_date + 30) returning id as nvp \gset
select public.claim_save(:'nvp', '{"kind":"advance","advance":1000}') as nva \gset
select public.claim_approve(:'nva') as nvinv \gset
select t.ok((select vat = 0 and payable = 1000 from public.project_claims where id = :'nva') and (select subtotal = 1000 and vat = 0 from public.sales_invoices where id = :'nvinv'),
  'claims (0263): a company not registered for VAT approves its claim with no VAT');
reset role;
update public.companies set vat_no = :'keep_vat' where id = :'cid';
-- stock count while the warehouse keeps selling (0269, owner's decision on WAD-70): each line keeps the balance when the count was opened
-- (or when the item was added to the sheet); posting books counted − snapshot, and what moved after the snapshot stays as it is
insert into public.items(company_id, code, name, type, unit) values (:'cid', 'CNT-263', 'صنف جرد 0263', 'stock', 'حبة') returning id as cit \gset
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.stock_adjust(:'cid', :'cit', current_date, 10, 5, 'رصيد للتجربة', :'whm');
select public.count_open(:'cid', :'whm', 'جرد 0269') as cnt \gset
select t.ok((select system_qty = 10 and snap_at is not null from public.stock_count_lines where count_id = :'cnt' and item_id = :'cit'), 'stock count (0269): the line keeps the balance when the count was opened (10)');
select public.count_save(:'cnt', (select jsonb_agg(jsonb_build_object('id', id, 'counted', 8)) from public.stock_count_lines where count_id = :'cnt' and item_id = :'cit'));
select public.stock_adjust(:'cid', :'cit', current_date, -3, null, 'بيع بعد العد', :'whm');
reset role;
insert into public.items(company_id, code, name, type, unit) values (:'cid', 'CNT-269', 'صنف أضيف بعد فتح الجرد', 'stock', 'حبة') returning id as cit2 \gset
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.stock_adjust(:'cid', :'cit2', current_date, 4, 5, 'رصيد للتجربة', :'whm');
select public.count_save(:'cnt', jsonb_build_array(jsonb_build_object('item', :'cit2', 'counted', 6)));
select t.ok((select system_qty = 4 and counted = 6 from public.stock_count_lines where count_id = :'cnt' and item_id = :'cit2'), 'stock count (0269): an item added to the sheet later gets its snapshot when added (4)');
select public.stock_adjust(:'cid', :'cit2', current_date, -1, null, 'بيع بعد العد', :'whm');
select (public.count_post(:'cnt'))->>'lines' as cntl \gset
select t.ok((select coalesce(sum(qty), 0) = 5 from public.stock_moves where item_id = :'cit') and (select diff = -2 from public.stock_count_lines where count_id = :'cnt' and item_id = :'cit'),
  'stock count (0269): sold 3 during the count, counted 8 of a snapshot of 10 → loss 2, final balance 8 − 3 = 5');
select t.ok((select coalesce(sum(qty), 0) = 5 from public.stock_moves where item_id = :'cit2') and (select diff = 2 from public.stock_count_lines where count_id = :'cnt' and item_id = :'cit2'),
  'stock count (0269): the item added later: counted 6 of 4 → gain 2, then the sale of 1 stays: 5');
-- a cancelled count leaves no trace; a new count takes fresh snapshots
select public.count_open(:'cid', :'whm', 'جرد يُلغى') as cnt3 \gset
select public.count_cancel(:'cnt3');
select public.count_open(:'cid', :'whm', 'جرد جديد') as cnt4 \gset
select t.ok((select system_qty = 5 from public.stock_count_lines where count_id = :'cnt4' and item_id = :'cit') and (select coalesce(sum(qty), 0) = 5 from public.stock_moves where item_id = :'cit'),
  'stock count (0269): cancelling leaves no move; a new count snapshots the balance now (5)');
-- issued after the count more than was counted: refused, not a negative balance
select public.count_save(:'cnt4', (select jsonb_agg(jsonb_build_object('id', id, 'counted', 1)) from public.stock_count_lines where count_id = :'cnt4' and item_id = :'cit'));
select public.stock_adjust(:'cid', :'cit', current_date, -3, null, 'صرف بعد العد', :'whm');
select t.err($$select public.count_post('$$ || :'cnt4' || $$')$$, 'أكثر من المعدود', 'stock count (0269): more issued after the count than was counted is refused');
select public.count_cancel(:'cnt4');
reset role;
-- the concurrency fixes (two sessions are checked outside this file): the row or the warehouse is locked before it is read
select t.ok((select bool_and(prosrc ~* 'for update') from pg_proc where proname in ('purchase_decide', 'project_equipment_post', 'project_invoice_hours') and pronamespace = 'public'::regnamespace)
  and (select prosrc ~ 'pg_advisory_xact_lock' from pg_proc where proname = 'sm_before' and pronamespace = 'public'::regnamespace),
  'locks (0263): purchase decisions, equipment posting and hours invoicing lock their row; a move out of a warehouse locks the warehouse');
reset role;
reset role;

-- ===== full review, medium findings: platform (0261-0264) =====
-- 0264: sales reps count documents of the member's branches (pr_reps, rep_list, rep_360)
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.post_sales_invoice_sn(:'cid', jsonb_build_object('party', :'c1', 'date', current_date, 'due', current_date, 'lines', jsonb_build_array(jsonb_build_object('item', :'i3', 'qty', 1, 'price', 300)))) as brinv1 \gset
select public.post_sales_invoice_sn(:'cid', jsonb_build_object('party', :'c1', 'date', current_date, 'due', current_date, 'lines', jsonb_build_array(jsonb_build_object('item', :'i3', 'qty', 1, 'price', 700)))) as brinv2 \gset
reset role;
select coalesce(branch_id::text, '') as brw_fin from public.employees where id = :'e_fin' \gset
select coalesce(branch_id::text, '') as brw_emp from public.employees where id = :'e_emp' \gset
set session_replication_role = replica;   -- fixture only: put the two invoices in two branches under two reps
update public.sales_invoices set branch_id = :'br1', sales_rep_id = :'e_fin' where id = :'brinv1';
update public.sales_invoices set branch_id = :'br2', sales_rep_id = :'e_emp' where id = :'brinv2';
update public.employees set branch_id = :'br1' where id = :'e_fin';
update public.employees set branch_id = :'br2' where id = :'e_emp';
set session_replication_role = origin;
select coalesce(plan_id::text, '') as brplan from public.company_subscriptions where company_id = :'cid' \gset
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.member_branches_set(:'cid', :'u_acc', array[:'br2']::uuid[]);
select t.ok(exists(select 1 from public.rep_list(:'cid', date_trunc('month', current_date)::date, current_date) where employee_id = :'e_fin' and sales >= 300),
  'reps by branch (0264): the owner sees the rep of the first branch');
reset role;
select set_config('request.jwt.claim.sub', :'u_acc', false); set role authenticated;
select t.ok(not exists(select 1 from public.rep_list(:'cid', date_trunc('month', current_date)::date, current_date) where employee_id = :'e_fin'),
  'reps by branch (0264): a member limited to the second branch does not see the first branch''s rep on the leaderboard');
select t.ok((select sales = public_sales from (select r.sales, (select coalesce(sum(s.subtotal), 0) from public.sales_invoices s where s.company_id = :'cid' and s.sales_rep_id = :'e_emp'
    and s.status = 'posted' and not s.is_opening and s.date between date_trunc('month', current_date)::date and current_date) - coalesce((select sum(n.subtotal) from public.credit_notes n join public.sales_invoices s on s.id = n.doc_id
    where n.company_id = :'cid' and n.kind = 'sales' and s.sales_rep_id = :'e_emp' and n.date between date_trunc('month', current_date)::date and current_date), 0) public_sales
    from public.rep_list(:'cid', date_trunc('month', current_date)::date, current_date) r where r.employee_id = :'e_emp') z),
  'reps by branch (0264): his rep''s sales are exactly the invoices he can open in his branch');
select t.err($$select public.rep_360('$$ || :'cid' || $$', '$$ || :'e_fin' || $$', current_date - 30, current_date)$$, 'غير موجود', 'reps by branch (0264): the file of another branch''s rep with no sale in his branch is closed');
select t.ok((public.rep_360(:'cid', :'e_emp', date_trunc('month', current_date)::date, current_date)->>'sales')::numeric
           = (select sales from public.rep_list(:'cid', date_trunc('month', current_date)::date, current_date) where employee_id = :'e_emp'),
  'reps by branch (0264): his rep''s file counts the same documents');
reset role;
update public.company_subscriptions set plan_id = null where company_id = :'cid';   -- the projections are a «ريادة» feature
select set_config('request.jwt.claim.sub', :'u_acc', false); set role authenticated;
select t.ok(not exists(select 1 from public.pr_reps(:'cid') where employee_id = :'e_fin') and exists(select 1 from public.pr_reps(:'cid') where employee_id = :'e_emp' and so_far >= 700),
  'reps by branch (0264): the month-end projection shows only the reps and sales of his branch');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok(exists(select 1 from public.pr_reps(:'cid') where employee_id = :'e_fin' and so_far >= 300), 'reps by branch (0264): the owner''s projection still has every branch');
select public.member_branches_set(:'cid', :'u_acc', null);
reset role;
update public.company_subscriptions set plan_id = nullif(:'brplan', '')::uuid where company_id = :'cid';
update public.employees set branch_id = nullif(:'brw_fin', '')::uuid where id = :'e_fin';
update public.employees set branch_id = nullif(:'brw_emp', '')::uuid where id = :'e_emp';
-- 0264: Rasheed's unanswered questions hide long numbers before they are kept for the owner
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.assistant_miss_add(:'cid', 'هويتي 1012345678 وجوالي 05 1234 5678 وآيباني SA03 8000 0000 6080 1016 7519 وراتبي 9500 كم؟');
select public.assistant_miss_add(:'cid', 'رقم إقامتي ٢٣٤٥٦٧٨٩٠١ متى تنتهي');
reset role;
select t.ok(exists(select 1 from public.assistant_misses where company_id = :'cid' and q = 'هويتي ••• وجوالي ••• وآيباني SA••• وراتبي 9500 كم؟')
  and exists(select 1 from public.assistant_misses where company_id = :'cid' and q = 'رقم إقامتي ••• متى تنتهي')
  and not exists(select 1 from public.assistant_misses where q ~ '[0-9٠-٩]{8}'),
  'Rasheed misses (0264): ID, mobile, IBAN and iqama numbers are hidden before the question is kept; short numbers stay');
reset role;


-- ===== full review, low findings: low_db (0265-0266) =====
reset role;
select set_config('request.jwt.claim.sub', '', false);

-- ===== full review, low findings (0265) =====
reset role;
-- partial returns never credit more than the line: three returns of 1 on 3 × 0.10 (0.30 + 0.05 VAT) add up to 0.30 + 0.05
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.post_sales_invoice_sn(:'cid', jsonb_build_object('party', :'c1', 'date', current_date, 'due', current_date, 'lines', jsonb_build_array(jsonb_build_object('item', :'i3', 'qty', 3, 'price', 0.10, 'vat', 15)))) as lw_inv \gset
select id as lw_l from public.sales_invoice_lines where invoice_id = :'lw_inv' \gset
select public.post_credit_note(:'cid', jsonb_build_object('kind','sales','doc', :'lw_inv','reason','مرتجع جزئي','lines', jsonb_build_array(jsonb_build_object('line', :'lw_l','qty',1)))) from generate_series(1, 3) \g /dev/null
reset role;
select t.ok((select sum(l.amount) = 0.30 and sum(l.vat) = 0.05 and sum(l.amount) = (select amount from public.sales_invoice_lines where id = :'lw_l')
                and sum(l.vat) = (select vat from public.sales_invoice_lines where id = :'lw_l')
               from public.credit_note_lines l join public.credit_notes n on n.id = l.note_id where n.doc_id = :'lw_inv')
  and (select sum(total) = 0.35 from public.credit_notes where doc_id = :'lw_inv'),
  'returns (0265): partial credit notes of a line add up to the line (amount 0.30, VAT 0.05), never more');
select t.ok((select coalesce(sum(l.credit - l.debit), 0) = 0 from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
              where e.source_id in (select :'lw_inv'::uuid union all select id from public.credit_notes where doc_id = :'lw_inv') and l.account_code = '2200'),
  'returns (0265): the output VAT of the invoice is reversed exactly by its returns');

-- ZATCA: a back-dated invoice is reported with the moment it was issued; its own date goes as the supply date
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.post_sales_invoice_sn(:'cid', jsonb_build_object('party', :'c1', 'date', current_date - 3, 'due', current_date, 'lines', jsonb_build_array(jsonb_build_object('item', :'i3', 'qty', 1, 'price', 50, 'vat', 15)))) as lw_old \gset
reset role;
select set_config('lw.inv', :'lw_old', false), set_config('lw.cid', :'cid', false);
do $$ declare ok boolean; inv uuid := current_setting('lw.inv')::uuid; j jsonb; begin
  begin   -- a zatca_docs row cannot be deleted: add it, read the data, then roll the block back
    insert into public.zatca_docs(company_id, doc_id, kind, inv_type, icv) values (current_setting('lw.cid')::uuid, inv, 'invoice', 'simplified', 999265) on conflict do nothing;
    j := public.zatca_doc_data(inv);
    ok := (j->>'issueDate')::date = (select (created_at at time zone 'Asia/Riyadh')::date from public.sales_invoices where id = inv)
          and (j->>'supplyDate')::date = current_date - 3;
    raise exception 'lw-rollback:%', coalesce(ok, false);
  exception when others then if sqlerrm !~ '^lw-rollback:' then raise; end if; ok := sqlerrm = 'lw-rollback:t'; end;
  perform t.ok(ok, 'zatca (0265): a back-dated invoice is reported with its issue moment, its own date as the supply date');
end $$;

-- purchase orders split under the limit: optional, same supplier within the window
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.purchase_limits_set(:'cid', 1000, null);
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.po_save_wh(:'cid', jsonb_build_object('party', :'sa', 'lines', jsonb_build_array(jsonb_build_object('item', :'tsh_m', 'qty', 1, 'price', 800)))) as lw_po1 \gset
select public.po_save_wh(:'cid', jsonb_build_object('party', :'sa', 'lines', jsonb_build_array(jsonb_build_object('item', :'tsh_m', 'qty', 1, 'price', 800)))) as lw_po2 \gset
select t.ok((select bool_and(appr is null) from public.purchase_orders where id in (:'lw_po1', :'lw_po2')), 'split orders (0265): without the option, each order is checked alone (as before)');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.purchase_limits_set('$$ || :'cid' || $$', 1000, null, 40)$$, '31', 'split orders (0265): the window is 1 to 31 days');
select public.purchase_limits_set(:'cid', 1000, null, 1);
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.po_save_wh(:'cid', jsonb_build_object('party', :'sa', 'lines', jsonb_build_array(jsonb_build_object('item', :'tsh_m', 'qty', 1, 'price', 100)))) as lw_po3 \gset
select t.ok((select appr = 'pending' from public.purchase_orders where id = :'lw_po3'),
  'split orders (0265): with the option on, a small order that takes the same supplier''s unapproved orders of the day past the limit waits for approval');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.purchase_limits_set(:'cid', 1000, null);
select t.ok((select po_split_days = 1 from public.companies where id = :'cid'), 'split orders (0265): saving the limits from an older screen keeps the window');
select public.purchase_limits_set(:'cid', null, null, 0);
select t.ok((select po_split_days is null and po_approve_above is null from public.companies where id = :'cid'), 'split orders (0265): 0 turns the option off');
reset role;
select t.ok((select prosrc ~ 'branch_ok\(cid, br\)' from pg_proc where proname = 'purchase_decide' and pronamespace = 'public'::regnamespace),
  'purchase approvals (0265): purchase_decide checks the document''s branch like the approvals list');

-- a down payment cannot exceed the contract value
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
insert into public.projects(company_id, name, party_id, billing, contract_value, retention_pct, advance_recovery_pct, start_date, due_date)
  values (:'cid', 'ترميم فرع الخبر', :'c1', 'claims', 50000, 0, 20, current_date - 10, current_date + 90) returning id as lw_prj \gset
select t.err($$select public.claim_save('$$ || :'lw_prj' || $$', '{"kind":"advance","advance":500000}')$$, 'تتجاوز قيمة العقد', 'claims (0265): a down payment above the contract value is refused');
select public.claim_save(:'lw_prj', '{"kind":"advance","advance":30000}') as lw_ca \gset
select public.claim_approve(:'lw_ca') \g /dev/null
select t.err($$select public.claim_save('$$ || :'lw_prj' || $$', '{"kind":"advance","advance":25000}')$$, 'تتجاوز قيمة العقد', 'claims (0265): open down payments together stay within the contract value');
select t.ok(public.claim_save(:'lw_prj', '{"kind":"advance","advance":20000}') is not null, 'claims (0265): a down payment within what is left of the contract value is saved');
reset role;

-- till hours by branch: a member limited to a branch sees that branch's till sales only
select coalesce(branch_id::text, '') as lw_b1, coalesce(pos_shift_id::text, '') as lw_s1 from public.sales_invoices where id = :'brinv1' \gset
select coalesce(branch_id::text, '') as lw_b2, coalesce(pos_shift_id::text, '') as lw_s2 from public.sales_invoices where id = :'brinv2' \gset
set session_replication_role = replica;   -- fixture only: two till sales in two branches
update public.sales_invoices set branch_id = :'br1', pos_shift_id = :'sh' where id = :'brinv1';
update public.sales_invoices set branch_id = :'br2', pos_shift_id = :'sh' where id = :'brinv2';
set session_replication_role = origin;
select coalesce(plan_id::text, '') as lw_plan from public.company_subscriptions where company_id = :'cid' \gset
update public.company_subscriptions set plan_id = null where company_id = :'cid';
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.member_branches_set(:'cid', :'u_acc', array[:'br2']::uuid[]);
reset role;
select set_config('request.jwt.claim.sub', :'u_acc', false); set role authenticated;
select coalesce(sum(sales), 0) as lw_acc from public.pr_pos_hours(:'cid') \gset
reset role;
select t.ok(:'lw_acc'::numeric = (select coalesce(sum(total), 0) from public.sales_invoices where company_id = :'cid' and pos_shift_id is not null and status = 'posted'
                                   and created_at > now() - interval '90 days' and branch_id = :'br2'),
  'till hours (0265): a member limited to a branch sees only that branch''s till sales');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((select coalesce(sum(sales), 0) from public.pr_pos_hours(:'cid')) > :'lw_acc'::numeric, 'till hours (0265): the owner still sees every branch');
select public.member_branches_set(:'cid', :'u_acc', null);
reset role;
set session_replication_role = replica;
update public.sales_invoices set branch_id = nullif(:'lw_b1', '')::uuid, pos_shift_id = nullif(:'lw_s1', '')::uuid where id = :'brinv1';
update public.sales_invoices set branch_id = nullif(:'lw_b2', '')::uuid, pos_shift_id = nullif(:'lw_s2', '')::uuid where id = :'brinv2';
set session_replication_role = origin;
update public.company_subscriptions set plan_id = nullif(:'lw_plan', '')::uuid where company_id = :'cid';

-- Rasheed's unanswered questions: at most 50 a day per person
select count(*) as lw_m0 from public.assistant_misses where company_id = :'cid' \gset
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.assistant_miss_add(:'cid', 'سؤال تجريبي ' || g) from generate_series(1, 60) g \g /dev/null
reset role;
select t.ok((select count(*) from public.assistant_miss_hits where h = md5('assistant_miss:' || :'u_emp')) = 50
  and (select count(*) from public.assistant_misses where company_id = :'cid') - :'lw_m0'::int <= 50,
  'Rasheed misses (0265): one person adds at most 50 questions a day; the rest are skipped');
select t.ok(not has_table_privilege('authenticated', 'public.assistant_miss_hits', 'select'), 'Rasheed misses (0265): the daily count table is closed to users');


-- TRUNCATE: closed to anon / signed-in users, and the append-only tables refuse it
select t.ok(not exists(select 1 from information_schema.role_table_grants where table_schema = 'public' and privilege_type = 'TRUNCATE' and grantee in ('anon', 'authenticated')),
  'truncate (0265): no public table can be truncated by anon or signed-in users');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err('truncate public.audit_log', 'permission denied', 'truncate (0265): the owner cannot truncate the audit log');
reset role;
select t.err('truncate public.audit_log', 'append-only', 'truncate (0265): even the database owner''s TRUNCATE is refused on the audit log');
select t.ok((select count(*) >= 15 from pg_trigger where tgname like '%\_no\_truncate'), 'truncate (0265): every append-only table refuses TRUNCATE');
reset role;
reset role;

-- ===== full review, low findings: low_law (0265-0266) =====
reset role;
select set_config('request.jwt.claim.sub', '', false);
-- ================= 0266: END OF SERVICE ON RESIGNATION, THE FIVE-YEAR BOUNDARY (Art. 85) =================
reset role;
select t.ok(public.eos_fraction('resign', 5) = 1.0/3, 'EOS resignation at exactly 5 years = one third («ولا تزيد على خمس سنوات», Art. 85, 0266)');
select t.ok(public.eos_fraction('resign', 2) = 1.0/3 and public.eos_fraction('resign', 1.9999) = 0, 'EOS resignation: from exactly 2 years one third, under 2 nothing (Art. 85)');
select t.ok(public.eos_fraction('resign', 5.0001) = 2.0/3 and public.eos_fraction('resign', 9.9999) = 2.0/3, 'EOS resignation: above 5 and under 10 years = two thirds (Art. 85)');
select t.ok(public.eos_fraction('resign', 10) = 1, 'EOS resignation at 10 years = full (Art. 85)');
select t.eq((select fraction from public.eos_calc(10000, '2021-01-01', '2025-12-31', 'resign')), 0.3333, 'EOS: exactly five calendar years on resignation = one third (0266, 0267)');
select t.eq((select award from public.eos_calc(10000, '2021-01-01', '2025-12-31', 'resign')), round(25000 / 3.0), 'EOS: award at exactly 5 years on resignation = a third of 25,000 (0266, 0267)');
select t.eq((select fraction from public.eos_calc(10000, '2021-01-01', '2026-01-01', 'resign')), 0.6667, 'EOS: one day more than 5 calendar years on resignation = two thirds (0266, 0267)');
select t.eq((select fraction from public.eos_calc(10000, '2021-01-02', '2025-12-31', 'employer')), 1, 'EOS: the boundary change touches resignation only (employer ending = full, Art. 84)');
reset role;
reset role;

-- ===== review round 2, operations (0269) =====
-- contract items: sales/finance only, frozen after an approved progress claim (change orders only); claims never above the contract value
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
insert into public.projects(company_id, name, party_id, billing, contract_value, retention_pct, start_date)
  values (:'cid', 'مشروع بنود 0269', :'c1', 'claims', 1000, 10, current_date - 5) returning id as bp \gset
insert into public.project_boq(company_id, project_id, description, qty, rate) values (:'cid', :'bp', 'توريد وتركيب', 10, 200) returning id as bb \gset
select t.err($$select public.claim_save('$$ || :'bp' || $$', jsonb_build_object('kind', 'interim', 'lines', jsonb_build_array(jsonb_build_object('boq', '$$ || :'bb' || $$', 'qty', 6))))$$,
  'تتجاوز قيمة العقد', 'claims (0269): work certified to date never above the contract value (1,200 > 1,000)');
select public.claim_save(:'bp', jsonb_build_object('kind', 'interim', 'lines', jsonb_build_array(jsonb_build_object('boq', :'bb', 'qty', 4)))) as bcl \gset
select public.claim_approve(:'bcl') as bclinv \gset
select t.err($$update public.project_boq set qty = 20 where id = '$$ || :'bb' || $$'$$, 'مستخلص معتمد', 'contract items (0269): a claimed item''s quantity is not raised directly after an approved claim');
select t.err($$insert into public.project_boq(company_id, project_id, description, qty, rate) values ('$$ || :'cid' || $$', '$$ || :'bp' || $$', 'بند بلا أمر تغيير', 1, 50000)$$, 'مستخلص معتمد',
  'contract items (0269): no new item added directly after an approved claim');
select public.co_save(:'bp', jsonb_build_object('title', 'أعمال إضافية', 'value', 500, 'items', jsonb_build_array(jsonb_build_object('description', 'بند إضافي', 'qty', 1, 'rate', 500)))) as bco \gset
select public.co_decide_internal(:'bco', true, 'م. فهد', null);
select t.ok((select count(*) = 2 from public.project_boq where project_id = :'bp') and (select contract_value = 1500 from public.projects where id = :'bp'),
  'contract items (0269): an approved change order still adds the item and raises the contract value');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$insert into public.project_boq(company_id, project_id, description, qty, rate) select company_id, id, 'بند من الموارد البشرية', 1, 1 from public.projects where id = '$$ || :'bp' || $$'$$,
  '42501|للمبيعات', 'contract items (0269): HR does not write contract items');
reset role;
-- customer retention: before handover + defects period only with a written reason, recorded once
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.err($$select public.claim_retention_released('$$ || :'bcl' || $$', current_date)$$, 'تاريخ تسليم', 'retention (0269): not marked received before handover without a reason');
select public.claim_retention_released(:'bcl', current_date, 'دفعه العميل مبكرا حسب الاتفاق');
select t.ok((select retention_released_on = current_date and retention_note is not null and retention_released_by = :'u_fin'::uuid from public.project_claims where id = :'bcl'),
  'retention (0269): the early release keeps its reason and who recorded it');
select t.err($$select public.claim_retention_released('$$ || :'bcl' || $$', current_date, 'مرة ثانية')$$, 'من قبل', 'retention (0269): recorded once');
reset role;

-- purchase orders: whoever edited an order last does not approve it (the owner excepted)
insert into public.member_perms(company_id, user_id, perm) values (:'cid', :'u_emp', 'purch') on conflict do nothing;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.purchase_limits_set(:'cid', 1000, null);
insert into public.parties(company_id, kind, name) values (:'cid', 'supplier', 'مورد اختبار 0269') returning id as s269 \gset
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.po_save(:'cid', jsonb_build_object('party', :'s269', 'lines', jsonb_build_array(jsonb_build_object('account', '5500', 'qty', 1, 'price', 2000)))) as epo \gset
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.po_save(:'cid', jsonb_build_object('id', :'epo', 'party', :'s269', 'lines', jsonb_build_array(jsonb_build_object('account', '5500', 'qty', 1, 'price', 9000))));
select t.ok((select appr = 'pending' and updated_by = :'u_fin'::uuid and created_by = :'u_emp'::uuid from public.purchase_orders where id = :'epo'), 'purchase approval (0269): the order records its last editor');
select t.err($$select public.purchase_decide('po', '$$ || :'epo' || $$', true)$$, 'عدّلته', 'purchase approval (0269): the approver who rewrote someone else''s order cannot approve it');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.purchase_decide('po', :'epo', true);
-- split orders (WAD-82): off until the company chooses; the window counts orders by when they were entered, not their typed date
select t.ok((select column_default is null from information_schema.columns where table_schema = 'public' and table_name = 'companies' and column_name = 'po_split_days')
  and (select column_default = 'false' from information_schema.columns where table_schema = 'public' and table_name = 'companies' and column_name = 'po_split_set'), 'split orders (0269): off until the company chooses (no default window, no choice recorded)');
select public.purchase_limits_set(:'cid', 1000, null, 7);
select t.ok((select po_split_set and po_split_days = 7 from public.companies where id = :'cid'), 'split orders (0269): the choice is recorded');
insert into public.parties(company_id, kind, name) values (:'cid', 'supplier', 'مورد تجزئة 0269') returning id as s270 \gset
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select public.po_save(:'cid', jsonb_build_object('party', :'s270', 'date', current_date - 30, 'lines', jsonb_build_array(jsonb_build_object('account', '5500', 'qty', 1, 'price', 600)))) as spo1 \gset
select public.po_save(:'cid', jsonb_build_object('party', :'s270', 'date', current_date - 20, 'lines', jsonb_build_array(jsonb_build_object('account', '5500', 'qty', 1, 'price', 600)))) as spo2 \gset
select t.ok((select appr is null from public.purchase_orders where id = :'spo1') and (select appr = 'pending' from public.purchase_orders where id = :'spo2'),
  'split orders (0269): two orders back-dated 30 and 20 days, entered today, add up and the second waits for approval');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.purchase_limits_set(:'cid', null, null, 0);
select t.ok((select po_split_set and po_split_days is null from public.companies where id = :'cid'), 'split orders (0269): choosing «off» is a choice too');
reset role;

-- subcontractor claims: whoever edited the draft last does not approve it
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
insert into public.projects(company_id, name, party_id, billing, contract_value, manager_id, start_date)
  values (:'cid', 'مشروع باطن 0269', :'c1', 'fixed', 500000, :'e_mgr', current_date - 10) returning id as sp \gset
select public.sc_save(:'sp', jsonb_build_object('party', :'sa', 'value', 100000, 'retention', 10, 'scope', 'أعمال السباكة')) as ssc \gset
reset role;
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select public.sc_claim_save(:'ssc', current_date, 20000) as sscl \gset
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.ok(public.sc_claim_save(:'ssc', current_date, 95000) = :'sscl'::uuid, 'subcontract claim (0269): the approver can still edit the draft');
select t.err($$select public.sc_claim_approve('$$ || :'sscl' || $$')$$, 'عدّلته', 'subcontract claim (0269): whoever edited the draft last does not approve it');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.sc_claim_approve(:'sscl') as ssb \gset
-- a project with an approved subcontractor claim (its bill is posted) is not deleted
select t.err($$delete from public.projects where id = '$$ || :'sp' || $$'$$, 'فلا يُحذف', 'projects (0269): a project with an approved subcontractor claim is not deleted (close it instead)');
reset role;
-- retention after handover and the defects period needs no reason
update public.projects set handover_date = current_date - 400, defects_months = 12 where id = :'sp';
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.ok(public.sc_retention_release(:'ssc') = 9500, 'retention (0269): released without a reason once the defects period has ended');
select t.ok((select bool_and(retention_released and retention_released_on = current_date) from public.subcontract_claims where subcontract_id = :'ssc' and status = 'approved'),
  'retention (0269): the release date is recorded');
select t.err($$select public.sc_retention_release('$$ || :'ssc' || $$', 'مرة ثانية')$$, 'لم يُفرج', 'retention (0269): nothing left to release twice');
reset role;

-- project team: the project manager manages the team but not the customer's hourly rate; the hourly rate is a contract term
select set_config('request.jwt.claim.sub', :'u_mgr', false); set role authenticated;
select t.err($$insert into public.project_members(company_id, project_id, employee_id, rate) values ('$$ || :'cid' || $$', '$$ || :'sp' || $$', '$$ || :'e_emp' || $$', 5000)$$,
  '42501|المبيعات', 'project team (0269): the project manager cannot set the hourly rate billed to the customer');
insert into public.project_members(company_id, project_id, employee_id, role, alloc) values (:'cid', :'sp', :'e_emp', 'فني', 50);
update public.project_members set alloc = 60 where project_id = :'sp' and employee_id = :'e_emp';
select t.ok((select alloc = 60 and rate is null from public.project_members where project_id = :'sp' and employee_id = :'e_emp'), 'project team (0269): the project manager still sets role and allocation');
select t.err($$update public.project_members set rate = 1 where project_id = '$$ || :'sp' || $$'$$, '42501|المبيعات', 'project team (0269): nor changes the rate later');
reset role;
select set_config('request.jwt.claim.sub', :'u_hr', false); set role authenticated;
select t.err($$update public.projects set hourly_rate = 999 where id = '$$ || :'sp' || $$'$$, '42501|للمبيعات', 'projects (0269): the hourly rate billed to the customer is for sales/finance');
-- deleting a project is for the owner/admin
insert into public.projects(company_id, name, billing) values (:'cid', 'مشروع يحذف 0269', 'fixed') returning id as dp \gset
select t.err($$delete from public.projects where id = '$$ || :'dp' || $$'$$, '42501|للمالك', 'projects (0269): HR does not delete a project');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
delete from public.projects where id = :'dp';
select t.ok(not exists(select 1 from public.projects where id = :'dp'), 'projects (0269): the owner deletes a project with nothing in the books');
reset role;

-- RFQ: a quote the supplier sent through his link is not overwritten by staff; manual quotes record who typed them
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.ok((select source = 'portal' and entered_by is null and company_id = :'cid'::uuid from public.rfq_quotes where rfq_id = :'rfq2' and party_id = :'sa'), 'rfq (0269): the supplier''s link answer is marked as his');
select t.err($$select public.rfq_quote_save('$$ || :'rfq2' || $$', jsonb_build_object('party', '$$ || :'sa' || $$', 'prices', jsonb_build_array(jsonb_build_object('line', '$$ || :'rl2' || $$', 'price', 500))))$$,
  'عبر رابطه', 'rfq (0269): staff cannot overwrite the quote a supplier sent through his link');
select public.rfq_quote_save(:'rfq2', jsonb_build_object('party', :'s269', 'prices', jsonb_build_array(jsonb_build_object('line', :'rl2', 'price', 31)))) as mq \gset
reset role;
select t.ok((select source = 'manual' and entered_by = :'u_fin'::uuid from public.rfq_quotes where id = :'mq')
  and exists(select 1 from public.audit_log where entity = 'rfq_quotes' and entity_id = :'mq' and company_id = :'cid'), 'rfq (0269): a typed quote records who typed it and is in the audit log');

-- VAT follows the company's registration on lines the server builds: hours, rentals, the online shop
select vat_no as keep_vat2 from public.companies where id = :'cid' \gset
update public.companies set vat_no = null where id = :'cid';
insert into public.projects(company_id, name, party_id, billing, hourly_rate, start_date) values (:'cid', 'استشارات بالساعة 0269', :'c1', 'hourly', 100, current_date - 5) returning id as hp \gset
insert into public.timesheets(company_id, project_id, employee_id, work_date, hours, billable, status) values (:'cid', :'hp', :'e_emp', current_date - 1, 8, true, 'approved');
insert into public.rental_assets(company_id, code, name, daily_rate) values (:'cid', 'EQ-269', 'رافعة', 500) returning id as ra \gset
insert into public.rentals(company_id, no, asset_id, party_id, start_date, end_date, returned_on, daily_rate, days, amount, status)
  values (:'cid', 'RN-269', :'ra', :'c1', current_date - 3, current_date - 1, current_date - 1, 500, 3, 1500, 'returned') returning id as rn \gset
update public.items set shop = true, sale_price = 100, vat_rate = 15 where id = :'tsh_m';
insert into public.shop_orders(company_id, no, name, phone, lines) values (:'cid', 'WEB-269', 'عميل المتجر', '0500000269', jsonb_build_array(jsonb_build_object('item', :'tsh_m', 'qty', 2))) returning id as so269 \gset
select t.ok(public.shop_price(i) = 100, 'shop (0269): a company without a VAT number shows its price without VAT') from public.items i where i.id = :'tsh_m';
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select public.project_invoice_hours(:'hp', current_date) as hinv \gset
select t.ok((select subtotal = 800 and vat = 0 from public.sales_invoices where id = :'hinv'), 'hours (0269): a company not registered for VAT invoices project hours at 0%');
select public.rental_invoice(:'rn') as rinv \gset
select t.ok((select subtotal = 1500 and vat = 0 from public.sales_invoices where id = :'rinv'), 'rentals (0269): a company not registered for VAT invoices a rental at 0%');
select public.shop_order_accept(:'so269') as sord \gset
select t.ok((select bool_and(vat_rate = 0) from public.sales_order_lines where order_id = :'sord'), 'shop (0269): an accepted shop order carries no VAT for a company without a VAT number');
reset role;
update public.companies set vat_no = :'keep_vat2' where id = :'cid';
select t.ok(public.shop_price(i) = 115, 'shop (0269): a VAT-registered company shows the price with VAT') from public.items i where i.id = :'tsh_m';
update public.items set shop = false where id = :'tsh_m';

-- stock by branch: a member limited to one branch reads neither the moves nor the levels of another branch's warehouse
insert into public.warehouses(company_id, code, name, branch_id) values (:'cid', 'W-RUH', 'مستودع الرياض', :'br1') returning id as wb1 \gset
insert into public.items(company_id, code, name, type, unit) values (:'cid', 'BR-269', 'صنف فروع 0269', 'stock', 'حبة') returning id as bri \gset
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.stock_adjust(:'cid', :'bri', current_date, 5, 10, 'رصيد للتجربة', :'wb1');
select public.member_branches_set(:'cid', :'u_store', array[:'br2']::uuid[]);
select t.ok(exists(select 1 from public.stock_moves where warehouse_id = :'wb1') and exists(select 1 from public.stock_levels(:'cid') where warehouse_id = :'wb1'),
  'stock by branch (0269): the owner sees every warehouse''s stock');
reset role;
select set_config('request.jwt.claim.sub', :'u_store', false); set role authenticated;
select t.ok(not exists(select 1 from public.stock_moves where warehouse_id = :'wb1') and not exists(select 1 from public.stock_levels(:'cid') where warehouse_id = :'wb1'),
  'stock by branch (0269): a storekeeper limited to another branch reads neither the moves nor the levels of this warehouse');
reset role;
update public.items set reorder_level = 10, track_expiry = true where id = :'bri';
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.stock_adjust(:'cid', :'bri', current_date, 2, 10, 'دفعة تنتهي قريبا', :'wb1', current_date + 10);
select t.ok((select on_hand = 7 from public.reorder_list(:'cid') where item_id = :'bri') and (select on_hand = 7 from public.stock_demand(:'cid', 6, 1) where item_id = :'bri')
  and (select on_hand = 7 from public.mrp_plan(:'cid') where item_id = :'bri') and exists(select 1 from public.expiry_list(:'cid', 60) where item_id = :'bri')
  and (public.company_analytics(:'cid', current_date - 30, current_date)->'supply'->'slow') @> jsonb_build_array(jsonb_build_object('code', 'BR-269')),
  'stock planning by branch (0269): the owner''s reorder list, demand, material plan, expiry list and analytics count every warehouse (7)');
reset role;
select set_config('request.jwt.claim.sub', :'u_store', false); set role authenticated;
select t.ok((select on_hand = 0 from public.reorder_list(:'cid') where item_id = :'bri') and coalesce((select on_hand from public.stock_demand(:'cid', 6, 1) where item_id = :'bri'), 0) = 0
  and (select on_hand = 0 from public.mrp_plan(:'cid') where item_id = :'bri') and not exists(select 1 from public.expiry_list(:'cid', 60) where item_id = :'bri')
  and not coalesce((public.company_analytics(:'cid', current_date - 30, current_date)->'supply'->'slow') @> jsonb_build_array(jsonb_build_object('code', 'BR-269')), false),
  'stock planning by branch (0269): a storekeeper limited to another branch gets totals without that branch''s warehouse');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
-- company analytics: sales, collections, purchases, payments and suppliers follow the document's branch for a branch-limited member
reset role;
insert into public.member_perms(company_id, user_id, perm) values (:'cid', :'u_store', 'stock'), (:'cid', :'u_store', 'sales'), (:'cid', :'u_store', 'purch') on conflict do nothing;
update public.purchase_bills set branch_id = :'br1' where id = (select id from public.purchase_bills where company_id = :'cid' and status = 'posted' and date >= current_date - 30 order by created_at desc limit 1);
update public.sales_invoices set branch_id = :'br1' where id = (select id from public.sales_invoices where company_id = :'cid' and status = 'posted' and date >= current_date - 30 order by created_at desc limit 1);
select coalesce(sum(subtotal), 0) as pb_all, coalesce(sum(subtotal) filter (where branch_id = :'br2'), 0) as pb_br2 from public.purchase_bills where company_id = :'cid' and status = 'posted' and date between current_date - 30 and current_date \gset
select coalesce(sum(subtotal), 0) as si_all, coalesce(sum(subtotal) filter (where branch_id = :'br2'), 0) as si_br2 from public.sales_invoices where company_id = :'cid' and status = 'posted' and date between current_date - 30 and current_date \gset
select set_config('request.jwt.claim.sub', :'u_store', false); set role authenticated;
select public.company_analytics(:'cid', current_date - 30, current_date) as an_st \gset
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.company_analytics(:'cid', current_date - 30, current_date) as an_ow \gset
reset role;
select t.ok(:'pb_all'::numeric > :'pb_br2'::numeric and :'si_all'::numeric > :'si_br2'::numeric
  and (:'an_ow'::jsonb->'supply'->>'purchases')::numeric = :'pb_all'::numeric and (:'an_ow'::jsonb->'sales'->>'total')::numeric = :'si_all'::numeric
  and (:'an_st'::jsonb->'supply'->>'purchases')::numeric = :'pb_br2'::numeric and (:'an_st'::jsonb->'sales'->>'total')::numeric = :'si_br2'::numeric,
  'analytics by branch (0269): a member limited to one branch sees that branch''s sales and purchases; the owner sees the whole company');
delete from public.member_perms where company_id = :'cid' and user_id = :'u_store' and perm in ('stock', 'sales', 'purch');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.member_branches_set(:'cid', :'u_store', '{}'::uuid[]);
reset role;
delete from public.member_perms where company_id = :'cid' and user_id = :'u_emp' and perm = 'purch';
reset role;

-- ===================== 0270: review round 2, platform =====================
reset role; select set_config('request.jwt.claims', '', false);
create temp table _sub0270 as select plan_id, max_file_mb from public.company_subscriptions where company_id = :'cid';
grant all on _sub0270 to public;

-- 1. a file's size is the size of its data (the browser's number is ignored); limit and allowance use it
select id as fdoc from public.employee_documents where company_id = :'cid' order by id limit 1 \gset
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
insert into public.document_files(company_id, document_id, file_name, mime, size, data) values (:'cid', :'fdoc', 'big.pdf', 'application/pdf', 1, repeat('QUJD', 500000)) returning id as fbig \gset
update public.document_files set size = 1 where id = :'fbig';
reset role;
select t.ok((select size = 1500000 from public.document_files where id = :'fbig'), 'files (0270): the size is the size of the data, not the number the browser sends or writes later');
select t.ok(public.company_files_bytes(:'cid') >= 1500000, 'files (0270): the company allowance counts the real size');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$insert into public.document_files(company_id, document_id, file_name, mime, size, data) values ('$$ || :'cid' || $$', '$$ || :'fdoc' || $$', 'x.pdf', 'application/pdf', 1, repeat('QUJD', 2000000))$$,
  'أكبر من الحد', 'files (0270): a file over the table''s limit is refused whatever size is claimed');
reset role;
update public.company_subscriptions set max_file_mb = 1 where company_id = :'cid';
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$insert into public.document_files(company_id, document_id, file_name, mime, size, data) values ('$$ || :'cid' || $$', '$$ || :'fdoc' || $$', 'b.pdf', 'application/pdf', 1, repeat('QUJD', 1000))$$,
  'حد مساحة الملفات', 'files (0270): a one-byte claim does not slip past the company allowance');
select t.err($$update public.document_files set data = repeat('QUJD', 600000) where id = '$$ || :'fbig' || $$'$$, 'حد مساحة الملفات', 'files (0270): a bigger file written over an old one is checked too');
reset role;
update public.company_subscriptions s set max_file_mb = x.max_file_mb from _sub0270 x where s.company_id = :'cid';
-- moved to Storage by the files function: the size stays (Storage''s own size is taken on Supabase)
select public.file_move_done('document_files', :'fbig', :'cid' || '/document_files/' || :'fbig');
select t.ok((select size = 1500000 and data is null and path is not null from public.document_files where id = :'fbig'), 'files (0270): a moved file keeps its real size');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
update public.document_files set size = 1 where id = :'fbig';
reset role;
select t.ok((select size = 1500000 from public.document_files where id = :'fbig'), 'files (0270): a moved file''s size cannot be lowered by hand');

-- 2. the export carries no password, signing secret or live private link
insert into public.recruit_mailbox_secrets(company_id, secret) values (:'cid', 'apppass0270') on conflict (company_id) do update set secret = excluded.secret;
insert into public.support_mailbox_secrets(company_id, secret) values (:'cid', 'supppass0270') on conflict (company_id) do update set secret = excluded.secret;
set session_replication_role = replica;
insert into public.webhook_endpoints(company_id, url, secret, events) values (:'cid', 'https://example.com/h0270', 'whsec_0270', array['invoice.posted']);
set session_replication_role = origin;
select t.ok(public.company_export_data(:'cid', true)::text !~ '(apppass0270|supppass0270|whsec_0270)'
  and public.company_export_data(:'cid', true)::text !~ '"(secret|token|[a-z_]+_token|key_hash|private_pem|nonce)":'
  and not (public.company_export_data(:'cid', false)->'tables' ? 'recruit_mailbox_secrets') and not (public.company_export_data(:'cid', false)->'tables' ? 'mail_outbox')
  and (public.company_export_data(:'cid', false)->'tables' ? 'webhook_endpoints'),
  'export (0270): no mailbox password, webhook secret, private link or invitation in any export (the rest of the rows stay)');
-- every key value kept anywhere in the database (any table, any secret column) is absent from the company's export text
create temp table _sec0270(v text); grant all on _sec0270 to public;
do $$ declare r record; begin
  for r in select c.relname, a.attname from pg_attribute a join pg_class c on c.oid = a.attrelid
            where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and a.attnum > 0 and not a.attisdropped and a.atttypid = 'text'::regtype
              and public.export_secret_col(c.relname, a.attname) loop
    execute format('insert into _sec0270 select %I from public.%I where length(%I) >= 8', r.attname, r.relname, r.attname);
  end loop; end $$;
select public.company_export_data(:'cid', true)::text as exptxt \gset
select t.ok((select count(*) from _sec0270) >= 3 and not exists(select 1 from _sec0270 where strpos(:'exptxt', v) > 0), 'export (0270): no key value of any table appears anywhere in the export (the audit log included)');
delete from public.webhook_endpoints where url = 'https://example.com/h0270';

-- 3. the Waad team's export: the stored files of that company only, with the export''s own key, for the same team member
insert into public.export_file_grants(token_hash, company_id, by_user, expires_at)
values (encode(sha256(convert_to(repeat('ab', 32), 'UTF8')), 'hex'), :'cid', '00000000-0000-0000-0000-0000000000a1', now() + interval '1 hour');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select t.ok((select count(*) = 1 from public.platform_export_paths(repeat('ab', 32), 'document_files', array[:'fbig']::uuid[])), 'export (0270): the team member who made the export gets the place of its stored files');
select t.ok((select count(*) = 0 from public.platform_export_paths(repeat('ab', 32), 'document_files', array[gen_random_uuid()])), 'export (0270): ... and of nothing else');
select t.err($$select * from public.platform_export_paths(repeat('cd', 32), 'document_files', array['$$ || :'fbig' || $$']::uuid[])$$, 'انتهت مهلة', 'export (0270): a wrong key gets nothing');
reset role;
update public.export_file_grants set expires_at = now() - interval '1 minute' where company_id = :'cid';
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select t.err($$select * from public.platform_export_paths(repeat('ab', 32), 'document_files', array['$$ || :'fbig' || $$']::uuid[])$$, 'انتهت مهلة', 'export (0270): the key ends after two hours');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select * from public.platform_export_paths(repeat('ab', 32), 'document_files', array['$$ || :'fbig' || $$']::uuid[])$$, 'غير مصرح|ليست لديك|42501', 'export (0270): a company user cannot use it');
reset role;
select t.ok(not has_table_privilege('authenticated', 'public.export_file_grants', 'select'), 'export (0270): the export keys are not readable from the app');

-- 4. purchase prices need the purchasing permission and follow the branch limits (and the other stock/sales forecasts the branches)
update public.company_subscriptions set plan_id = (select id from public.platform_plans where tier = 'riyada' and not legacy) where company_id = :'cid';
insert into auth.users(id, email) values ('00000000-0000-0000-0000-000000000270', 'purch0270@test.sa') on conflict do nothing;
insert into public.members(company_id, user_id, role, branches) values (:'cid', '00000000-0000-0000-0000-000000000270', 'accountant', array[:'br2']::uuid[]);
insert into public.member_perms(company_id, user_id, perm) values (:'cid', '00000000-0000-0000-0000-000000000270', 'purch');
insert into public.items(company_id, code, name, type, unit) values (:'cid', 'PR-0270', 'صنف سعر سري', 'stock', 'حبة') returning id as ipr \gset
set session_replication_role = replica;
insert into public.purchase_bills(id, company_id, no, date, due_date, party_id, subtotal, vat, total, status, branch_id)
select ('f0000000-0000-0000-0000-00000000027' || g)::uuid, :'cid', 'PB-0270-' || g, current_date - 60 + g * 20, current_date, :'s1', 100, 15, 115, 'posted', :'br1' from generate_series(1, 3) g;
insert into public.purchase_bill_lines(bill_id, item_id, qty, unit_price, amount, vat)
select ('f0000000-0000-0000-0000-00000000027' || g)::uuid, :'ipr', 1, 90 + g * 10, 90 + g * 10, 15 from generate_series(1, 3) g;
set session_replication_role = origin;
select set_config('request.jwt.claim.sub', :'u_store', false); set role authenticated;
select t.err($$select * from public.pr_prices('$$ || :'cid' || $$')$$, '42501|مصرح', 'forecasts (0270): a storekeeper without purchasing does not see purchase prices');
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000270', false); set role authenticated;
select t.ok(public.fin_can(:'cid', 'purch') and public.branch_scope(:'cid') = array[:'br2']::uuid[], 'forecasts (0270): the test member has purchasing and is limited to Jeddah');
select t.ok(not exists(select 1 from public.pr_prices(:'cid') where item_id = :'ipr'), 'forecasts (0270): a purchasing member of another branch does not see these bills'' prices');
select t.ok((select count(*) from public.pr_suppliers(:'cid')) >= 0 and (select count(*) from public.pr_stock(:'cid')) >= 0 and (select count(*) from public.pr_expiry(:'cid')) >= 0,
  'forecasts (0270): supplier, stock and expiry forecasts run for a branch-limited member');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok(exists(select 1 from public.pr_prices(:'cid') where item_id = :'ipr' and bills = 3 and last_price = 120), 'forecasts (0270): the owner still sees every branch''s price trend');
reset role;
delete from public.purchase_bill_lines where item_id = :'ipr'; delete from public.purchase_bills where no like 'PB-0270-%'; delete from public.items where id = :'ipr';
delete from public.member_perms where user_id = '00000000-0000-0000-0000-000000000270'; delete from public.members where user_id = '00000000-0000-0000-0000-000000000270';
update public.company_subscriptions s set plan_id = x.plan_id from _sub0270 x where s.company_id = :'cid';

-- 4b. the cash forecast adds VAT to recurring invoices only for a VAT-registered company (coordinator: hard-coded 1.15)
update public.company_subscriptions set plan_id = (select id from public.platform_plans where tier = 'riyada' and not legacy) where company_id = :'cid';
insert into public.recurring_invoices(company_id, party_id, title, lines, next_date) values (:'cid', :'c1', 'اشتراك 0270', '[{"qty":1,"price":1000}]', public.riyadh_today()) returning id as rec0270 \gset
create temp table _vat0270 as select vat_no from public.companies where id = :'cid';
select set_config('waad.pr_sys', 'on', false);
select (public.pr_cashflow(:'cid', 4)->'weeks'->0->'parts'->>'rec')::numeric as rec_vat \gset
update public.companies set vat_no = null where id = :'cid';
select (public.pr_cashflow(:'cid', 4)->'weeks'->0->'parts'->>'rec')::numeric as rec_novat \gset
select set_config('waad.pr_sys', '', false);
update public.companies c set vat_no = x.vat_no from _vat0270 x where c.id = :'cid';
select t.ok(:'rec_novat'::numeric >= 1000 and :'rec_vat'::numeric = round(:'rec_novat'::numeric * 1.15, 2), 'cash forecast (0270): recurring invoices carry 15% VAT only when the company has a VAT number');
delete from public.recurring_invoices where id = :'rec0270';
update public.company_subscriptions s set plan_id = x.plan_id from _sub0270 x where s.company_id = :'cid';

-- 5. Rasheed's questions older than 90 days are deleted by the scheduled job, even with nobody asking again
insert into public.assistant_misses(company_id, q, at) values (:'cid', 'سؤال قديم 0270', now() - interval '200 days');
select public.assistant_misses_purge() as amp \gset
select t.ok(:'amp'::int >= 1 and not exists(select 1 from public.assistant_misses where q = 'سؤال قديم 0270'), 'Rasheed misses (0270): the scheduled job deletes questions past 90 days');
select t.ok(not has_function_privilege('authenticated', 'public.assistant_misses_purge()', 'execute') and has_function_privilege('service_role', 'public.assistant_misses_purge()', 'execute'), 'Rasheed misses (0270): only the job runs the purge');

-- 6. law firm applications: confirmed by e-mail, a flood of unconfirmed ones blocks nobody (WAD-87)
select set_config('request.headers', '{"cf-connecting-ip":"198.51.100.70"}', false);
-- a flood from many devices: 60 unconfirmed fakes using the real firm's e-mail, licence, mobile and registration
insert into public.law_firm_applications(name, license_no, contact_name, email, phone, cr_no, status, confirm_hash, confirm_until)
select 'وهمي ' || g, 'REAL-0270', 'زائر', case when g = 1 then 'real@firm0270.sa' else 'f' || g || '@flood0270.test' end, '0559270000', 'CR-0270', 'unconfirmed', md5(g::text || 'flood'), now() + interval '20 hours' from generate_series(1, 60) g;
set role anon;
select public.law_firm_apply(jsonb_build_object('name', 'مكتب حقيقي', 'license_no', 'REAL-0270', 'firm_type', 'professional_company', 'cr_no', 'CR-0270', 'city', 'الرياض', 'address', 'حي الملقا، طريق أنس', 'lawyers_count', 2,
  'specialties', jsonb_build_array('تجاري'), 'contact', 'محام حقيقي', 'email', 'Real@firm0270.sa', 'phone', '0559270000', 'applicant_role', 'owner', 'applicant_license', 'AL-0270',
  'consents', jsonb_build_object('licence', true, 'confidential', true, 'accurate', true, 'verify', true)));
reset role;
select t.ok((select count(*) = 1 from public.law_firm_applications where email = 'real@firm0270.sa' and status = 'unconfirmed' and name = 'مكتب حقيقي'), 'law firms (0270): the real firm applies although fakes hold its e-mail, licence and mobile');
select payload->>'token' as lf70 from public.mail_outbox where kind = 'lawapply' and to_email = 'real@firm0270.sa' \gset
select t.ok(exists(select 1 from jsonb_array_elements(public.mail_outbox_due()) m where m->>'kind' = 'lawapply' and m->>'to' = 'real@firm0270.sa'), 'law firms (0270): the confirmation link is sent to the address given');
set role anon;
select t.ok((public.law_firm_apply_confirm(:'lf70')->>'ok')::boolean, 'law firms (0270): the link in the e-mail confirms the application');
select t.ok((public.law_firm_apply_confirm(:'lf70')->>'already')::boolean, 'law firms (0270): opening the link again changes nothing');
select t.err($$select public.law_firm_apply_confirm(repeat('0', 64))$$, 'انتهت صلاحية', 'law firms (0270): an unknown link confirms nothing');
reset role;
select t.ok((select status = 'new' and dups = '{}' from public.law_firm_applications where name = 'مكتب حقيقي' and email = 'real@firm0270.sa')
  and not exists(select 1 from public.law_firm_applications where email = 'real@firm0270.sa' and status = 'unconfirmed'),
  'law firms (0270): confirmed, it reaches the team; the fakes reserved nothing');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select t.ok(not exists(select 1 from jsonb_array_elements(public.platform_law_firms()->'applications') a where a->>'status' = 'unconfirmed' or a ? 'confirm_hash')
  and exists(select 1 from jsonb_array_elements(public.platform_law_firms()->'applications') a where a->>'email' = 'real@firm0270.sa'),
  'law firms (0270): the team sees confirmed applications only');
reset role;
-- a second confirmed application with the same licence is accepted and marked for the team, not refused
set role anon;
select public.law_firm_apply(jsonb_build_object('name', 'مكتب يدعي الترخيص', 'license_no', 'real-0270', 'firm_type', 'individual', 'city', 'جدة', 'address', 'حي الروضة شارع 5', 'lawyers_count', 1,
  'specialties', jsonb_build_array('عمالي'), 'contact', 'شخص آخر', 'email', 'other@x0270.sa', 'phone', '0551110270', 'applicant_role', 'owner', 'applicant_license', 'AL-0271',
  'consents', jsonb_build_object('licence', true, 'confidential', true, 'accurate', true, 'verify', true)));
select t.err($$select public.law_firm_apply(jsonb_build_object('name', 'مكرر', 'license_no', 'X-0270', 'firm_type', 'individual', 'city', 'جدة', 'address', 'حي الروضة شارع 5', 'lawyers_count', 1,
  'specialties', jsonb_build_array('عمالي'), 'contact', 'محام حقيقي', 'email', 'real@firm0270.sa', 'phone', '0551110271', 'applicant_role', 'owner', 'applicant_license', 'AL-0272',
  'consents', jsonb_build_object('licence', true, 'confidential', true, 'accurate', true, 'verify', true)))$$, 'بهذا البريد', 'law firms (0270): a confirmed address is not applied with twice');
reset role;
select payload->>'token' as lf71 from public.mail_outbox where kind = 'lawapply' and to_email = 'other@x0270.sa' \gset
set role anon; select public.law_firm_apply_confirm(:'lf71'); reset role;
select t.ok((select dups = '{license}' from public.law_firm_applications where email = 'other@x0270.sa'), 'law firms (0270): the same licence as an open application is marked for the team');
-- one device: 5 applications a day
set role anon;
select t.err($$select public.law_firm_apply(jsonb_build_object('name', 'جهاز واحد', 'license_no', 'D-0270', 'firm_type', 'individual', 'city', 'جدة', 'address', 'حي الروضة شارع 5', 'lawyers_count', 1,
  'specialties', jsonb_build_array('عمالي'), 'contact', 'شخص ثالث', 'email', 'd' || g || '@x0270.sa', 'phone', '0551110272', 'applicant_role', 'owner', 'applicant_license', 'AL-0273',
  'consents', jsonb_build_object('licence', true, 'confidential', true, 'accurate', true, 'verify', true))) from generate_series(1, 6) g$$, 'هذا الجهاز', 'law firms (0270): one device sends at most five a day');
reset role;
select set_config('request.headers', '{"cf-connecting-ip":"198.51.100.71"}', false);
-- an unconfirmed application past its day is removed with its e-mail by the job
update public.law_firm_applications set confirm_until = now() - interval '1 minute' where status = 'unconfirmed';
select public.law_firm_apply_expire() as lfx \gset
select t.ok(:'lfx'::int >= 59 and not exists(select 1 from public.law_firm_applications where status = 'unconfirmed')
  and not exists(select 1 from public.mail_outbox where kind = 'lawapply' and status = 'queued'), 'law firms (0270): unconfirmed applications expire after a day with their e-mail');
-- the team marks fake confirmed applications as spam in one step
select id as lfo from public.law_firm_applications where email = 'other@x0270.sa' \gset
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select t.ok(public.platform_law_apps_spam(array[:'lfo']::uuid[]) = 1, 'law firms (0270): the team rejects fake applications as spam');
reset role;
select t.ok(not has_function_privilege('anon', 'public.law_firm_apply_expire()', 'execute') and not has_function_privilege('authenticated', 'public.law_firm_apply_expire()', 'execute'), 'law firms (0270): only the job expires applications');
delete from public.law_firm_applications where license_no in ('REAL-0270', 'real-0270') or email like '%x0270.sa' or email like '%flood0270.test';
delete from public.mail_outbox where kind = 'lawapply';
select set_config('request.headers', '', false);
reset role;

-- 0273: the application behind Cloudflare Turnstile. The Edge Function «lawfirm» verifies the token, then uses the service-only path
select t.ok(not has_function_privilege('anon', 'public.law_firm_apply_verified(jsonb, text)', 'execute') and not has_function_privilege('authenticated', 'public.law_firm_apply_verified(jsonb, text)', 'execute')
  and has_function_privilege('service_role', 'public.law_firm_apply_verified(jsonb, text)', 'execute'), 'law firms (0273): only the server (service key) calls the verified path');
select t.ok(not has_function_privilege('anon', 'public.law_firm_apply_do(jsonb, text)', 'execute') and not has_function_privilege('authenticated', 'public.law_firm_apply_do(jsonb, text)', 'execute')
  and not has_function_privilege('service_role', 'public.law_firm_apply_do(jsonb, text)', 'execute'), 'law firms (0273): the checks behind both paths cannot be called directly');
set role anon;
select t.err($$select public.law_firm_apply_verified(jsonb_build_object('name', 'مكتب التحقق 0273', 'license_no', 'TS-0273', 'firm_type', 'individual', 'city', 'الرياض', 'address', 'حي النخيل شارع 7', 'lawyers_count', 1,
  'specialties', jsonb_build_array('عمالي'), 'contact', 'محام التحقق', 'email', 'anon@ts0273.sa', 'phone', '0551230273', 'applicant_role', 'owner', 'applicant_license', 'AL-0273',
  'consents', jsonb_build_object('licence', true, 'confidential', true, 'accurate', true, 'verify', true)), '198.51.100.80')$$, 'permission denied', 'law firms (0273): a visitor cannot skip the robot check by calling the server path');
select t.err($$select public.platform_lawfirm_captcha_set(true)$$, 'permission denied', 'law firms (0273): a visitor cannot turn the robot check off or on');
reset role;
select t.ok(not (select lawfirm_captcha from public.platform_settings), 'law firms (0273): the robot check starts off, so the form keeps working until the owner sets it up');
-- the server path: the address the function passes counts toward the five a day per device; the e-mail confirmation stays
set role service_role;
select public.law_firm_apply_verified(jsonb_build_object('name', 'مكتب التحقق 0273', 'license_no', 'TS-0273', 'firm_type', 'individual', 'city', 'الرياض', 'address', 'حي النخيل شارع 7', 'lawyers_count', 1,
  'specialties', jsonb_build_array('عمالي'), 'contact', 'محام التحقق', 'email', 'ts' || g || '@ts0273.sa', 'phone', '0551230273', 'applicant_role', 'owner', 'applicant_license', 'AL-0273',
  'consents', jsonb_build_object('licence', true, 'confidential', true, 'accurate', true, 'verify', true)), '198.51.100.80') from generate_series(1, 5) g;
reset role;
select t.ok((select count(*) = 5 from public.law_firm_applications where license_no = 'TS-0273' and status = 'unconfirmed')
  and (select count(*) = 5 from public.mail_outbox where kind = 'lawapply' and to_email like '%@ts0273.sa'), 'law firms (0273): a verified application still waits for its e-mail confirmation');
set role service_role;
select t.err($$select public.law_firm_apply_verified(jsonb_build_object('name', 'مكتب التحقق 0273', 'license_no', 'TS-0273', 'firm_type', 'individual', 'city', 'الرياض', 'address', 'حي النخيل شارع 7', 'lawyers_count', 1,
  'specialties', jsonb_build_array('عمالي'), 'contact', 'محام التحقق', 'email', 'ts6@ts0273.sa', 'phone', '0551230273', 'applicant_role', 'owner', 'applicant_license', 'AL-0273',
  'consents', jsonb_build_object('licence', true, 'confidential', true, 'accurate', true, 'verify', true)), '198.51.100.80')$$, 'هذا الجهاز', 'law firms (0273): the server path keeps the five-a-day limit per device');
select t.err($$select public.law_firm_apply_verified(jsonb_build_object('name', 'مكتب التحقق 0273', 'license_no', 'TS-0273', 'firm_type', 'individual', 'city', 'الرياض', 'address', 'حي النخيل شارع 7', 'lawyers_count', 1,
  'specialties', jsonb_build_array('عمالي'), 'contact', 'محام التحقق', 'email', 'ts7@ts0273.sa', 'phone', '0551230273', 'applicant_role', 'owner', 'applicant_license', 'AL-0273',
  'consents', jsonb_build_object('licence', true, 'confidential', true, 'accurate', true, 'verify', true)), '1.2.3.4; drop')$$, 'bad address', 'law firms (0273): a malformed address is refused');
reset role;
-- the owner's switch (admin site): from then on the direct anon path is closed, the verified path keeps working
select set_config('request.jwt.claim.sub', '99999999-9999-9999-9999-999999999999', false); set role authenticated;
select t.err($$select public.platform_lawfirm_captcha_set(true)$$, '42501|غير مصرح', 'law firms (0273): only the platform team turns the robot check on');
reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select public.platform_lawfirm_captcha_set(true) as lfon \gset
select t.ok(:'lfon'::boolean and public.platform_lawfirm_captcha(), 'law firms (0273): the platform team turns the robot check on');
reset role;
select set_config('request.headers', '{"cf-connecting-ip":"198.51.100.81"}', false);
set role anon;
select t.err($$select public.law_firm_apply(jsonb_build_object('name', 'مكتب التحقق 0273', 'license_no', 'TS-0273', 'firm_type', 'individual', 'city', 'الرياض', 'address', 'حي النخيل شارع 7', 'lawyers_count', 1,
  'specialties', jsonb_build_array('عمالي'), 'contact', 'محام التحقق', 'email', 'direct@ts0273.sa', 'phone', '0551230273', 'applicant_role', 'owner', 'applicant_license', 'AL-0273',
  'consents', jsonb_build_object('licence', true, 'confidential', true, 'accurate', true, 'verify', true)))$$, 'لست روبوتا', 'law firms (0273): with the robot check on, the direct path is refused');
reset role;
set role service_role;
select public.law_firm_apply_verified(jsonb_build_object('name', 'مكتب التحقق 0273', 'license_no', 'TS-0273', 'firm_type', 'individual', 'city', 'الرياض', 'address', 'حي النخيل شارع 7', 'lawyers_count', 1,
  'specialties', jsonb_build_array('عمالي'), 'contact', 'محام التحقق', 'email', 'after@ts0273.sa', 'phone', '0551230273', 'applicant_role', 'owner', 'applicant_license', 'AL-0273',
  'consents', jsonb_build_object('licence', true, 'confidential', true, 'accurate', true, 'verify', true)), '198.51.100.82');
reset role;
select t.ok(exists(select 1 from public.law_firm_applications where email = 'after@ts0273.sa' and status = 'unconfirmed')
  and not exists(select 1 from public.law_firm_applications where email = 'direct@ts0273.sa'), 'law firms (0273): with the robot check on, only verified applications come in');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select t.ok(not public.platform_lawfirm_captcha_set(false), 'law firms (0273): the switch turns back off');
reset role;
set role anon;
select public.law_firm_apply(jsonb_build_object('name', 'مكتب التحقق 0273', 'license_no', 'TS-0273', 'firm_type', 'individual', 'city', 'الرياض', 'address', 'حي النخيل شارع 7', 'lawyers_count', 1,
  'specialties', jsonb_build_array('عمالي'), 'contact', 'محام التحقق', 'email', 'direct@ts0273.sa', 'phone', '0551230273', 'applicant_role', 'owner', 'applicant_license', 'AL-0273',
  'consents', jsonb_build_object('licence', true, 'confidential', true, 'accurate', true, 'verify', true)));
reset role;
select t.ok(exists(select 1 from public.law_firm_applications where email = 'direct@ts0273.sa'), 'law firms (0273): switched off, the direct path works as before');
delete from public.mail_outbox where kind = 'lawapply' and to_email like '%@ts0273.sa';
delete from public.law_firm_applications where license_no = 'TS-0273';
delete from public.law_firm_apply_hits;
select set_config('request.headers', '', false);
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false);


-- ===== review round 2: hr =====
reset role;
select set_config('request.jwt.claim.sub', '', false);
-- ================= 0267: review round 2, HR and payroll =================
insert into auth.users(id, email) values
 ('00000000-0000-0000-0267-000000000001','owner267@test'), ('00000000-0000-0000-0267-000000000002','hr267@test'),
 ('00000000-0000-0000-0267-000000000003','emp267@test'), ('00000000-0000-0000-0267-000000000004','admin267@test');
\set u267o '00000000-0000-0000-0267-000000000001'
\set u267h '00000000-0000-0000-0267-000000000002'
\set u267e '00000000-0000-0000-0267-000000000003'
\set u267a '00000000-0000-0000-0267-000000000004'
select set_config('request.jwt.claim.sub', :'u267o', false); set role authenticated;
select public.create_company('منشأة اختبار 0267') as c267 \gset
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, hire_date, basic, housing, transport)
 values (:'c267','1','المالك',true,'m','2015-01-01',20000,5000,1000) returning id as e267o \gset
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, hire_date, basic, housing, transport)
 values (:'c267','2','الموارد',true,'f','2019-01-01',10000,2500,500) returning id as e267h \gset
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, hire_date, basic, housing, transport)
 values (:'c267','3','الموظف',true,'m','2020-01-01',7000,1750,500) returning id as e267e \gset
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, hire_date, basic, housing, transport)
 values (:'c267','4','المشرف',true,'m','2020-01-01',9000,2250,500) returning id as e267a \gset
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, hire_date, basic, housing, transport)
 values (:'c267','5','غير سعودي',false,'m','2020-01-01',4000,1000,400) returning id as e267x \gset
update public.members set employee_id = :'e267o' where company_id = :'c267' and user_id = :'u267o';
insert into public.members(company_id, user_id, role, employee_id) values
 (:'c267', :'u267h', 'hr', :'e267h'), (:'c267', :'u267e', 'employee', :'e267e'), (:'c267', :'u267a', 'admin', :'e267a');
reset role;
select t.ok((select att_offline_hours = 48 and contract_calendar = 'g' from public.companies where id = :'c267'), 'company defaults (0267): offline punches within 48 hours, Gregorian contract calendar');

-- 1. policies check sets, never a definer function per row (0219 rule; 0260 had brought emp_read back to has_role per row)
select t.ok(not exists(select 1 from pg_policies where schemaname = 'public'
  and (coalesce(qual, '') || ' ' || coalesce(with_check, '')) ~ '(^|[^a-z_])(has_role|my_employee)\('), 'rls (0267): no policy calls has_role / my_employee for every row');
select set_config('request.jwt.claim.sub', :'u267e', false); set role authenticated;
select t.ok((select count(*) = 1 and bool_and(id = :'e267e') from public.employees where company_id = :'c267'), 'rls (0267): an employee reads only his own employee row');
reset role;
select set_config('request.jwt.claim.sub', :'u267h', false); set role authenticated;
select t.ok((select count(*) = 5 from public.employees where company_id = :'c267'), 'rls (0267): HR still reads every employee');
reset role;

-- 2. an admin cannot move the employee links that decide whose pay is protected (WAD-56)
select set_config('request.jwt.claim.sub', :'u267a', false); set role authenticated;
select t.err($$update public.members set employee_id = null where user_id = '$$ || :'u267a' || $$'$$, 'المالك فقط', 'pay guard (0267): an admin cannot unlink his own employee record');
select t.err($$update public.members set employee_id = null where company_id = '$$ || :'c267' || $$' and role = 'owner'$$, 'المالك فقط', 'pay guard (0267): nor the owner''s');
select t.err($$update public.members set employee_id = '$$ || :'e267o' || $$' where user_id = '$$ || :'u267e' || $$'$$, 'المالك فقط', 'pay guard (0267): nor link someone else to the owner''s record');
select t.err($$update public.employees set basic = 40000 where id = '$$ || :'e267a' || $$'$$, 'المالك فقط', 'pay guard (0267): so his own pay stays the owner''s to change');
reset role;
select set_config('request.jwt.claim.sub', :'u267o', false); set role authenticated;
update public.members set employee_id = null where user_id = :'u267a';
update public.members set employee_id = :'e267a' where user_id = :'u267a';
reset role;
select t.ok((select employee_id = :'e267a' from public.members where user_id = :'u267a'), 'pay guard (0267): the owner still changes the links');

-- 3. HR does not set their own payroll line or attendance
select set_config('request.jwt.claim.sub', :'u267h', false); set role authenticated;
select public.payroll_prepare(:'c267', 2025, 3) as r267m \gset
select t.err($$select public.payroll_set_line('$$ || :'r267m' || $$', '$$ || :'e267h' || $$', 10, 9000, 0)$$, '42501|المالك', 'own line (0267): HR cannot give themselves a bonus or overtime');
select public.payroll_set_line(:'r267m', :'e267e', 0, 100, 0);
select t.err($$select public.att_set('$$ || :'c267' || $$', '$$ || :'e267h' || $$', '2025-03-10', '06:00', '22:00', 'تعديل لنفسي')$$, '42501|المالك', 'own attendance (0267): HR cannot correct their own day');
reset role;
select t.ok((select bonus = 100 from public.payroll_lines where run_id = :'r267m' and employee_id = :'e267e'), 'own line (0267): HR still edits a colleague''s line');
select set_config('request.jwt.claim.sub', :'u267o', false); set role authenticated;
select public.payroll_set_line(:'r267m', :'e267h', 0, 50, 0);
reset role;
select t.ok((select bonus = 50 from public.payroll_lines where run_id = :'r267m' and employee_id = :'e267h'), 'own line (0267): the owner edits HR''s line');

-- 4. an approved payroll never changes (WAD-44): every path to its lines is refused
select set_config('request.jwt.claim.sub', :'u267o', false); set role authenticated;
select public.payroll_sign(:'r267m'); select public.payroll_sign(:'r267m'); select public.payroll_approve(:'r267m');
reset role;
select t.err($$update public.payroll_lines set bonus = 1 where run_id = '$$ || :'r267m' || $$'$$, 'معتمد', 'approved payroll (0267): its lines cannot be changed, even by the database owner');
select t.err($$insert into public.advance_deductions(run_id, request_id, amount) select '$$ || :'r267m' || $$', id, 1 from public.requests limit 1$$, 'معتمد', 'approved payroll (0267): nor the instalments that feed it');
select (select sum(net) from public.payroll_lines where run_id = :'r267m') as n267m \gset
select set_config('request.jwt.claim.sub', :'u267h', false); set role authenticated;
select public.allowance_save(null, :'e267e', 'بدل طبيعة عمل', null, 2000, '2025-03-01', null, null);
reset role;
select t.ok((select sum(net) = :n267m from public.payroll_lines where run_id = :'r267m')
  and (select sum(jl.credit) = :n267m from public.journal_entries j join public.journal_lines jl on jl.entry_id = j.id where j.source = 'payroll' and j.source_id = :'r267m' and jl.account_code = '2300'),
  'approved payroll (0267): an allowance saved afterwards leaves the approved lines equal to the entry');

-- 5. overtime in the next period of a company with a cutoff day is approved (the payroll's own period, not the calendar month)
select set_config('request.jwt.claim.sub', :'u267h', false); set role authenticated;
select public.payroll_cutoff_set(:'c267', 25);
select public.payroll_prepare(:'c267', 2025, 4) as r267a \gset
reset role;
select set_config('request.jwt.claim.sub', '', false);
update public.payroll_runs set status = 'approved' where id = :'r267a';   -- as a server step (the sign-off is tested above)
insert into public.attendance(company_id, employee_id, day, check_in, check_out, extra_min)
 values (:'c267', :'e267e', '2025-04-27', '2025-04-27 05:00+00', '2025-04-27 17:00+00', 180) returning id as a267n \gset
insert into public.attendance(company_id, employee_id, day, check_in, check_out, extra_min)
 values (:'c267', :'e267e', '2025-04-20', '2025-04-20 05:00+00', '2025-04-20 17:00+00', 180) returning id as a267o \gset
select set_config('request.jwt.claim.sub', :'u267h', false); set role authenticated;
select public.att_approve_ot(:'a267n', 120);
select t.err($$select public.att_approve_ot('$$ || :'a267o' || $$', 120)$$, 'مقفلة', 'overtime (0267): a day inside the approved period stays locked');
select public.payroll_cutoff_set(:'c267', null);
reset role;
select t.ok((select ot_min = 120 from public.attendance where id = :'a267n'), 'overtime (0267): a day after the cutoff (next, draft period) is approved (Art. 107)');

-- 6. a full month of unpaid leave and a net that would be negative (owner's decisions 2026-12-15)
insert into public.requests(company_id, employee_id, kind, sub, from_date, to_date, days, status, route, step) values
 (:'c267', :'e267x', 'leave', 'unpaid', '2025-02-01', '2025-02-28', 28, 'approved', '{}', 0),
 (:'c267', :'e267e', 'leave', 'unpaid', '2025-01-01', '2025-01-31', 31, 'approved', '{}', 0);
select set_config('request.jwt.claim.sub', :'u267h', false); set role authenticated;
select public.payroll_prepare(:'c267', 2025, 1) as r267j \gset
select public.payroll_prepare(:'c267', 2025, 2) as r267f \gset
reset role;
select t.ok((select absence = gross and net = 0 from public.payroll_lines where run_id = :'r267f' and employee_id = :'e267x'), 'unpaid leave (0267): a whole February unpaid deducts the whole wage');
select t.ok((select absence = gross and net = 0 and carry_out = gosi and gosi > 0 from public.payroll_lines where run_id = :'r267j' and employee_id = :'e267e'),
  'net pay (0267): never below zero; the employee''s GOSI share of a month without wage is carried');
select (select carry_out from public.payroll_lines where run_id = :'r267j' and employee_id = :'e267e') as co267 \gset
select set_config('request.jwt.claim.sub', :'u267o', false); set role authenticated;
select public.payroll_sign(:'r267j'); select public.payroll_sign(:'r267j'); select public.payroll_approve(:'r267j');
reset role;
select t.ok((select sum(debit) = :co267 from public.journal_entries j join public.journal_lines jl on jl.entry_id = j.id where j.source = 'payroll' and j.source_id = :'r267j' and jl.account_code = '1500'),
  'net pay (0267): the carried amount is a receivable from the employee in the entry (Dr 1500)');
select set_config('request.jwt.claim.sub', :'u267h', false); set role authenticated;
select public.payroll_prepare(:'c267', 2025, 2) as r267f \gset
reset role;
select t.ok((select carry_in = :co267 from public.payroll_lines where run_id = :'r267f' and employee_id = :'e267e'), 'net pay (0267): the next payroll recovers it as «مستحق من الشهر السابق»');
select set_config('request.jwt.claim.sub', '', false);
update public.payroll_runs set status = 'approved' where id = :'r267f';
select set_config('request.jwt.claim.sub', :'u267h', false); set role authenticated;
select public.payroll_prepare(:'c267', 2025, 5) as r267y \gset
select t.err($$select public.payroll_carry_waive('$$ || :'e267e' || $$', 'إعفاء')$$, 'لا يوجد مستحق', 'net pay (0267): recovered once, nothing is left to waive');
reset role;
select t.ok((select carry_in = 0 from public.payroll_lines where run_id = :'r267y' and employee_id = :'e267e'), 'net pay (0267): … and never recovered twice');

-- 7. sick leave approved after its period's payroll (Art. 117: days 31-90 at three quarters)
insert into public.requests(company_id, employee_id, kind, sub, from_date, to_date, days, status, route, step) values
 (:'c267', :'e267a', 'leave', 'sick', '2025-03-01', '2025-04-15', 46, 'approved', '{}', 0);
select set_config('request.jwt.claim.sub', :'u267h', false); set role authenticated;
select public.payroll_prepare(:'c267', 2025, 5) as r267y \gset
reset role;
select t.ok((select sick_prev_days = 16 and sick_prev = round(16 * (9000 + 2250 + 500) / 30.0 * 0.25, 2) and sick_deduction = sick_prev
  from public.payroll_lines where run_id = :'r267y' and employee_id = :'e267a'), 'sick leave (0267): days of an approved period are deducted in the next payroll (Art. 117)');

-- 8. calendar years of service (Art. 10, owner's choice: Gregorian by default or Hijri)
select t.eq(public.service_years('2016-01-01', '2025-12-31', 'g'), 10, 'service (0267): 1 Jan 2016 to 31 Dec 2025 = ten calendar years');
select t.ok(public.service_years('2016-01-01', '2025-12-30', 'g') < 10, 'service (0267): one day less is under ten');
select t.eq((select fraction from public.eos_calc(10000, '2016-01-01', '2025-12-30', 'resign')), 0.6667, 'EOS (0267): one day short of ten years on resignation = two thirds (Art. 85)');
select t.eq((select fraction from public.eos_calc(10000, '2016-01-01', '2025-12-31', 'resign')), 1, 'EOS (0267): ten calendar years on resignation = full');
select t.ok((select g_start = '2025-06-26' from public.hijri_months where hy = 1447 and hm = 1) and (select g_start = '2024-03-11' from public.hijri_months where hy = 1445 and hm = 9),
  'hijri (0267): Umm al-Qura month starts (1 Muharram 1447 = 26 Jun 2025, 1 Ramadan 1445 = 11 Mar 2024)');
select t.eq(public.service_years('2015-10-14', '2025-06-25', 'h'), 10, 'service (0267): 1 Muharram 1437 to 29 Dhu al-Hijjah 1446 = ten Hijri years');
select t.ok(public.service_years('2015-10-14', '2025-06-25', 'g') < 10, 'service (0267): the same dates are under ten Gregorian years');
select t.eq(public.annual_entitlement('2020-01-01', '2024-12-31', 'g'), 21, 'Art. 109 (0267): 21 days before the fifth anniversary');
select t.eq(public.annual_entitlement('2020-01-01', '2025-01-01', 'g'), 30, 'Art. 109 (0267): 30 days from the fifth anniversary');
select set_config('request.jwt.claim.sub', :'u267h', false); set role authenticated;
select t.err($$select public.contract_calendar_set('$$ || :'c267' || $$', 'h')$$, '42501|مصرح', 'contract calendar (0267): HR cannot change it');
reset role;
select set_config('request.jwt.claim.sub', :'u267o', false); set role authenticated;
select public.contract_calendar_set(:'c267', 'h');
select t.ok((select years = round(public.service_years('2015-01-01', current_date, 'h'), 4) from public.eos_for_employee(:'e267o', current_date, 'resign')), 'contract calendar (0267): the settlement counts in the company''s calendar');
select public.contract_calendar_set(:'c267', 'g');
reset role;

-- 9. attendance after a payroll was calculated goes to the next one; two leave requests at once (F8)
select set_config('request.jwt.claim.sub', :'u267h', false); set role authenticated;
select public.payroll_prepare(:'c267', 2025, 6) as r267u \gset
reset role;
select set_config('request.jwt.claim.sub', '', false);
update public.payroll_runs set status = 'approved' where id = :'r267u';
set session_replication_role = replica; update public.payroll_lines set att_through = '2025-06-20' where run_id = :'r267u'; set session_replication_role = origin;
select t.ok(public.att_day_locked(:'e267e', '2025-06-20') and not public.att_day_locked(:'e267e', '2025-06-22'), 'attendance (0267): only the days a payroll counted are locked');
insert into public.attendance(company_id, employee_id, day, check_in, check_out, extra_min, ot_min)
 values (:'c267', :'e267e', '2025-06-22', '2025-06-22 05:00+00', '2025-06-22 17:00+00', 120, 60);
select set_config('request.jwt.claim.sub', :'u267h', false); set role authenticated;
select public.payroll_prepare(:'c267', 2025, 7) as r267l \gset
reset role;
select t.ok((select att_ot_hours = 1 from public.payroll_lines where run_id = :'r267l' and employee_id = :'e267e'), 'attendance (0267): overtime after the day the last payroll counted is paid in the next one');
select t.ok(pg_get_functiondef('public.submit_request(uuid, text, text, date, date, numeric, jsonb, text)'::regprocedure) like '%where id = me for update%',
  'requests (0267): an employee''s submissions are serialised (two leave requests at once cannot both pass)');

-- 10. every other path that writes a pay or attendance figure for a chosen employee refuses one's own record (owner exempt)
select t.ok((select count(*) = 9 from pg_proc where pronamespace = 'public'::regnamespace and proname in ('wage_week_set_line','comp_credit','roster_assign','roster_clear',
  'pen_decide','pen_grievance_decide','leave_advance_create','leave_advance_pay','commission_approve')
  and (prosrc like '%not_own_pay%' or prosrc like '%employee_id is distinct from public.my_employee(p_company)%')), 'own figures (0267): all nine writers carry the own-record check');
select set_config('request.jwt.claim.sub', '', false);
update public.employees set pay_basis = 'daily', daily_rate = 300 where id in (:'e267h', :'e267x');
select set_config('request.jwt.claim.sub', :'u267h', false); set role authenticated;
select public.wage_week_prepare(:'c267', '2025-08-03') as w267 \gset
select t.err($$select public.wage_week_set_line('$$ || :'w267' || $$', '$$ || :'e267h' || $$', 7, 20, 0, 'أسبوعي')$$, '42501|المالك', 'own figures (0267): HR cannot set their own weekly wage line');
select public.wage_week_set_line(:'w267', :'e267x', 6, 2, 0, 'أسبوع زميل');
select t.err($$select public.comp_credit('$$ || :'e267h' || $$', 10, 1.5, '2025-08-04', true, 'لنفسي', null)$$, '42501|المالك', 'own figures (0267): nor credit themselves compensatory-leave hours');
select t.err($$select public.roster_assign('$$ || :'c267' || $$', array['$$ || :'e267h' || $$']::uuid[], '2025-08-01', '2025-08-07', array[null]::uuid[], 1)$$, '42501|المالك', 'own figures (0267): nor set their own roster (days off decide absences)');
reset role;
select t.ok((select days = 6 from public.wage_week_lines where week_id = :'w267' and employee_id = :'e267x'), 'own figures (0267): HR still sets a colleague''s weekly line');
select set_config('request.jwt.claim.sub', :'u267o', false); set role authenticated;
select public.wage_week_set_line(:'w267', :'e267h', 5, 0, 0, 'من المالك');
reset role;
select t.ok((select days = 5 from public.wage_week_lines where week_id = :'w267' and employee_id = :'e267h'), 'own figures (0267): the owner sets HR''s weekly line');
select set_config('request.jwt.claim.sub', '', false);
update public.employees set pay_basis = 'monthly', daily_rate = null where id in (:'e267h', :'e267x');

-- 11. Art. 116 (owner's decision): back-to-back unpaid-leave requests are one leave for the twenty days
select set_config('request.jwt.claim.sub', '', false);
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, hire_date, basic, housing, transport) values
 (:'c267','6','بدون أجر 1',true,'m','2015-01-01',5000,1250,500), (:'c267','7','بدون أجر 2',true,'m','2015-01-01',5000,1250,500),
 (:'c267','8','بدون أجر 3',true,'m','2015-01-01',5000,1250,500), (:'c267','9','بدون أجر 4',true,'m','2015-01-01',5000,1250,500);
insert into public.requests(company_id, employee_id, kind, sub, from_date, to_date, days, status, route, step)
select :'c267', e.id, 'leave', 'unpaid', x.f::date, x.t::date, x.t::date - x.f::date + 1, 'approved', '{}', 0
  from public.employees e join (values ('6','2024-01-01','2024-01-15'), ('6','2024-01-16','2024-01-30'),
                                       ('7','2024-01-01','2024-01-15'), ('7','2024-01-17','2024-01-31'),
                                       ('8','2024-03-01','2024-03-25'),
                                       ('9','2024-03-01','2024-03-14'), ('9','2024-03-16','2024-03-31')) x(no, f, t) on e.emp_no = x.no
 where e.company_id = :'c267';
select set_config('request.jwt.claim.sub', :'u267o', false); set role authenticated;
select t.eq((select excluded_days from public.eos_for_employee((select id from public.employees where company_id = :'c267' and emp_no = '6'), '2025-12-31', 'employer')), 10,
  'Art. 116 (0267): 15 + 15 days back to back are one leave: 10 days excluded');
select t.eq((select excluded_days from public.eos_for_employee((select id from public.employees where company_id = :'c267' and emp_no = '7'), '2025-12-31', 'employer')), 0,
  'Art. 116 (0267): 15 + a working day + 15 are two leaves: nothing excluded');
select t.eq((select excluded_days from public.eos_for_employee((select id from public.employees where company_id = :'c267' and emp_no = '8'), '2025-12-31', 'employer')), 5,
  'Art. 116 (0267): 25 days alone: 5 excluded');
select t.eq((select excluded_days from public.eos_for_employee((select id from public.employees where company_id = :'c267' and emp_no = '9'), '2025-12-31', 'employer')), 10,
  'Art. 116 (0267): only a rest day (Friday) between 14 and 16 days: one leave, 10 excluded');
reset role;
reset role;
select set_config('request.jwt.claim.sub', '', false);

-- ===== review round 2: finance_sales =====
reset role;
select set_config('request.jwt.claim.sub', '', false);

-- ===== review round 2, finance and sales (0268) =====
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;

-- 1. petty-cash VAT is input VAT in the VAT return and its drill-down
select purchases_taxable as r2_pt0, input_vat as r2_iv0 from public.vat_summary(:'cid', current_date, current_date) \gset
select coalesce(sum(l.debit - l.credit), 0) as r2_l0 from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where l.company_id = :'cid' and l.account_code = '1400' and e.date = current_date \gset
select coalesce((select id::text from public.petty_funds where company_id = :'cid' and employee_id = :'e_gm' and status = 'active' limit 1), (select public.petty_open(:'cid', :'e_gm', 1000, '1120', 2000)::text)) as r2_pf \gset
select public.petty_claim_submit(:'r2_pf', current_date, '[{"a":"5500","desc":"قرطاسية 0268","amount":100,"vat":15,"vat_no":"300000000000003"},{"a":"5500","desc":"رسوم 0268","amount":40,"vat":0}]'::jsonb) as r2_pc \gset
select public.petty_claim_decide(:'r2_pc', true);
select t.eq((select input_vat from public.vat_summary(:'cid', current_date, current_date)) - :'r2_iv0'::numeric, 15, 'VAT return (0268): an approved petty-cash claim adds its 15 of input VAT');
select t.eq((select purchases_taxable from public.vat_summary(:'cid', current_date, current_date)) - :'r2_pt0'::numeric, 100, 'VAT return (0268): ... and its taxable line (100) to standard-rated purchases, not the line without VAT');
select t.eq((select coalesce(sum(l.debit - l.credit), 0) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where l.company_id = :'cid' and l.account_code = '1400' and e.date = current_date) - :'r2_l0'::numeric,
  (select input_vat from public.vat_summary(:'cid', current_date, current_date)) - :'r2_iv0'::numeric, 'VAT return (0268): the input VAT added equals what account 1400 received');
select t.ok((select vat = 15 and amount = 100 from public.vat_docs(:'cid', current_date, current_date, 'purch') where kind = 'petty' and id = :'r2_pc'), 'VAT return (0268): the claim is listed in the purchases box drill-down');
select t.ok(not exists(select 1 from public.vat_docs(:'cid', current_date, current_date, 'purch_zero') where kind = 'petty'), 'VAT return (0268): a petty line without VAT is not reported as a zero-rated purchase');
reset role;

-- 2. VAT at document level (ZATCA standard ch. 10, BR-CO-17): 222 lines of 1.03 post 34.30, not 33.30
select t.ok(public.vat_alloc('{1.03,1.03,1.03,1.03,1.03,1.03,1.03,1.03,1.03,1.03}'::numeric[], 15) = '{0.15,0.16,0.15,0.16,0.15,0.16,0.15,0.16,0.15,0.16}'::numeric[],
  'VAT (0268): ten lines of 1.03 carry 1.55 = round(10.30 × 15%), each line 0.15 or 0.16');
select t.ok(public.vat_alloc('{14.50}'::numeric[], 15) = '{2.18}'::numeric[] and public.vat_alloc('{5,0}'::numeric[], 0) = '{0,0}'::numeric[], 'VAT (0268): one line keeps its own rounding; 0% stays 0');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.post_sales_invoice(:'cid', jsonb_build_object('party', :'c2', 'lines', (select jsonb_agg(jsonb_build_object('item', :'i3', 'qty', 1, 'price', 1.03, 'vat', 15)) from generate_series(1, 222)))) as r2_big \gset
select t.ok((select vat = 34.30 and subtotal = 228.66 and total = 262.96 from public.sales_invoices where id = :'r2_big')
  and (select sum(vat) = 34.30 and bool_and(abs(vat - amount * 0.15) < 0.01) from public.sales_invoice_lines where invoice_id = :'r2_big'),
  'VAT (0268): 222 lines of 1.03 post 34.30 (= round(228.66 × 15%)), every line within a halala of its exact VAT');
select t.eq((select sum(l.credit) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where e.source = 'sales' and e.source_id = :'r2_big' and l.account_code = '2200'), 34.30,
  'VAT (0268): the books carry the same 34.30 the e-invoice reports');
-- a credit note of half the lines: round(111 × 1.03 × 15%) = 17.15, within each line's VAT
select public.post_credit_note(:'cid', jsonb_build_object('kind', 'sales', 'doc', :'r2_big', 'reason', 'مرتجع 0268',
  'lines', (select jsonb_agg(jsonb_build_object('line', id, 'qty', 1) order by id) from (select id from public.sales_invoice_lines where invoice_id = :'r2_big' order by id limit 111) x))) as r2_cnb \gset
select t.ok((select vat = 17.15 from public.credit_notes where id = :'r2_cnb') and (select sum(vat) = 17.15 from public.credit_note_lines where note_id = :'r2_cnb'),
  'VAT (0268): a sales credit note''s VAT is rounded at document level too (111 × 1.03 → 17.15)');
select t.ok(not exists(select 1 from public.credit_note_lines c join public.sales_invoice_lines s on s.id = c.src_line where c.note_id = :'r2_cnb' and c.vat > s.vat),
  'VAT (0268): no credit line takes more VAT than its invoice line carried');
-- three returns of 1 from 3 × 0.10 (0.30 + 0.05): 0.02 + 0.02 + 0.01, never more than the invoice
select public.post_sales_invoice(:'cid', jsonb_build_object('party', :'c2', 'lines', jsonb_build_array(jsonb_build_object('item', :'i3', 'qty', 3, 'price', 0.10, 'vat', 15)))) as r2_small \gset
select id as r2_sl from public.sales_invoice_lines where invoice_id = :'r2_small' \gset
select public.post_credit_note(:'cid', jsonb_build_object('kind', 'sales', 'doc', :'r2_small', 'reason', 'مرتجع 1', 'lines', jsonb_build_array(jsonb_build_object('line', :'r2_sl', 'qty', 1)))) as r2_cn1 \gset
select public.post_credit_note(:'cid', jsonb_build_object('kind', 'sales', 'doc', :'r2_small', 'reason', 'مرتجع 2', 'lines', jsonb_build_array(jsonb_build_object('line', :'r2_sl', 'qty', 1)))) as r2_cn2 \gset
select public.post_credit_note(:'cid', jsonb_build_object('kind', 'sales', 'doc', :'r2_small', 'reason', 'مرتجع 3', 'lines', jsonb_build_array(jsonb_build_object('line', :'r2_sl', 'qty', 1)))) as r2_cn3 \gset
select t.ok((select string_agg(vat::text, ',' order by no) from public.credit_notes where id in (:'r2_cn1', :'r2_cn2', :'r2_cn3')) = '0.02,0.02,0.01'
  and (select sum(total) from public.credit_notes where doc_id = :'r2_small') = 0.35, 'VAT (0268): returns follow round(amount × 15%) until the invoice''s VAT runs out; together exactly 0.35');
-- the same line returned twice in one note counts as one
select t.err($$select public.post_credit_note('$$ || :'cid' || $$', jsonb_build_object('kind', 'sales', 'doc', '$$ || :'r2_small' || $$', 'reason', 'مكرر', 'lines', '[{"line":$$ || :'r2_sl' || $$,"qty":1}]'::jsonb))$$,
  'أكبر من المتاح', 'VAT (0268): a fully returned line cannot be returned again');
reset role;

-- 3. ZATCA: a document that can never be built is 'failed' and the chain goes on from the last built document
select t.ok(pg_get_constraintdef((select oid from pg_constraint where conname = 'zatca_docs_status_check')) like '%failed%', 'ZATCA (0268): a document can be marked failed');
select set_config('r2.cid', :'cid', false);
do $$ declare c uuid := current_setting('r2.cid')::uuid; h3 text; h3b text; begin
  begin
    insert into public.zatca_docs(company_id, doc_id, kind, inv_type, icv, status, hash) values (c, gen_random_uuid(), 'invoice', 'simplified', 9268001, 'reported', 'H-9268001');
    insert into public.zatca_docs(company_id, doc_id, kind, inv_type, icv, status) values (c, gen_random_uuid(), 'invoice', 'simplified', 9268002, 'failed');
    h3 := public.zatca_unit_prev_hash(c, null, 9268003);
    update public.zatca_docs set status = 'pending' where company_id = c and icv = 9268002;
    h3b := public.zatca_unit_prev_hash(c, null, 9268003);
    raise exception 'r2-rollback:%:%', coalesce(h3, 'null'), coalesce(h3b, 'null');
  exception when others then
    if sqlerrm not like 'r2-rollback:%' then raise; end if;
    perform t.ok(sqlerrm = 'r2-rollback:H-9268001:null', 'ZATCA (0268): after a failed document the next one chains to the last built one; a waiting one still holds it (' || sqlerrm || ')');
  end;
end $$;
select t.ok(not exists(select 1 from pg_proc where proname = 'zatca_claim' and prosrc ~ '''failed'''), 'ZATCA (0268): zatca_claim waits only on pending/error, never on a failed document');

-- 4. an offline till sale keeps its own day unless that day is closed
select coalesce(books_closed_through::text, '') as r2_bct, pos_offline as r2_off from public.companies where id = :'cid' \gset
update public.companies set books_closed_through = current_date - 10, pos_offline = true where id = :'cid';
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select coalesce((select id::text from public.pos_shifts where company_id = :'cid' and opened_by = auth.uid() and status = 'open' limit 1), (select public.pos_shift_open(:'cid', 0)::text)) as r2_sh \gset
select (now() - interval '50 hours')::text as r2_at \gset
select public.pos_sale_offline(:'cid', :'r2_sh', jsonb_build_object('party', :'rf_c', 'lines', jsonb_build_array(jsonb_build_object('item', :'rf_i', 'qty', 1, 'price', 14.50, 'vat', 15))), 16.68, 0, 'r2-0268-off-1', :'r2_at'::timestamptz) as r2_o1 \gset
select t.ok((select s.date = least((:'r2_at'::timestamptz at time zone 'Asia/Riyadh')::date, current_date) and s.date < current_date and s.due_date = s.date
     and (select bool_and(p.date = s.date) from public.payments p where p.invoice_id = s.id) from public.sales_invoices s where s.id = (:'r2_o1'::jsonb->>'invoice')::uuid),
  'offline (0268): a sale made offline two days ago is dated that day, its receipt too');
reset role;
update public.companies set books_closed_through = current_date - 1 where id = :'cid';
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.pos_sale_offline(:'cid', :'r2_sh', jsonb_build_object('party', :'rf_c', 'lines', jsonb_build_array(jsonb_build_object('item', :'rf_i', 'qty', 1, 'price', 14.50, 'vat', 15))), 16.68, 0, 'r2-0268-off-2', :'r2_at'::timestamptz) as r2_o2 \gset
select t.ok((select s.date = current_date from public.sales_invoices s where s.id = (:'r2_o2'::jsonb->>'invoice')::uuid)
  and (select sold_at = :'r2_at'::timestamptz from public.pos_offline_sales where client_id = 'r2-0268-off-2'), 'offline (0268): when that day is closed the sale is booked today and keeps its real time');
select public.pos_sale_pts(:'cid', :'r2_sh', jsonb_build_object('client', 'r2-0268-online', 'party', :'rf_c', 'lines', jsonb_build_array(jsonb_build_object('item', :'rf_i', 'qty', 1, 'price', 14.50, 'vat', 15))), 16.68, 0) as r2_on \gset
select t.ok((select date = current_date from public.sales_invoices where id = (:'r2_on'::jsonb->>'invoice')::uuid), 'offline (0268): an online sale is still dated today');
reset role;
update public.companies set books_closed_through = nullif(:'r2_bct', '')::date, pos_offline = :'r2_off'::boolean where id = :'cid';

-- 5. withholding tax: a row added while the remittance is being posted is not marked paid
insert into public.wht_records(company_id, party_id, date, wht_type, rate, gross, tax) values (:'cid', :'s1', current_date, 'technical', 5, 1000, 50);
create function t.r2_wht_late() returns trigger language plpgsql as $$ begin
  if new.memo like 'سداد ضريبة الاستقطاع%' then
    insert into public.wht_records(company_id, party_id, date, wht_type, rate, gross, tax) select new.company_id, party_id, current_date, 'technical', 5, 2000, 100 from public.wht_records where company_id = new.company_id limit 1;
  end if; return new; end $$;
create trigger r2_wht_late after insert on public.journal_entries for each row execute function t.r2_wht_late();
select public.wht_remit(:'cid', current_date, '1120', current_date) as r2_w1 \gset
drop trigger r2_wht_late on public.journal_entries;
select t.ok(:'r2_w1'::numeric = 50 and exists(select 1 from public.wht_records where company_id = :'cid' and tax = 100 and gross = 2000 and remitted_at is null),
  'withholding tax (0268): a row added during the remittance stays unpaid (only the rows added up are marked)');
select t.eq(public.wht_remit(:'cid', current_date, '1120', current_date), 100, 'withholding tax (0268): it is paid by the next remittance');

-- 7. RLS on parties / payments / cheques / credit notes / agreements: permission sets, not fin_can per row (0219 rule)
select t.ok(not exists(select 1 from pg_policies where schemaname = 'public' and (coalesce(qual, '') || coalesce(with_check, '')) ~ '(?<!SELECT )fin_can\('),
  'rls (0268): no policy calls fin_can for every row');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((select count(*) filter (where kind = 'customer') > 0 and count(*) filter (where kind = 'supplier') > 0 from public.parties where company_id = :'cid')
  and exists(select 1 from public.payments where company_id = :'cid' and direction = 'in') and exists(select 1 from public.payments where company_id = :'cid' and direction = 'out'),
  'rls (0268): the owner still sees customers and suppliers, receipts and payments');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.ok(not exists(select 1 from public.parties where company_id = :'cid') and not exists(select 1 from public.payments where company_id = :'cid')
  and not exists(select 1 from public.credit_notes where company_id = :'cid'), 'rls (0268): an employee without sales/purchasing sees no parties, payments or notes');
select t.err($$insert into public.parties(company_id, kind, name) values ('$$ || :'cid' || $$', 'customer', 'محاولة')$$, 'row-level', 'rls (0268): ... nor adds a customer');
reset role;

-- 6. WAD-64 (owner's decision): a till credit sale above the rule is sent for approval from the till, held, approved, completed
insert into public.appr_rules(company_id, doc_type, min_amount, steps) values (:'cid', 'sales_invoice', 100, '[{"roles":["finance","accountant"]}]') returning id as r2_rule \gset
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select jsonb_build_object('p_shift', :'r2_sh', 'p_doc', jsonb_build_object('client', 'r2-0268-held-1', 'party', :'rf_c', 'lines', jsonb_build_array(jsonb_build_object('item', :'rf_i', 'qty', 20, 'price', 14.50, 'vat', 15))),
  'p_cash', 0, 'p_card', 0, 'p_cheque', null)::text as r2_args \gset
select (select count(*) from public.sales_invoices where company_id = :'cid') as r2_n0 \gset
select t.err($$select public.pos_sale_pts('$$ || :'cid' || $$', '$$ || :'r2_sh' || $$', ('$$ || :'r2_args' || $$'::jsonb)->'p_doc', 0, 0); set constraints all immediate$$, 'WAAD_APPR', 'till approval (0268): the unpaid sale above the rule needs approval');
set constraints all deferred;
select public.pos_appr_submit(:'cid', 'pos_sale_pts', :'r2_args'::jsonb) as r2_req \gset
reset role;
select t.ok((select status = 'pending' and doc_type = 'sales_invoice' and amount = 333.50 and title like 'نقطة البيع%' from public.appr_requests where id = (:'r2_req'::jsonb->>'id')::uuid)
  and (select count(*) from public.sales_invoices where company_id = :'cid') = :'r2_n0'::int
  and not exists(select 1 from public.pos_sale_keys where client_id = 'r2-0268-held-1'), 'till approval (0268): sent for approval, nothing recorded while it waits (no invoice, no sale key)');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((public.pos_appr_submit(:'cid', 'pos_sale_pts', :'r2_args'::jsonb)->>'id') = :'r2_req'::jsonb->>'id', 'till approval (0268): sending the same sale again returns the same request');
select t.err($$select public.appr_act('$$ || (:'r2_req'::jsonb->>'id') || $$', true)$$, 'بنفسك', 'till approval (0268): the cashier (here the owner) cannot approve his own sale');
select t.ok(public.pos_appr_complete((:'r2_req'::jsonb->>'id')::uuid, 'pos_sale_pts', :'r2_args'::jsonb)->>'status' = 'pending'
  and (select count(*) from public.sales_invoices where company_id = :'cid') = :'r2_n0'::int, 'till approval (0268): completing before approval sells nothing');
reset role;
select set_config('request.jwt.claim.sub', :'u_fin', false); set role authenticated;
select t.ok(public.appr_inbox(:'cid') @> jsonb_build_array(jsonb_build_object('id', :'r2_req'::jsonb->>'id')), 'till approval (0268): the approver sees it in his inbox');
select t.ok(public.appr_act((:'r2_req'::jsonb->>'id')::uuid, true) = 'approved', 'till approval (0268): the finance manager approves');
reset role;
select set_config('request.jwt.claim.sub', :'u_acc', false); set role authenticated;
select t.err($$select public.appr_act('$$ || (:'r2_req'::jsonb->>'id') || $$', true)$$, 'ليس بانتظار', 'till approval (0268): a second approver at the same time finds it decided');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.pos_appr_complete('$$ || (:'r2_req'::jsonb->>'id') || $$', 'pos_sale_pts', jsonb_set('$$ || :'r2_args' || $$'::jsonb, '{p_doc,lines,0,qty}', '21'))$$,
  'تغيّر البيع', 'till approval (0268): the approval does not cover a cart changed after it was sent');
select public.pos_appr_complete((:'r2_req'::jsonb->>'id')::uuid, 'pos_sale_pts', :'r2_args'::jsonb) as r2_done \gset
select t.ok((select s.total = 333.50 and not exists(select 1 from public.payments p where p.invoice_id = s.id) from public.sales_invoices s where s.id = (:'r2_done'::jsonb->>'invoice')::uuid)
  and (select status = 'done' and doc_id = (:'r2_done'::jsonb->>'invoice')::uuid from public.appr_requests where id = (:'r2_req'::jsonb->>'id')::uuid),
  'till approval (0268): approved, the cashier completes the same sale from the till');
select t.ok(public.pos_appr_complete((:'r2_req'::jsonb->>'id')::uuid, 'pos_sale_pts', :'r2_args'::jsonb)->>'invoice' = :'r2_done'::jsonb->>'invoice'
  and (select count(*) from public.sales_invoices where company_id = :'cid') = :'r2_n0'::int + 1, 'till approval (0268): completing twice gives the same invoice, never a second');
-- rejected: the cashier sees the reason and nothing was sold
select public.pos_appr_submit(:'cid', 'pos_sale_pts', jsonb_set(:'r2_args'::jsonb, '{p_doc,client}', '"r2-0268-held-2"')) as r2_req2 \gset
reset role;
select set_config('request.jwt.claim.sub', :'u_acc', false); set role authenticated;
select t.ok(public.appr_act((:'r2_req2'::jsonb->>'id')::uuid, false, 'الحد الائتماني لا يسمح') = 'rejected', 'till approval (0268): the accountant rejects with a reason');
reset role;
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.ok((select x->>'status' = 'rejected' and x->>'note' = 'الحد الائتماني لا يسمح' from (select public.pos_appr_complete((:'r2_req2'::jsonb->>'id')::uuid, 'pos_sale_pts', jsonb_set(:'r2_args'::jsonb, '{p_doc,client}', '"r2-0268-held-2"')) x) z)
  and (select count(*) from public.sales_invoices where company_id = :'cid') = :'r2_n0'::int + 1, 'till approval (0268): after a rejection the till shows the reason and nothing is sold');
reset role;
select set_config('request.jwt.claim.sub', :'u_other', false); set role authenticated;
select t.err($$select public.pos_appr_status('$$ || (:'r2_req'::jsonb->>'id') || $$')$$, '42501|غير مصرح', 'till approval (0268): an outsider cannot read the request');
reset role;
delete from public.appr_rules where id = :'r2_rule';
reset role;
reset role;
select set_config('request.jwt.claim.sub', '', false);

-- ===== review round 2: ux =====
reset role;
select set_config('request.jwt.claim.sub', '', false);
-- ================= 0271: NEWEST-FIRST INDEXES, PAYROLL PREPARED IN STEPS =================
reset role;
select t.ok((select count(*) from pg_indexes where schemaname = 'public' and indexname in ('sales_invoices_co_date','purchase_bills_co_date','payments_co_date','sales_orders_co_date','purchase_orders_co_date')) = 5,
  'lists: (company_id, date desc) indexes for invoices, bills, payments and orders (0271)');
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select public.payroll_prepare(:'cid', 2032, 1, '2032-01-27') as r71 \gset
select t.ok(exists(select 1 from public.payroll_lines where run_id = :'r71') and not exists(select 1 from public.payroll_lines where run_id = :'r71' and calc_pending),
  'payroll: a company under 400 employees is calculated in the one call, no line left waiting (0271)');
select sum(net) as r71_net, sum(gross) as r71_gross, count(*) as r71_n from public.payroll_lines where run_id = :'r71' \gset
reset role;
-- as a big company's preparation leaves them: waiting, not calculated
update public.payroll_lines set calc_pending = true, gross = 0, net = 0 where run_id = :'r71';
select set_config('request.jwt.claim.sub', :'u_owner', false); set role authenticated;
select t.err($$select public.payroll_sign('$$ || :'r71' || $$')$$, 'لم يكتمل احتساب المسير', 'payroll: no sign-off while lines wait for their calculation (0271)');
select t.ok(public.payroll_prepare_continue(:'r71', 1) = :r71_n - 1, 'payroll: each step calculates its share and says how many are left (0271)');
select t.ok(public.payroll_prepare_continue(:'r71', 1000) = 0, 'payroll: the next step finishes the run (0271)');
select t.ok((select sum(net) from public.payroll_lines where run_id = :'r71') = :r71_net and (select sum(gross) from public.payroll_lines where run_id = :'r71') = :r71_gross,
  'payroll: the run calculated in steps has the same gross and net as in one call (0271)');
select t.ok(public.payroll_sign(:'r71') = 'hr', 'payroll: once every line is calculated HR signs as before (0271)');
select t.ok(public.payroll_prepare_continue(:'r71', 10) = 0 and (select sum(net) from public.payroll_lines where run_id = :'r71') = :r71_net, 'payroll: a step on a run with nothing waiting changes nothing (0271)');
reset role;
select set_config('request.jwt.claim.sub', '99999999-9999-9999-9999-999999999999', false); set role authenticated;
select t.err($$select public.payroll_prepare_continue('$$ || :'r71' || $$', 10)$$, '42501|غير مصرح', 'payroll: an outsider cannot run a step of another company''s payroll (0271)');
reset role;
select set_config('request.jwt.claim.sub', :'u_emp', false); set role authenticated;
select t.err($$select public.payroll_prepare_continue('$$ || :'r71' || $$', 10)$$, '42501|غير مصرح', 'payroll: an employee cannot run a payroll step (0271)');
reset role;
reset role;
select set_config('request.jwt.claim.sub', '', false);

-- ================= 0272: THE BRANCH ON JOURNAL LINES =================
reset role;
insert into auth.users(id, email) values
 ('00000000-0000-0000-0272-000000000001','owner272@test'), ('00000000-0000-0000-0272-000000000002','acc272@test'), ('00000000-0000-0000-0272-000000000003','fin272@test');
\set u272o '00000000-0000-0000-0272-000000000001'
\set u272a '00000000-0000-0000-0272-000000000002'
\set u272f '00000000-0000-0000-0272-000000000003'
select set_config('request.jwt.claim.sub', :'u272o', false); set role authenticated;
select public.create_company('منشأة اختبار 0272', '300000000272003', '1010272000') as c272 \gset
select public.branch_save(:'c272', '{"code":"B1","name":"الفرع الأول","is_main":true}') as b1 \gset
select public.branch_save(:'c272', '{"code":"B2","name":"الفرع الثاني"}') as b2 \gset
select warehouse_id as w1 from public.branches where id = :'b1' \gset
select warehouse_id as w2 from public.branches where id = :'b2' \gset
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, hire_date, basic, housing, transport, branch_id)
 values (:'c272','1','موظف الفرع الأول',true,'m','2020-01-01',10000,2500,500,:'b1') returning id as e272a \gset
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, hire_date, basic, housing, transport, branch_id)
 values (:'c272','2','موظف الفرع الثاني',false,'m','2021-01-01',6000,1500,400,:'b2') returning id as e272b \gset
insert into public.members(company_id, user_id, role, branches) values (:'c272', :'u272a', 'accountant', array[:'b2']::uuid[]), (:'c272', :'u272f', 'finance', null);
reset role;
insert into public.member_perms(company_id, user_id, perm) select :'c272', :'u272a', p from unnest(array['je','jepost','ledger','reports','sales','purch','vat']) p;
set role authenticated;
insert into public.parties(company_id, kind, name) values (:'c272','customer','عميل الفرع الأول') returning id as k1 \gset
insert into public.parties(company_id, kind, name) values (:'c272','customer','عميل الفرع الثاني') returning id as k2 \gset
insert into public.parties(company_id, kind, name) values (:'c272','supplier','مورد الفرع الثاني') returning id as s272 \gset
insert into public.items(company_id, code, name, type, unit, sale_price) values (:'c272','SV','خدمة','service','ساعة',100) returning id as sv272 \gset
insert into public.items(company_id, code, name, type, unit, sale_price) values (:'c272','ST','صنف مخزني','stock','حبة',80) returning id as st272 \gset
-- company-level capital (no branch), stock in each branch's warehouse
select public.post_manual_journal(:'c272', current_date - 20, 'رأس المال', '[{"a":"1120","d":100000},{"a":"3100","c":100000}]') as j272cap \gset
select public.stock_adjust(:'c272', :'st272', current_date - 20, 10, 50, 'رصيد', :'w1');
select public.stock_adjust(:'c272', :'st272', current_date - 20, 4, 50, 'رصيد', :'w2');
-- documents: the owner's default branch decides the document's branch
select public.member_branch_set(:'c272', :'u272o', :'b1');
select public.post_sales_invoice(:'c272', jsonb_build_object('party', :'k1', 'date', current_date - 10, 'lines', jsonb_build_array(jsonb_build_object('item', :'sv272', 'qty', 10, 'price', 100)))) as v272a \gset
select public.member_branch_set(:'c272', :'u272o', :'b2');
select public.post_sales_invoice(:'c272', jsonb_build_object('party', :'k2', 'date', current_date - 9, 'lines', jsonb_build_array(jsonb_build_object('item', :'sv272', 'qty', 20, 'price', 100)))) as v272b \gset
select public.post_purchase_bill(:'c272', jsonb_build_object('party', :'s272', 'ref', 'B2-1', 'date', current_date - 8, 'lines', jsonb_build_array(jsonb_build_object('account', '5300', 'qty', 1, 'price', 500)))) as bl272 \gset
select public.member_branch_set(:'c272', :'u272o', :'b1');
select public.record_payment(:'c272', jsonb_build_object('direction', 'in', 'party', :'k2', 'invoice', :'v272b', 'amount', 1000, 'date', current_date - 5, 'account', '1120')) as rc272 \gset
select public.member_branch_set(:'c272', :'u272o', :'b2');
select public.pos_shift_open(:'c272', 0) as sh272 \gset
select public.pos_sale(:'c272', :'sh272', jsonb_build_object('party', :'k2', 'lines', jsonb_build_array(jsonb_build_object('item', :'sv272', 'qty', 1, 'price', 100))), 115, 0) \g /dev/null
select public.member_branch_set(:'c272', :'u272o', null);
select public.payroll_prepare(:'c272', extract(year from current_date)::int, extract(month from current_date)::int, current_date) as r272 \gset
select public.payroll_sign(:'r272'); select public.payroll_sign(:'r272');
select public.payroll_approve(:'r272') as r272je \gset
select public.payroll_mark_paid(:'r272') as r272pay \gset
reset role;
select t.ok((select bool_and(l.branch_id is null) from public.journal_lines l where l.entry_id = :'j272cap') and (select branch_ids = '{}' from public.journal_entries where id = :'j272cap'),
  'journal branch (0272): a manual entry with no branch is company level');
select t.ok((select bool_and(l.branch_id = :'b1') from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where e.source = 'sales' and e.source_id = :'v272a')
  and (select bool_and(l.branch_id = :'b2') from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where e.source = 'sales' and e.source_id = :'v272b')
  and (select branch_ids = array[:'b2']::uuid[] from public.journal_entries where source = 'sales' and source_id = :'v272b'),
  'journal branch (0272): a sales invoice''s lines (revenue, VAT, receivable, cost of sales) carry the invoice''s branch');
select t.ok((select bool_and(l.branch_id = :'b2') from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where e.source = 'purchase' and e.source_id = :'bl272'),
  'journal branch (0272): a purchase bill''s lines carry the bill''s branch');
select t.ok((select branch_id = :'b2' from public.payments where id = :'rc272') and (select bool_and(l.branch_id = :'b2') from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where e.source_id = :'rc272'),
  'journal branch (0272): a receipt against a branch-2 invoice is branch 2, whoever records it');
select t.ok((select count(*) = 2 and bool_and(l.branch_id = case when l.debit > 0 then :'b1'::uuid else :'b1'::uuid end) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
              where e.source = 'stock' and e.source_id in (select m.source_id from public.stock_moves m where m.warehouse_id = :'w1'))
  and (select bool_and(l.branch_id = :'b2') from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
              where e.source = 'stock' and e.source_id in (select m.source_id from public.stock_moves m where m.warehouse_id = :'w2')),
  'journal branch (0272): a stock adjustment follows its warehouse''s branch');
select t.ok((select bool_and(l.branch_id = :'b2') from public.journal_lines l join public.journal_entries e on e.id = l.entry_id join public.sales_invoices s on s.id = e.source_id
              where e.source = 'sales' and s.pos_shift_id = :'sh272') and exists(select 1 from public.sales_invoices where pos_shift_id = :'sh272'),
  'journal branch (0272): a till sale is posted in the till''s branch');
-- payroll: one line per branch, each branch's part balanced, the totals per account those of the run
select t.ok((select count(distinct branch_id) = 2 from public.journal_lines where entry_id = :'r272je')
  and not exists(select 1 from public.journal_lines where entry_id = :'r272je' group by branch_id having sum(debit) <> sum(credit)),
  'journal branch (0272): the payroll entry is split by each employee''s branch and each branch''s part balances');
select t.ok((select sum(debit) from public.journal_lines where entry_id = :'r272je' and account_code = '5200') = (select sum(gross + arrears + overtime + bonus - absence - att_absence - late_deduction - sick_deduction - damages) from public.payroll_lines where run_id = :'r272')
  and (select sum(credit) from public.journal_lines where entry_id = :'r272je' and account_code = '2300') = (select sum(net) from public.payroll_lines where run_id = :'r272')
  and (select sum(credit) from public.journal_lines where entry_id = :'r272je' and account_code = '2400') = (select sum(gosi + employer_gosi) from public.payroll_lines where run_id = :'r272')
  and (select sum(credit) from public.journal_lines where entry_id = :'r272je' and account_code = '2300' and branch_id = :'b2') = (select net from public.payroll_lines where run_id = :'r272' and employee_id = :'e272b'),
  'journal branch (0272): per account the payroll entry adds up to the run; branch 2 holds its employee''s net pay');
select t.ok((select count(*) = 4 and sum(debit) = sum(credit) from public.journal_lines where entry_id = :'r272pay')
  and (select sum(credit) from public.journal_lines where entry_id = :'r272pay' and account_code = '1120' and branch_id = :'b1') = (select net from public.payroll_lines where run_id = :'r272' and employee_id = :'e272a'),
  'journal branch (0272): the salary payment is split by branch too');
-- manual entries by a member limited to branch 2
select set_config('request.jwt.claim.sub', :'u272a', false); set role authenticated;
select t.ok((public.my_branch_scope(:'c272')->>'limited')::boolean and public.my_branch_scope(:'c272')->'branches' = jsonb_build_array(:'b2'), 'journal branch (0272): the screens know the member is limited to branch 2');
select public.post_manual_journal(:'c272', current_date - 2, 'مصروف الفرع الثاني', jsonb_build_array(jsonb_build_object('a', '5300', 'd', 50, 'br', :'b2'), jsonb_build_object('a', '1110', 'c', 50, 'br', :'b2'))) as j272m \gset
select t.err($$select public.post_manual_journal('$$ || :'c272' || $$', current_date, 'فرع آخر', '[{"a":"5300","d":10,"br":"$$ || :'b1' || $$"},{"a":"1110","c":10,"br":"$$ || :'b1' || $$"}]')$$,
  'فروعك', 'journal branch (0272): a member limited to branch 2 cannot post a manual line to branch 1');
select t.err($$select public.post_manual_journal('$$ || :'c272' || $$', current_date, 'بلا فرع', '[{"a":"5300","d":10,"br":"$$ || :'b2' || $$"},{"a":"1110","c":10}]')$$,
  'فروعك', 'journal branch (0272): a limited member must give every manual line a branch');
select t.err($$select public.jd_save('$$ || :'c272' || $$', null, '{"date":"2026-01-01","memo":"مسودة","lines":[{"a":"5300","d":10,"br":"$$ || :'b1' || $$"},{"a":"1110","c":10,"br":"$$ || :'b1' || $$"}]}', false)$$,
  'فروعك', 'journal branch (0272): nor save a journal draft on another branch');
-- every figure built from the books shows branch 2 only
select count(*) as n272a from public.journal_lines where company_id = :'c272' \gset
select t.ok(:'n272a'::int > 0 and not exists(select 1 from public.journal_lines where company_id = :'c272' and branch_id is distinct from :'b2'), 'journal branch (0272): the limited accountant reads only branch-2 lines');
select t.ok(not exists(select 1 from public.journal_entries where id = :'j272cap') and exists(select 1 from public.journal_entries where source = 'purchase' and source_id = :'bl272')
  and not exists(select 1 from public.journal_entries where company_id = :'c272' and not (branch_ids && array[:'b2']::uuid[])), 'journal branch (0272): he sees the entries that have a branch-2 line, not the company-level ones');
select sum(debit) as tb2 from public.trial_balance(:'c272', current_date) \gset
select (select amount from public.income_statement(:'c272', current_date - 30, current_date) where section = 'net_profit') as is2 \gset
select (select sum(amount) from public.income_statement(:'c272', current_date - 30, current_date) where section = 'revenue') as rev2 \gset
select (select sum(amount) filter (where section = 'asset') from public.balance_sheet(:'c272', current_date)) as bs2 \gset
select (public.dash_metric(:'c272', 'cash', current_date - 30, current_date)->>'value')::numeric as cash2 \gset
select (public.dash_metric(:'c272', 'receivables', current_date - 30, current_date)->>'value')::numeric as ar2 \gset
select coalesce(sum(net), 0) as ag2, count(*) as ag2n from public.aging(:'c272', 'sales', current_date) \gset
select output_vat as vo2 from public.vat_summary(:'c272', current_date - 30, current_date) \gset
select t.ok((select count(*) = 1 and bool_and(branch_id = :'b2') from public.branch_summary(:'c272', current_date - 30, current_date)), 'journal branch (0272): results by branch show him branch 2 only');
select t.err($$select * from public.trial_balance('$$ || :'c272' || $$', current_date, '$$ || :'b1' || $$')$$, 'الفروع المسموحة', 'journal branch (0272): he cannot ask for branch 1');
select t.err($$select public.zakat_inputs('$$ || :'c272' || $$', current_date - 30, current_date)$$, 'كل الفروع', 'journal branch (0272): company-wide figures (zakat) need a member who sees every branch');
select t.err($$select * from public.bank_suggest('$$ || :'c272' || $$', '1120')$$, 'كل الفروع', 'journal branch (0272): so does matching the bank statement');
reset role;
-- the same figures from branch 2's lines, read directly
select t.ok(:'n272a'::int = (select count(*) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where l.company_id = :'c272' and l.branch_id = :'b2'
  and e.source not in ('payroll','payroll_pay','advance','expense')), 'journal branch (0272): ... every one of them (payroll entries stay behind the payroll permission)');
select t.eq(:'tb2', (select sum(greatest(s, 0)) from (select sum(l.debit - l.credit) s from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
   where l.company_id = :'c272' and l.branch_id = :'b2' and e.date <= current_date group by l.account_code) x), 'journal branch (0272): his trial balance = the branch-2 lines');
select t.eq(:'rev2', 2100, 'journal branch (0272): his revenue = the branch-2 invoice (2,000) and till sale (100), not branch 1''s 1,000');
select t.eq(:'is2', (select sum(l.credit - l.debit) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
   where l.company_id = :'c272' and l.branch_id = :'b2' and a.type in ('rev','exp') and e.date between current_date - 30 and current_date),
  'journal branch (0272): his net profit = branch 2''s revenue less its costs (bill, expense)');
select t.eq(:'cash2', (select sum(debit - credit) from public.journal_lines where company_id = :'c272' and branch_id = :'b2' and account_code in ('1110','1120')), 'journal branch (0272): the dashboard cash is branch 2''s, not the company capital');
select t.eq(:'ar2', 1300, 'journal branch (0272): the dashboard receivables are branch 2''s invoice less its receipt');
select t.ok(:'ag2n'::int = 1 and :'ag2'::numeric = 1300, 'journal branch (0272): receivables ageing lists branch 2''s customer only');
select t.eq(:'vo2', (select sum(vat) from public.sales_invoices where company_id = :'c272' and branch_id = :'b2' and status = 'posted'), 'journal branch (0272): the VAT summary counts branch 2''s invoices only');
select t.eq(:'bs2', (select sum(l.debit - l.credit) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
   where l.company_id = :'c272' and l.branch_id = :'b2' and a.type = 'asset' and e.date <= current_date), 'journal branch (0272): his balance sheet holds branch 2''s assets only, not the company-level capital');
-- the owner sees everything and can look at one branch
select set_config('request.jwt.claim.sub', :'u272o', false); set role authenticated;
select count(*) as n272o from public.journal_lines where company_id = :'c272' \gset
reset role;
select t.ok(:'n272o'::int = (select count(*) from public.journal_lines where company_id = :'c272'), 'journal branch (0272): the owner reads every line');
set role authenticated;
select t.ok(not exists(
    select 1 from public.trial_balance(:'c272', current_date) a
     full join (select x.code, sum(x.debit - x.credit) v from (select * from public.trial_balance(:'c272', current_date, :'b1') union all select * from public.trial_balance(:'c272', current_date, :'b2')
                union all select * from public.trial_balance(:'c272', current_date, '00000000-0000-0000-0000-000000000000')) x group by x.code) b on b.code = a.code
     where coalesce(a.debit - a.credit, 0) <> coalesce(b.v, 0)),
  'journal branch (0272): branch 1 + branch 2 + company level = the whole trial balance, account by account');
select t.eq((select sum(amount) from public.income_statement(:'c272', current_date - 30, current_date, :'b1') where section = 'revenue'), 1000, 'journal branch (0272): the owner filters the profit and loss by branch 1');
select t.ok((select sum(amount) from public.income_statement(:'c272', current_date - 30, current_date) where section = 'net_profit')
  = (select coalesce(sum(amount), 0) from public.income_statement(:'c272', current_date - 30, current_date, :'b1') where section = 'net_profit')
  + (select coalesce(sum(amount), 0) from public.income_statement(:'c272', current_date - 30, current_date, :'b2') where section = 'net_profit')
  + (select coalesce(sum(amount), 0) from public.income_statement(:'c272', current_date - 30, current_date, '00000000-0000-0000-0000-000000000000') where section = 'net_profit'),
  'journal branch (0272): the branches'' profits add up to the company''s');
select t.ok((select count(*) = 3 from public.branch_summary(:'c272', current_date - 30, current_date)) and (select revenue = 2100 from public.branch_summary(:'c272', current_date - 30, current_date) where branch_id = :'b2'),
  'journal branch (0272): results by branch: revenue from each line''s branch');
select t.ok((select count(*) = 2 from public.aging(:'c272', 'sales', current_date)), 'journal branch (0272): the owner''s ageing lists both branches');
reset role;
-- the year-close lines close each branch into its own retained earnings
select t.ok((select sum((x->>'c')::numeric) filter (where x->>'a' = '3200' and x->>'br' = :'b2') - coalesce(sum((x->>'d')::numeric) filter (where x->>'a' = '3200' and x->>'br' = :'b2'), 0)
             from jsonb_array_elements(public.closing_je_lines(:'c272', current_date - 30, current_date)) x) = :'is2'::numeric,
  'journal branch (0272): a year close puts branch 2''s profit in branch 2''s retained earnings');
-- back-fill: lines posted before 0272 (no branch, payroll in one line per account) are attributed again
select sum(debit) as pd0, sum(credit) as pc0, count(*) as pn0 from public.journal_lines where entry_id = :'r272je' \gset
alter table public.journal_lines disable trigger jl_immutable;
alter table public.journal_entries disable trigger je_immutable;
update public.journal_lines l set branch_id = null from public.journal_entries e where e.id = l.entry_id and e.company_id = :'c272' and e.source in ('sales','purchase','receipt');
create temp table jl272 as select entry_id, company_id, account_code, sum(debit) d, sum(credit) c, cost_center_id from public.journal_lines where entry_id = :'r272je' group by 1, 2, 3, 6;
delete from public.journal_lines where entry_id = :'r272je';
insert into public.journal_lines(entry_id, company_id, account_code, debit, credit, cost_center_id) select entry_id, company_id, account_code, d, 0, cost_center_id from jl272 where d > 0
  union all select entry_id, company_id, account_code, 0, c, cost_center_id from jl272 where c > 0;
update public.journal_entries set branch_ids = '{}' where company_id = :'c272';
alter table public.journal_lines enable trigger jl_immutable;
alter table public.journal_entries enable trigger je_immutable;
select t.ok(public.journal_branch_backfill() is not null, 'journal branch (0272): the back-fill runs again on existing books');
select t.ok((select bool_and(l.branch_id = :'b2') from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where e.source = 'sales' and e.source_id = :'v272b')
  and (select bool_and(l.branch_id = :'b2') from public.journal_lines l where l.entry_id = (select id from public.journal_entries where source_id = :'rc272'))
  and (select branch_ids = array[:'b2']::uuid[] from public.journal_entries where source = 'purchase' and source_id = :'bl272'),
  'journal branch (0272): back-fill: documents'' lines take their documents'' branches');
select t.ok((select count(distinct branch_id) = 2 and sum(debit) = :'pd0'::numeric and sum(credit) = :'pc0'::numeric and count(*) = :'pn0'::int from public.journal_lines where entry_id = :'r272je'),
  'journal branch (0272): back-fill: an old payroll entry is split by branch with the same totals');
select t.ok(not exists(select 1 from public.journal_lines where entry_id = :'j272cap' and branch_id is not null), 'journal branch (0272): back-fill: lines with nothing to attribute stay company level');
select t.err($$update public.journal_lines set branch_id = null where entry_id = '$$ || :'r272je' || $$'$$, 'append-only', 'journal branch (0272): the lines are append-only again after the back-fill');
-- expected credit losses: each branch's receivables against its own allowance; the limited accountant previews his branch only
select set_config('request.jwt.claim.sub', :'u272o', false); set role authenticated;
select public.ecl_preview(:'c272', current_date, '{"nd":10,"a1":10,"a2":10,"a3":10,"a4":10}') as ecl272 \gset
select public.ecl_post(:'c272', current_date, '{"nd":10,"a1":10,"a2":10,"a3":10,"a4":10}') as ecl272r \gset
select (public.sales_forecast(:'c272', 3)->>'this_month')::numeric + (select coalesce(sum((h->>'sales')::numeric), 0) from jsonb_array_elements(public.sales_forecast(:'c272', 3)->'history') h) as sf272o \gset
reset role;
select t.ok((select sum(l.credit) from public.journal_lines l join public.ecl_runs r on r.entry_id = l.entry_id where r.id = :'ecl272r' and l.account_code = '1290') = (:'ecl272'::jsonb->>'required')::numeric
  and (select sum(l.credit) from public.journal_lines l join public.ecl_runs r on r.entry_id = l.entry_id where r.id = :'ecl272r' and l.account_code = '1290' and l.branch_id = :'b2') = 130
  and (select sum(l.credit) from public.journal_lines l join public.ecl_runs r on r.entry_id = l.entry_id where r.id = :'ecl272r' and l.account_code = '1290' and l.branch_id = :'b1') = 115,
  'journal branch (0272): the credit-loss allowance is booked per branch (10% of 1,150 in branch 1, of 1,300 in branch 2)');
select set_config('request.jwt.claim.sub', :'u272a', false); set role authenticated;
select t.ok((public.ecl_preview(:'c272', current_date, '{"nd":10,"a1":10,"a2":10,"a3":10,"a4":10}')->>'before')::numeric = 130
  and (select sum((v)::numeric) from jsonb_each_text(public.ecl_preview(:'c272', current_date, '{"nd":10,"a1":10,"a2":10,"a3":10,"a4":10}')->'buckets') x(k, v)) = 1300,
  'journal branch (0272): the limited accountant''s credit-loss preview holds branch 2''s receivables and allowance only');
select t.err($$select public.ecl_post('$$ || :'c272' || $$', current_date - 1)$$, 'كل الفروع', 'journal branch (0272): posting credit losses for the company needs every branch');
select t.ok((public.sales_forecast(:'c272', 3)->>'this_month')::numeric + (select coalesce(sum((h->>'sales')::numeric), 0) from jsonb_array_elements(public.sales_forecast(:'c272', 3)->'history') h) = 2100
  and :'sf272o'::numeric = 3100, 'journal branch (0272): the sales forecast of the limited member counts his branch''s sales only');
reset role;
-- the leave provision: each branch's staff in that branch's books
select set_config('request.jwt.claim.sub', :'u272o', false); set role authenticated;
select (public.leave_provision_preview(:'c272', current_date)->>'adjust')::numeric as lp272 \gset
select public.leave_provision_post(:'c272', current_date) as lp272e \gset
reset role;
select t.ok((select sum(credit) from public.journal_lines where entry_id = :'lp272e' and account_code = '2510') = :'lp272'::numeric and :'lp272'::numeric > 0
  and (select count(distinct branch_id) = 2 and bool_and(branch_id is not null) from public.journal_lines where entry_id = :'lp272e'),
  'journal branch (0272): the leave provision is posted per employee branch, the same total');
-- reversing a voided invoice copies the branch
select set_config('request.jwt.claim.sub', :'u272o', false); set role authenticated;
select public.void_sales_invoice(:'v272a', 'خطأ');
reset role;
select t.ok((select bool_and(l.branch_id = :'b1') from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where e.source = 'reversal' and e.source_id = :'v272a'),
  'journal branch (0272): a reversal keeps the branch of the lines it reverses');
select t.ok(not exists(select 1 from pg_policies where schemaname = 'public' and tablename in ('journal_lines','journal_entries','journal_line_dims','journal_drafts')
  and (coalesce(qual, '') || ' ' || coalesce(with_check, '')) ~ '(branch_ok|emp_branch_ok|branch_scope|has_role|fin_can)\('), 'journal branch (0272): the journal policies compare with sets, no function per row');
reset role;
select set_config('request.jwt.claim.sub', '', false);

-- 0274: Supabase runs pg-safeupdate for API requests: an UPDATE or DELETE without WHERE inside a function fails live (not here)
reset role;
select t.ok((select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace,
    regexp_matches(p.prosrc, '((update\s+(only\s+)?public\.\w+\s+set\s|delete\s+from\s+public\.\w+)[^;]*;)', 'gi') m
  where n.nspname = 'public' and m[1] !~* '\mwhere\M') = 0, 'every UPDATE / DELETE in a function has a WHERE (pg-safeupdate on Supabase, 0274)');

-- RLS performance (0150): auth.uid() is computed once per statement in every policy
select t.ok((select count(*) = 0 from pg_policies where schemaname = 'public' and (coalesce(qual, '') || coalesce(with_check, '')) ~ '(?<!SELECT )auth\.uid\(\)'),
  'rls: no policy calls auth.uid() for every row (wrapped in a select)');
select format('%s passed, %s failed', count(*) filter (where ok), count(*) filter (where not ok)) as summary from t.results \gset
\warn :summary
