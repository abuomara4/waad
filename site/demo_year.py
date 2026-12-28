"""A whole year in the life of the public demo's company (used by site/screens.py with DEMO_OUT only, on a throwaway local server).
Everybody and every amount is invented. Money goes through the system's own functions (bills, invoices, receipts, payments, payroll), so the books
balance; only raw facts (people, punches, leaves) are written straight. The figures are those the owner chose (2026-12-28): about 260 people, six
branches, SAR 32M of sales. The same day gives the same company: every «chance» is a digest of a text, never random().
  books(cid)   right after demo_seed: branches, people, customers, suppliers, last year's totals, twelve months of trade, the budget
  people(cid)  at the end, when everybody is hired: punches, leaves, contracts, eleven paid payrolls and this month's draft"""

HELP = r"""
create or replace function pg_temp.h(t text) returns double precision language sql immutable as $f$ select ('x' || substr(md5(t), 1, 8))::bit(32)::bigint / 4294967296.0::double precision $f$;
create or replace function pg_temp.pick(a text[], t text) returns text language sql immutable as $f$ select a[1 + floor(pg_temp.h(t) * cardinality(a))::int] $f$;
create or replace function pg_temp.iban(n bigint) returns text language sql immutable as $f$ select 'SA' || lpad((98 - ((b || '281000')::numeric % 97))::text, 2, '0') || b from (select '80' || lpad(n::text, 18, '0') b) x $f$;
create or replace function pg_temp.m0() returns date language sql stable as $f$ select (date_trunc('month', public.riyadh_today()) - interval '11 months')::date $f$;   -- the first of the twelve months
"""
OWNER = r"""perform set_config('request.jwt.claim.sub', gm::text, false), set_config('request.jwt.claims', json_build_object('sub', gm, 'role', 'authenticated', 'aal', 'aal2')::text, false);"""

def books(cid): return HELP + (r"""
do $d$
#variable_conflict use_column
declare c uuid := '%(c)s'; t date := public.riyadh_today(); m0 date := pg_temp.m0(); gm uuid := (select user_id from public.members where company_id = c and role = 'owner'); br uuid[]; r record; i int; mm int; k int; a date; z date; v uuid; tot numeric; tgt numeric;
  -- thousands of riyals a month: 32 million in the twelve months
  sales numeric[] := array[2294, 2355, 2471, 2417, 2609, 2555, 2670, 2702, 2802, 2863, 2971, 2899]; ls jsonb; d date; seed text; part numeric; q numeric; vo numeric; vi numeric; dept uuid;
  -- invented names: first / English, family / English
  ms text[] := array['ماجد/Majed','تركي/Turki','فهد/Fahad','سلطان/Sultan','ناصر/Nasser','عبدالله/Abdullah','خالد/Khalid','سعود/Saud','مشعل/Mishal','وليد/Waleed','عمر/Omar','يزيد/Yazeed','ريان/Rayan','مازن/Mazen','طلال/Talal','عادل/Adel','نواف/Nawaf','بندر/Bandar','صالح/Saleh','حمد/Hamad','أسامة/Osama','رائد/Raed','عبدالرحمن/Abdulrahman','محمد/Mohammed'];
  fs text[] := array['نورة/Noura','سارة/Sara','ريم/Reem','أمل/Amal','هند/Hind','منى/Mona','لجين/Lujain','شهد/Shahad','العنود/Al-Anoud','غادة/Ghada','وجدان/Wejdan','رنا/Rana','أسماء/Asma','بشاير/Bashayer','مها/Maha','نوف/Nouf','رغد/Raghad','ليان/Layan'];
  ls_ text[] := array['العرعري/Al-Arari','الريحاني/Al-Rihani','السحابي/Al-Sahabi','الغديراني/Al-Ghadirani','الهضباني/Al-Hadbani','البرقاني/Al-Barqani','الطلحاني/Al-Talhani','الوادياني/Al-Wadiani','النخيلاني/Al-Nakhilani','السدراني/Al-Sidrani','التلالي/Al-Tilali','المزناوي/Al-Maznawi','الرملاوي/Al-Ramlawi','الشعيباوي/Al-Shuaibawi','الخزاماوي/Al-Khuzamawi','النسيماني/Al-Nasimani','الروضاوي/Al-Rawdawi','البيدراني/Al-Baydarani','الضحاوي/Al-Duhawi','المرجاني/Al-Marjani'];
  mx text[] := array['عثمان/Usman','أنيل/Anil','رحيم/Rahim','بلال/Bilal','سونيل/Sunil','كمال/Kamal','إمران/Imran','محمود/Mahmoud','رامي/Rami','ماركو/Marco','حسن/Hassan','نزار/Nizar','كاشف/Kashif','جوزيه/Jose','أشرف/Ashraf','طارق/Tariq','فيصل/Faisal','راجيش/Rajesh','ديباك/Deepak','شاهد/Shahid','رضوان/Rizwan','نعيم/Naeem','مصطفى/Mustafa','كريم/Karim','أرنيل/Arnel','جمال/Jamal'];
  lx text[] := array['خان/Khan','كومار/Kumar','حسين/Hussain','داود/Dawood','راجا/Raja','سليم/Saleem','رحمن/Rahman','إبراهيم/Ibrahim','مصطفى/Mustafa','كروز/Cruz','منصور/Mansour','أحمد/Ahmed','إقبال/Iqbal','شيخ/Sheikh','عبدالسلام/Abdulsalam','رمضان/Ramadan','سانتوس/Santos','مالك/Malik','صابر/Saber','فاروق/Farouk'];
  gm_emp uuid := (select id from public.employees where company_id = c and emp_no = '1001');
begin
  %(own)s
  for r in select * from (values (1, 'RUH', 'الرياض', 'Riyadh'), (2, 'JED', 'جدة', 'Jeddah'), (3, 'DMM', 'الدمام', 'Dammam'), (4, 'MED', 'المدينة المنورة', 'Madinah'), (5, 'AHB', 'أبها', 'Abha'), (6, 'BUR', 'بريدة', 'Buraydah')) x(o, code, n, e) order by o loop
    br[r.o] := public.branch_save(c, jsonb_build_object('code', r.code, 'name', r.n, 'name_en', r.e, 'city', r.n, 'is_main', r.o = 1), null); end loop;
  update public.companies set name_en = 'Al-Riyada Trading Est.', size_band = '200+' where id = c;
  insert into public.accounts(company_id, code, name, name_en, type, parent_code, is_header) values (c, '5410', 'النقل والتوزيع', 'Transport and delivery', 'exp', '5000', false), (c, '5420', 'التشغيل والصيانة', 'Operations and maintenance', 'exp', '5000', false), (c, '5430', 'التسويق', 'Marketing', 'exp', '5000', false) on conflict do nothing;
  insert into public.departments(company_id, name, name_en) select c, x.n, x.e from (values ('المستودعات والتوزيع', 'Warehouses & Distribution'), ('خدمة العملاء والدعم الفني', 'Customer Care & Support'), ('الموارد البشرية', 'Human Resources'), ('تقنية المعلومات', 'Information Technology')) x(n, e)
    where not exists(select 1 from public.departments y where y.company_id = c and y.name = x.n);
  -- 40 more people in four cities: the heads of the new departments, then their teams; four joined this year and two of them left
  for r in select * from (values
      ('1201','ماجد العرعري','Majed Al-Arari','مدير المستودعات','Warehouse Manager','المستودعات والتوزيع',1,true,'m',1900,9000), ('1202','نورة الريحاني','Noura Al-Rihani','مديرة خدمة العملاء','Customer Care Manager','خدمة العملاء والدعم الفني',1,true,'f',1500,8500),
      ('1203','تركي السحابي','Turki Al-Sahabi','مدير الموارد البشرية','HR Manager','الموارد البشرية',1,true,'m',1700,9500), ('1204','ريم الغديراني','Reem Al-Ghadirani','مديرة تقنية المعلومات','IT Manager','تقنية المعلومات',1,true,'f',1200,9500),
      ('1205','فارس الهضباني','Faris Al-Hadbani','أخصائي مبيعات','Sales Specialist','المبيعات والتسويق',1,true,'m',980,4600), ('1206','أمل البرقاني','Amal Al-Barqani','أخصائية مبيعات','Sales Specialist','المبيعات والتسويق',2,true,'f',870,4600),
      ('1207','حسام الطلحاني','Husam Al-Talhani','أخصائي مبيعات','Sales Specialist','المبيعات والتسويق',2,true,'m',640,4300), ('1208','دانة الوادياني','Dana Al-Wadiani','أخصائية تسويق','Marketing Specialist','المبيعات والتسويق',1,true,'f',520,4700),
      ('1209','ياسر النخيلاني','Yasser Al-Nakhilani','مشرف فرع','Branch Supervisor','المبيعات والتسويق',2,true,'m',1400,5800), ('1210','هيفاء السدراني','Haifa Al-Sidrani','مشرفة فرع','Branch Supervisor','المبيعات والتسويق',3,true,'f',1100,5600),
      ('1211','بدر التلالي','Badr Al-Tilali','مشرف فرع','Branch Supervisor','المبيعات والتسويق',4,true,'m',900,5500), ('1212','غادة المزناوي','Ghada Al-Maznawi','بائعة معرض','Showroom Salesperson','المبيعات والتسويق',3,true,'f',420,4000),
      ('1213','زياد الرملاوي','Ziyad Al-Ramlawi','بائع معرض','Showroom Salesperson','المبيعات والتسويق',4,true,'m',380,4000), ('1214','عثمان خان','Usman Khan','أمين مستودع','Storekeeper','المستودعات والتوزيع',1,false,'m',1600,2600),
      ('1215','أنيل كومار','Anil Kumar','أمين مستودع','Storekeeper','المستودعات والتوزيع',2,false,'m',1300,2500), ('1216','رحيم حسين','Rahim Hussain','عامل مستودع','Warehouse Worker','المستودعات والتوزيع',1,false,'m',1000,1700),
      ('1217','بلال داود','Bilal Dawood','عامل مستودع','Warehouse Worker','المستودعات والتوزيع',3,false,'m',760,1700), ('1218','سونيل راجا','Sunil Raja','عامل مستودع','Warehouse Worker','المستودعات والتوزيع',2,false,'m',690,1700),
      ('1219','كمال سليم','Kamal Saleem','سائق توصيل','Delivery Driver','المستودعات والتوزيع',1,false,'m',1150,2300), ('1220','إمران رحمن','Imran Rahman','سائق توصيل','Delivery Driver','المستودعات والتوزيع',2,false,'m',930,2300),
      ('1221','نايف الشعيباوي','Naif Al-Shuaibawi','سائق توصيل','Delivery Driver','المستودعات والتوزيع',3,true,'m',610,4000), ('1222','محمود إبراهيم','Mahmoud Ibrahim','فني تركيب','Installation Technician','خدمة العملاء والدعم الفني',1,false,'m',1450,3000),
      ('1223','رامي مصطفى','Rami Mustafa','فني تركيب','Installation Technician','خدمة العملاء والدعم الفني',2,false,'m',1050,2900), ('1224','ماركو كروز','Marco Cruz','فني صيانة','Maintenance Technician','خدمة العملاء والدعم الفني',4,false,'m',880,2800),
      ('1225','إياد العرعري','Iyad Al-Arari','فني صيانة','Maintenance Technician','خدمة العملاء والدعم الفني',3,true,'m',560,4200), ('1226','لمى الريحاني','Lama Al-Rihani','ممثلة خدمة عملاء','Customer Care Agent','خدمة العملاء والدعم الفني',1,true,'f',720,4100),
      ('1227','رهام السحابي','Riham Al-Sahabi','ممثلة خدمة عملاء','Customer Care Agent','خدمة العملاء والدعم الفني',2,true,'f',450,4000), ('1228','أنس الغديراني','Anas Al-Ghadirani','ممثل خدمة عملاء','Customer Care Agent','خدمة العملاء والدعم الفني',2,true,'m',330,4000),
      ('1229','تهاني البرقاني','Tahani Al-Barqani','أخصائية موارد بشرية','HR Specialist','الموارد البشرية',1,true,'f',810,5000), ('1230','سلمان الهضباني','Salman Al-Hadbani','أخصائي رواتب','Payroll Specialist','الموارد البشرية',1,true,'m',990,5200),
      ('1231','معاذ الطلحاني','Muath Al-Talhani','مهندس نظم','Systems Engineer','تقنية المعلومات',1,true,'m',670,6500), ('1232','حسن منصور','Hassan Mansour','فني دعم تقني','IT Support Technician','تقنية المعلومات',1,false,'m',1240,3300),
      ('1233','سارة النخيلاني','Sara Al-Nakhilani','مسؤولة مشتريات','Purchasing Officer','العمليات',1,true,'f',1020,5400), ('1234','نزار أحمد','Nizar Ahmed','مراقب جودة','Quality Controller','العمليات',1,false,'m',850,3200),
      ('1235','جود التلالي','Joud Al-Tilali','منسقة طلبات','Orders Coordinator','العمليات',2,true,'f',290,4100), ('1236','راكان السدراني','Rakan Al-Sidrani','أخصائي مبيعات','Sales Specialist','المبيعات والتسويق',3,true,'m',210,4300),
      ('1237','ميساء الوادياني','Maysa Al-Wadiani','محاسبة مبيعات','Sales Accountant','الإدارة والمالية',1,true,'f',150,4500), ('1238','جوزيه كروز','Jose Cruz','فني تركيب','Installation Technician','خدمة العملاء والدعم الفني',4,false,'m',120,2800),
      ('1239','هشام المزناوي','Hisham Al-Maznawi','بائع معرض','Showroom Salesperson','المبيعات والتسويق',3,true,'m',700,4000), ('1240','كاشف سليم','Kashif Saleem','عامل مستودع','Warehouse Worker','المستودعات والتوزيع',3,false,'m',820,1700)
    ) x(no, n, e, j, je, dep, b, sa, g, ago, basic) loop
    select id into dept from public.departments where company_id = c and name = r.dep;
    insert into public.employees(company_id, emp_no, full_name, full_name_en, job_title, job_title_en, department_id, manager_id, is_saudi, nationality, gender, hire_date, basic, housing, transport, national_id, iban, phone, branch_id, end_date, end_reason, birth_date)
      values (c, r.no, r.n, r.e, r.j, r.je, dept, coalesce((select head_id from public.departments where id = dept), gm_emp), r.sa, case when r.sa then 'SA' else pg_temp.pick(array['IN','PK','EG','PH','BD'], 'na' || r.no) end, r.g, t - r.ago, r.basic, round(r.basic * 0.25, 2), case when r.basic < 3000 then 200 else 400 end,
        case when r.sa then '10555' else '20555' end || lpad(r.no, 5, '0'), pg_temp.iban(5550000 + r.no::int), '05500' || lpad(r.no, 5, '0'), br[r.b], case r.no when '1239' then t - 150 when '1240' then t - 75 end, case when r.no in ('1239', '1240') then 'resign' end, t - 9500 - (r.no::int %% 37) * 190) returning id into v;
    if r.no in ('1201', '1202', '1203', '1204') then update public.departments set head_id = v where id = dept; end if;
  end loop;
  -- the rest of a company of 260: shops, warehouses, delivery and technicians in the six branches, on the pay of such jobs; some joined and some left during the year
  for r in select z.*, case when z.sa then pg_temp.pick(case z.g when 'm' then ms else fs end, 'fn' || z.no) else pg_temp.pick(mx, 'fn' || z.no) end fn, pg_temp.pick(case when z.sa then ls_ else lx end, 'ln' || z.no) ln from (
      select y.*, (1240 + y.i)::text no, case when y.gm = 'x' then case when pg_temp.h('g' || y.i) < 0.45 then 'f' else 'm' end else 'm' end g from (
        select g.i, case when g.i <= 2 then 4 + g.i else (array[1,2,1,3,2,1,4,2,1,5,3,1,2,1,6,2,1,3,4,1])[1 + g.i %% 20] end b, j.*
          from generate_series(1, 219) g(i) join (values (1, 'مشرف فرع', 'مشرفة فرع', 'Branch Supervisor', 'المبيعات والتسويق', true, 'm', 5400),
            (2, 'بائع معرض', 'بائعة معرض', 'Showroom Salesperson', 'المبيعات والتسويق', true, 'x', 3500), (3, 'كاشير', 'كاشيرة', 'Cashier', 'المبيعات والتسويق', true, 'x', 3300),
            (4, 'ممثل خدمة عملاء', 'ممثلة خدمة عملاء', 'Customer Care Agent', 'خدمة العملاء والدعم الفني', true, 'x', 3500), (5, 'بائع معرض', 'بائعة معرض', 'Showroom Salesperson', 'المبيعات والتسويق', false, 'm', 2000),
            (6, 'عامل مستودع', '', 'Warehouse Worker', 'المستودعات والتوزيع', false, 'm', 1500), (7, 'سائق توصيل', '', 'Delivery Driver', 'المستودعات والتوزيع', false, 'm', 1900),
            (8, 'فني تركيب', '', 'Installation Technician', 'خدمة العملاء والدعم الفني', false, 'm', 2300), (9, 'أمين مستودع', '', 'Storekeeper', 'المستودعات والتوزيع', false, 'm', 2200),
            (10, 'منسق طلبات', 'منسقة طلبات', 'Orders Coordinator', 'العمليات', true, 'x', 3700)) j(o, tm, tf, je, dep, sa, gm, pay)
          on j.o = case when g.i <= 2 then 1 else (array[2,6,5,7,3,6,8,2,6,7,4,5,6,9,2,6,7,8,5,3,6,10])[1 + g.i %% 22] end) y) z order by z.i loop
    -- no two people of one name
    k := 0; seed := r.fn || '|' || r.ln;
    while exists(select 1 from public.employees where company_id = c and full_name = split_part(split_part(seed, '|', 1), '/', 1) || ' ' || split_part(split_part(seed, '|', 2), '/', 1)) loop
      k := k + 1; seed := pg_temp.pick(case when not r.sa then mx when r.g = 'm' then ms else fs end, 'fn' || r.no || '.' || k) || '|' || pg_temp.pick(case when r.sa then ls_ else lx end, 'ln' || r.no || '.' || k); end loop;
    select id into dept from public.departments where company_id = c and name = r.dep; i := r.i;
    q := round(r.pay * (0.88 + pg_temp.h('py' || r.no) * 0.17)::numeric, -2);
    mm := case when i %% 7 = 3 then 20 + floor(pg_temp.h('hd' || r.no) * 330)::int else 380 + floor(pg_temp.h('hd' || r.no) * 1900)::int end;   -- one in seven joined this year
    insert into public.employees(company_id, emp_no, full_name, full_name_en, job_title, job_title_en, department_id, manager_id, is_saudi, nationality, gender, hire_date, basic, housing, transport, national_id, iban, phone, branch_id, end_date, end_reason, birth_date)
      values (c, r.no, split_part(split_part(seed, '|', 1), '/', 1) || ' ' || split_part(split_part(seed, '|', 2), '/', 1), split_part(split_part(seed, '|', 1), '/', 2) || ' ' || split_part(split_part(seed, '|', 2), '/', 2),
        case when r.g = 'f' then r.tf else r.tm end, r.je, dept,
        case when r.dep = 'المبيعات والتسويق' and i > 2 then (select id from public.employees where company_id = c and emp_no = (array['1002', '1209', '1210', '1211', '1241', '1242'])[r.b]) else (select head_id from public.departments where id = dept) end,
        r.sa, case when r.sa then 'SA' else pg_temp.pick(array['IN','PK','EG','PH','BD'], 'na' || r.no) end, r.g, t - mm, q, round(q * 0.25, 2), case when r.sa then 400 else 200 end,
        case when r.sa then '10555' else '20555' end || lpad(r.no, 5, '0'), pg_temp.iban(5550000 + r.no::int), '05500' || lpad(r.no, 5, '0'), br[r.b],
        case when i %% 19 = 8 and mm > 380 then t - 15 - floor(pg_temp.h('en' || r.no) * 330)::int end, case when i %% 19 = 8 and mm > 380 then 'resign' end, t - 8400 - floor(pg_temp.h('bd' || r.no) * 7300)::int);
  end loop;
  -- the first people of demo_seed at the pay of a company of this size (their pay slips and their history alike)
  perform set_config('session_replication_role', 'replica', true);
  for r in select * from (values ('1001', 22000), ('1002', 12000), ('1003', 6000), ('1004', 3600), ('1005', 5200), ('1006', 6500)) x(no, b) loop
    update public.employees set basic = r.b, housing = round(r.b * 0.25, 2), transport = case when r.b > 9000 then 1000 else 400 end where company_id = c and emp_no = r.no returning id into v;
    update public.salary_history set basic = r.b, housing = round(r.b * 0.25, 2), transport = case when r.b > 9000 then 1000 else 400 end, gross = round(r.b * 1.25, 2) + case when r.b > 9000 then 1000 else 400 end where employee_id = v;
  end loop;
  perform set_config('session_replication_role', 'origin', true);
  update public.branches b set manager_id = e.id from public.employees e, (values ('JED', '1209'), ('DMM', '1210'), ('MED', '1211'), ('AHB', '1241'), ('BUR', '1242'), ('RUH', '1002')) x(code, no) where b.company_id = c and b.code = x.code and e.company_id = c and e.emp_no = x.no;
  update public.employees set branch_id = br[1] where company_id = c and branch_id is null;
  -- customers, suppliers, goods and services
  insert into public.parties(company_id, kind, name, name_en, vat_no, phone, city, email, terms_days, country) select c, 'customer', x.n, x.e, '31' || lpad((5550000 + x.o)::text, 12, '0') || '3', '05551' || lpad(x.o::text, 5, '0'), x.ct, 'c' || x.o || '@example.com', 30, 'SA' from (values
    (1, 'أسواق حي النرجس', 'Narjis District Markets', 'الرياض'), (2, 'مقاهي الركن الهادئ', 'Quiet Corner Cafes', 'الرياض'), (3, 'صيدليات حي الورود', 'Al-Wurud Pharmacies', 'الرياض'), (4, 'مخابز القمح الذهبي', 'Golden Wheat Bakeries', 'جدة'), (5, 'مطاعم سفرة الحي', 'Sufrat Al-Hay Restaurants', 'جدة'),
    (6, 'متاجر ألوان المنزل', 'Home Colours Stores', 'الدمام'), (7, 'مكتبات الطالب المجتهد', 'Diligent Student Bookshops', 'الرياض'), (8, 'مغاسل الياسمين', 'Jasmine Laundries', 'المدينة المنورة'), (9, 'عيادات ابتسامة الحي', 'Neighbourhood Smile Clinics', 'الدمام'), (10, 'فنادق واحة المسافر', 'Traveller Oasis Hotels', 'المدينة المنورة'),
    (11, 'معارض الأثاث العصري', 'Modern Furniture Showrooms', 'جدة'), (12, 'نوادي اللياقة اليومية', 'Daily Fitness Clubs', 'الرياض'), (13, 'محطات طريق الشمال', 'North Road Stations', 'الدمام'), (14, 'مدارس براعم المعرفة', 'Knowledge Buds Schools', 'الرياض')) x(o, n, e, ct);
  insert into public.parties(company_id, kind, name, name_en, vat_no, phone, city, email, terms_days) select c, 'supplier', x.n, x.e, '32' || lpad((5550000 + x.o)::text, 12, '0') || '3', '05552' || lpad(x.o::text, 5, '0'), 'الرياض', 's' || x.o || '@example.com', 45 from (values (1, 'مستودع الأجهزة المكتبية', 'Office Devices Depot'), (2, 'موزع الشاشات والملحقات', 'Screens and Accessories Distributor'),
    (3, 'عقارات البرج الأبيض', 'White Tower Properties'), (4, 'خدمات النقل السريع', 'Fast Haulage Services'), (5, 'ورشة الصيانة المتقدمة', 'Advanced Maintenance Workshop'), (6, 'وكالة الحملة الذكية', 'Smart Campaign Agency')) x(o, n, e);
  update public.parties set vat_no = '311111111100003' where company_id = c and kind = 'supplier' and vat_no is null;   -- a bill with VAT needs it
  insert into public.items(company_id, code, name, name_en, type, sale_price, purchase_price, reorder_level) values (c, 'PRD-03', 'قارئ باركود', 'Barcode Scanner', 'stock', 480, 262, 15), (c, 'PRD-04', 'درج نقد', 'Cash Drawer', 'stock', 390, 212, 12), (c, 'PRD-05', 'شاشة عرض للعميل', 'Customer Display', 'stock', 850, 470, 10),
    (c, 'PRD-06', 'ميزان إلكتروني', 'Electronic Scale', 'stock', 1250, 690, 8), (c, 'PRD-07', 'جهاز كشك طلب ذاتي', 'Self-order Kiosk', 'stock', 9800, 5500, 3), (c, 'SRV-03', 'تركيب وتدريب', 'Installation and Training', 'service', 2400, 0, 0), (c, 'SRV-04', 'عقد صيانة شهري', 'Monthly Maintenance', 'service', 3500, 0, 0);
  update public.items set purchase_price = case code when 'PRD-01' then 1200 else 355 end where company_id = c and code in ('PRD-01', 'PRD-02');
  -- the books before the year: what the owners put in, then last year month by month in totals, as a company that moved to Waad brings them
  select jsonb_agg(jsonb_build_object('t', 'item', 'code', x.code, 'qty', ceil(260000 / x.purchase_price), 'cost', x.purchase_price)), sum(ceil(260000 / x.purchase_price) * x.purchase_price) into ls, tot from public.items x where x.company_id = c and x.type = 'stock';
  perform public.opening_post(c, (m0 - interval '1 year')::date - 1, ls || jsonb_build_array(jsonb_build_object('t', 'acc', 'a', '1120', 'd', %(cash)s), jsonb_build_object('t', 'acc', 'a', '1700', 'd', 1450000), jsonb_build_object('t', 'acc', 'a', '3100', 'c', %(cash)s + 1450000 + tot)));
  for mm in 1..12 loop
    a := (m0 - make_interval(months => 13 - mm))::date; z := (a + interval '1 month')::date - 1; tgt := round(sales[mm] * 900 * (0.985 + pg_temp.h('ly' || mm) * 0.03)::numeric, 0);
    perform public.post_manual_journal(c, z, 'مجموع الشهر من النظام السابق: الإيرادات', jsonb_build_array(jsonb_build_object('a', '1120', 'd', tgt), jsonb_build_object('a', '4100', 'c', round(tgt * 0.62)), jsonb_build_object('a', '4200', 'c', tgt - round(tgt * 0.62))));
    perform public.post_manual_journal(c, z, 'مجموع الشهر من النظام السابق: المصروفات', jsonb_build_array(jsonb_build_object('a', '5100', 'd', round(tgt * 0.35)), jsonb_build_object('a', '5200', 'd', 870000), jsonb_build_object('a', '5210', 'd', 66000), jsonb_build_object('a', '5300', 'd', 148000), jsonb_build_object('a', '5420', 'd', 92000), jsonb_build_object('a', '5410', 'd', 76000), jsonb_build_object('a', '5430', 'd', 46000), jsonb_build_object('a', '5400', 'd', 27000),
      jsonb_build_object('a', '1120', 'c', round(tgt * 0.35) + 1325000)));
  end loop;
  -- what is sold is decided first, so that the goods are bought before they are sold
  analyze public.items, public.parties, public.employees;
  create temp table sl(m int, inv int, d date, party uuid, b int, item uuid, stock boolean, qty numeric, price numeric, cost numeric) on commit drop; create temp table pm(d date, dir text, party uuid, k text, doc uuid, amt numeric) on commit drop;
  for mm in 1..12 loop
    a := (m0 + make_interval(months => mm - 1))::date; z := least((a + interval '1 month')::date - 1, t); tgt := sales[mm] * 1000 * case when mm = 12 then least(1, extract(day from t)::numeric / 27) else 1 end;
    for i in 1..36 loop
      seed := 'iv' || mm || '.' || i; d := least(a + 3 + floor(i * 23 / 36.0)::int, z); part := tgt * (0.6 + pg_temp.h(seed) * 0.8)::numeric / 36; k := 1 + floor(power(pg_temp.h(seed || 'c'), 1.5) * 17)::int;
      insert into sl select mm, i, d, (select id from (select id, row_number() over (order by md5(name)) o from public.parties where company_id = c and kind = 'customer') p where o = k), (array[1,2,1,3,1,2,4,1,2,1,5,3,1,2,1,6,2,1,3,1,2,1,4,1,2,3,1,5,2,1,1,2,3,6,1,2])[i],
        x.id, x.type = 'stock', greatest(1, round(part * case when x.type = 'stock' then 0.62 / 3 else 0.38 / 2 end / x.sale_price)), x.sale_price, x.purchase_price
        from (select *, row_number() over (partition by type order by pg_temp.h(seed || code)) o from public.items where company_id = c) x where x.o <= case when x.type = 'stock' then 3 else 2 end;
    end loop;
  end loop;
  -- the shelves are full from the opening balance; the goods of each month arrive in its first days
  for mm in 1..12 loop
    a := (m0 + make_interval(months => mm - 1))::date;
    for i in 1..2 loop
      select jsonb_agg(jsonb_build_object('item', y.id, 'qty', y.q, 'price', round(y.purchase_price * (0.98 + pg_temp.h('pp' || mm || y.code) * 0.04)::numeric, 2))) into ls from (select x.id, x.code, x.purchase_price, (select coalesce(sum(s.qty), 0) from sl s where s.item = x.id and s.m = mm) q
          from (select *, row_number() over (order by code) o from public.items where company_id = c and type = 'stock') x where x.o %% 2 = i - 1) y where y.q > 0;
      if ls is null then continue; end if; d := least(a + i, t);
      update public.members set branch_id = br[1] where company_id = c and user_id = gm;
      v := public.post_purchase_bill_wh(c, jsonb_build_object('party', (select id from public.parties where company_id = c and name = case i when 1 then 'مستودع الأجهزة المكتبية' else 'موزع الشاشات والملحقات' end), 'ref', 'G-' || to_char(d, 'YYMM') || i, 'date', d, 'due', d + 45, 'lines', ls));
      select total into tot from public.purchase_bills where id = v; if d + 44 <= t then insert into pm values (d + 40 + i * 2, 'out', (select party_id from public.purchase_bills where id = v), 'bill', v, tot); end if;
    end loop;
    -- the bills that repeat every month: rent, maintenance, transport, marketing, electricity and telephones, the office
    for r in select * from (values (1, 'عقارات البرج الأبيض', '5300', 98000, 2, 1), (2, 'عقارات البرج الأبيض', '5300', 56000, 3, 2), (3, 'ورشة الصيانة المتقدمة', '5420', 54000, 8, 1), (4, 'ورشة الصيانة المتقدمة', '5420', 41000, 19, 2), (5, 'خدمات النقل السريع', '5410', 47000, 12, 1), (6, 'خدمات النقل السريع', '5410', 33000, 24, 3), (7, 'وكالة الحملة الذكية', '5430', 52000, 15, 1), (8, 'الإمداد الموحّد', '5400', 29000, 21, 1), (9, 'الإمداد الموحّد', '5500', 21000, 26, 4)) x(o, p, acc, amt, day, b) loop
      d := a + r.day - 1; if d > t then continue; end if; update public.members set branch_id = br[r.b] where company_id = c and user_id = gm;
      v := public.post_purchase_bill_wh(c, jsonb_build_object('party', (select id from public.parties where company_id = c and name = r.p), 'ref', 'E-' || to_char(d, 'YYMM') || r.o, 'date', d, 'due', d + 30, 'lines', jsonb_build_array(jsonb_build_object('account', r.acc, 'qty', 1, 'price', case when r.o = 1 then r.amt else round(r.amt * (0.88 + pg_temp.h('ex' || mm || r.o) * 0.24)::numeric, 2) end))));
      select total into tot from public.purchase_bills where id = v; if d + 34 <= t then insert into pm values (d + 27 + r.o, 'out', (select party_id from public.purchase_bills where id = v), 'bill', v, tot); end if;
    end loop;
    for r in select s.inv, s.d, s.party, s.b, jsonb_agg(jsonb_build_object('item', s.item, 'qty', s.qty, 'price', s.price)) l from sl s where s.m = mm group by 1, 2, 3, 4 order by s.d, s.inv loop
      update public.members set branch_id = br[r.b] where company_id = c and user_id = gm; seed := 'pay' || mm || '.' || r.inv;
      v := public.post_sales_invoice_wh(c, jsonb_build_object('party', r.party, 'date', r.d, 'due', r.d + 30, 'lines', r.l)); select total into tot from public.sales_invoices where id = v;
      d := r.d + 24 + floor(pg_temp.h(seed) * 20)::int; if d <= t and pg_temp.h(seed || 'late') > 0.03 then insert into pm values (d, 'in', r.party, 'invoice', v, tot); end if;
    end loop;
    perform public.post_manual_journal(c, least((a + interval '1 month')::date - 1, t), 'إهلاك الأصول الثابتة', jsonb_build_array(jsonb_build_object('a', '5900', 'd', 21000), jsonb_build_object('a', '1700', 'c', 21000)));
    if mm = 6 then perform public.post_manual_journal(c, a + 14, 'توزيع أرباح السنة السابقة على الملاك', '[{"a":"3200","d":1300000},{"a":"1120","c":1300000}]'); end if;
    -- the VAT of a quarter that ended leaves the bank in the month after it
    if extract(month from a)::int in (1, 4, 7, 10) and mm > 1 then
      select coalesce(sum(l.credit - l.debit) filter (where l.account_code = '2200'), 0), coalesce(sum(l.debit - l.credit) filter (where l.account_code = '1400'), 0) into vo, vi from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where l.company_id = c and e.date < a;
      if vo > vi and a + 24 <= t then perform public.post_manual_journal(c, a + 24, 'سداد ضريبة القيمة المضافة عن الربع السابق', jsonb_build_array(jsonb_build_object('a', '2200', 'd', vo), jsonb_build_object('a', '1400', 'c', vi), jsonb_build_object('a', '1120', 'c', vo - vi))); end if;
    end if;
  end loop;
  analyze public.sales_invoices, public.purchase_bills, public.journal_entries, public.journal_lines, public.sales_invoice_lines, public.purchase_bill_lines;
  -- receipts and payments in the order of their days
  for r in select * from pm order by d, dir loop perform public.record_payment(c, jsonb_build_object('direction', r.dir, 'party', r.party, r.k, r.doc, 'amount', r.amt, 'date', r.d, 'account', '1120')); end loop;
  update public.members set branch_id = null where company_id = c and user_id = gm;
  -- the budget of the year, a little under what was reached
  insert into public.budgets(company_id, year, account_code, months) select c, extract(year from t)::int, x.a, array(select round(x.m * (0.95 + g * 0.008)::numeric, -2) from generate_series(1, 12) g) from (values ('4100', 1590000), ('4200', 980000), ('5100', 880000), ('5200', 985000), ('5210', 74000), ('5300', 156000), ('5410', 82000), ('5420', 97000), ('5430', 54000), ('5400', 30000), ('5500', 22000), ('5900', 21000)) x(a, m) on conflict do nothing;
  -- the invoices were written through the year, not today
  update public.parties p set created_at = coalesce((select min(s.date) from public.sales_invoices s where s.party_id = p.id), p.created_at::date - 380) where p.company_id = c and p.kind = 'customer';
end $d$;""" % {'c': cid, 'own': OWNER, 'cash': '1100000'})

def people(cid): return HELP + (r"""
do $d$
#variable_conflict use_column
declare c uuid := '%(c)s'; t date := public.riyadh_today(); m0 date := pg_temp.m0(); gm uuid := (select user_id from public.members where company_id = c and role = 'owner'); r record; i int; d date; run uuid; left_ int; g numeric; g2 numeric; sh public.shifts;
begin
  %(own)s
  update public.employees set branch_id = (select id from public.branches where company_id = c and code = 'RUH') where company_id = c and branch_id is null;
  update public.employees set iban = pg_temp.iban(5550000 + emp_no::int) where company_id = c and nullif(iban, '') is null and emp_no ~ '^[0-9]+$';
  update public.companies set att_enabled = true, att_start = m0, att_deduct_late = false where id = c;
  insert into public.holidays(company_id, day, name) select c, x.d::date, x.n from (values ('2026-02-22', 'يوم التأسيس'), ('2026-03-19', 'إجازة عيد الفطر'), ('2026-03-22', 'إجازة عيد الفطر'), ('2026-03-23', 'إجازة عيد الفطر'), ('2026-05-26', 'إجازة عيد الأضحى'), ('2026-05-27', 'إجازة عيد الأضحى'), ('2026-05-28', 'إجازة عيد الأضحى'), ('2026-09-23', 'اليوم الوطني')) x(d, n) where x.d::date between m0 and t on conflict do nothing;
  insert into public.requests(company_id, employee_id, kind, sub, from_date, to_date, days, route, step, status, decided_at)
  select c, e.id, 'leave', v.s, v.a, v.a + v.n - 1, v.n, '{}', 0, 'approved', v.a - 3 from public.employees e cross join lateral (
      select 'annual' s, m0 + 20 + floor(pg_temp.h('la' || e.emp_no) * 300)::int a, 7 + floor(pg_temp.h('ln' || e.emp_no) * 9)::int n where pg_temp.h('l1' || e.emp_no) < 0.75
      union all select 'sick', m0 + 40 + floor(pg_temp.h('sa' || e.emp_no) * 280)::int, 1 + floor(pg_temp.h('sn' || e.emp_no) * 3)::int where pg_temp.h('l2' || e.emp_no) < 0.45) v
   where e.company_id = c and e.emp_no <> '1001' and v.a > e.hire_date + 60 and v.a + v.n < least(coalesce(e.end_date, t), t) - 1
     and not exists(select 1 from public.requests q where q.employee_id = e.id and q.kind = 'leave' and q.status in ('approved', 'pending') and q.from_date <= v.a + v.n and q.to_date >= v.a - 20);
  if not exists(select 1 from public.shifts where company_id = c and is_default) then insert into public.shifts(company_id, name, name_en, start_time, end_time, grace_min, work_days, is_default, break_min) values (c, 'الدوام الرسمي', 'Office hours', '08:00', '17:00', 15, '{0,1,2,3,4}', true, 60); end if;
  insert into public.requests(company_id, employee_id, kind, sub, from_date, to_date, days, route, step, status, decided_at) select c, e.id, 'leave', 'annual', t - 3, t + 6, 10, '{}', 0, 'approved', t - 12 from public.employees e where e.company_id = c and e.emp_no in ('1207', '1219', '1234', '1255', '1263', '1288', '1301', '1334', '1370');
  select coalesce(sum(l.credit - l.debit), 0) into g from public.journal_lines l where l.company_id = c and l.account_code = '5600'; if g > 0 then perform public.post_manual_journal(c, t, 'بضاعة قدمها الملاك', jsonb_build_array(jsonb_build_object('a', '5600', 'd', g), jsonb_build_object('a', '3100', 'c', g))); end if;
  select * into sh from public.shifts where company_id = c and is_default limit 1;
  perform set_config('session_replication_role', 'replica', true);   -- raw punches in bulk: no audit line for each
  insert into public.attendance(company_id, employee_id, day, shift_id, check_in, check_out, sched_start, sched_end, late_min, early_min, worked_min, extra_min, ot_min, source)
  select c, y.id, y.d, sh.id, y.ss + make_interval(mins => y.li), case when y.d < t then y.se + make_interval(mins => y.lo) end, y.ss, y.se, case when y.li > sh.grace_min then y.li else 0 end, 0, case when y.d < t then (extract(epoch from y.se - y.ss) / 60)::int + y.lo - y.li - sh.break_min else 0 end, greatest(y.lo, 0), 0, 'self'
    from (select e.id, d::date d, public.riyadh_ts(d::date, sh.start_time) ss, public.riyadh_ts(d::date, sh.end_time) se, case when pg_temp.h(e.emp_no || 'a' || d::date) < 0.07 then sh.grace_min + 1 + floor(pg_temp.h(e.emp_no || 'b' || d::date) * 30)::int else -9 + floor(pg_temp.h(e.emp_no || 'b' || d::date) * 16)::int end li, floor(pg_temp.h(e.emp_no || 'c' || d::date) * 14)::int lo
        from public.employees e cross join generate_series(m0, t, interval '1 day') d
       where e.company_id = c and d::date >= e.hire_date and (e.end_date is null or d::date <= e.end_date) and extract(dow from d)::int = any(sh.work_days) and (d::date < m0 + 20 or pg_temp.h(e.emp_no || 'x' || d::date) >= 0.006)
         and not exists(select 1 from public.holidays h where h.company_id = c and h.day = d::date) and not exists(select 1 from public.attendance z where z.employee_id = e.id and z.day = d::date)
         and not exists(select 1 from public.requests q where q.employee_id = e.id and q.kind = 'leave' and q.status = 'approved' and d::date between q.from_date and q.to_date)) y;
  perform set_config('session_replication_role', 'origin', true);
  insert into public.contracts(company_id, employee_id, contract_type, start_date, end_date, first_start, status) select c, e.id, case when e.is_saudi then 'indefinite' else 'fixed' end, e.hire_date, case when e.is_saudi then null else t + 40 + floor(pg_temp.h('ce' || e.emp_no) * 300)::int end, e.hire_date, 'active'
    from public.employees e where e.company_id = c and e.end_date is null and not exists(select 1 from public.contracts x where x.employee_id = e.id);
  -- eleven payrolls signed, approved and paid; the insurance of each month is paid in the next; this month is a draft
  for i in 0..11 loop
    d := (m0 + make_interval(months => i))::date;
    run := public.payroll_prepare(c, extract(year from d)::int, extract(month from d)::int, least((d + interval '1 month' - interval '4 days')::date, case when i < 11 then t else (d + interval '1 month')::date end)); loop select public.payroll_prepare_continue(run, 1000) into left_; exit when left_ = 0; end loop;
    if i < 11 then perform public.payroll_sign(run); perform public.payroll_sign(run); perform public.payroll_approve(run); perform public.payroll_mark_paid(run);
      select coalesce(sum(l.credit - l.debit), 0) into g from public.journal_lines l where l.company_id = c and l.account_code = '2400';
      if g > 0 then perform public.post_manual_journal(c, least((d + interval '1 month')::date + 9, t), 'سداد اشتراكات التأمينات الاجتماعية', jsonb_build_array(jsonb_build_object('a', '2400', 'd', g), jsonb_build_object('a', '1120', 'c', g))); end if;
    end if;
  end loop;
  -- the wages of the running month stand in its books before the payroll is approved, as an accountant accrues them at the end of a month
  select coalesce(sum(l.gross), 0), coalesce(sum(l.employer_gosi), 0) into g, g2 from public.payroll_lines l where l.run_id = run; g := round(g * least(1, extract(day from t)::numeric / 27), 2); g2 := round(g2 * least(1, extract(day from t)::numeric / 27), 2);
  perform public.post_manual_journal(c, t, 'استحقاق رواتب الشهر حتى يعتمد المسير', jsonb_build_array(jsonb_build_object('a', '5200', 'd', g), jsonb_build_object('a', '5210', 'd', g2), jsonb_build_object('a', '2300', 'c', g), jsonb_build_object('a', '2400', 'c', g2)));
  -- what the other screens' samples sold without a branch was sold in the main one
  perform set_config('session_replication_role', 'replica', true);
  update public.sales_invoices set branch_id = (select id from public.branches where company_id = c and code = 'RUH') where company_id = c and branch_id is null;
  update public.purchase_bills set branch_id = (select id from public.branches where company_id = c and code = 'RUH') where company_id = c and branch_id is null;
  update public.journal_lines set branch_id = (select id from public.branches where company_id = c and code = 'RUH') where company_id = c and branch_id is null and account_code in (select code from public.accounts where company_id = c and type in ('rev', 'exp'));
  perform set_config('session_replication_role', 'origin', true);
  -- three things for the payroll helper to find in this month's draft: one account for two people, nobody's account, and a bonus out of the ordinary
  update public.employees x set iban = (select iban from public.employees where company_id = c and emp_no = '1216') where x.company_id = c and x.emp_no = '1218'; update public.employees set iban = null where company_id = c and emp_no = '1238';
  perform public.payroll_set_line(run, (select id from public.employees where company_id = c and emp_no = '1205'), 0, 4000, 0, 0);
end $d$;""" % {'c': cid, 'own': OWNER})
