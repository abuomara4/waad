"""Fictitious accounting and audit offices for the sample company (0380), shared by site/screens.py (the website's pictures) and
video/capture.py (the video's screens). mx runs SQL on the throwaway database only; nothing here is a real office, licence or person."""
def offices_sql(cid):
    q = []
    for code, nm, lic, offers, about in [('A100101', 'مكتب دفاتر النموذج للمحاسبة', 'ACC-1001', '{books}', 'مسك الدفاتر وإقفال الأشهر والإقرارات الضريبية.'), ('A100102', 'مكتب ميزان المثال للمراجعة', 'ACC-1002', '{audit}', 'مراجعة القوائم المالية للمنشآت المتوسطة والكبيرة.')]:
        q.append(f"insert into law_firms(kind, code, name, license_no, email, city, offers, phone, about) select 'acct', '{code}', '{nm}', '{lic}', '{lic.lower()}@example.com', 'الرياض', '{offers}', '0112345678', '{about}' where not exists (select 1 from law_firms where license_no = '{lic}')")
    q.append(f"""insert into acct_engagements(company_id, firm_id, role, fy_from, fy_to, scope, ends_on, appointed_by, appointed_on, partner_name, contact_name, status, consent_at, accepted_at, accepted_by)
      select '{cid}', f.id, r.role, y, y, r.scope, current_date + r.n, r.by, r.on_, r.partner, 'سارة النموذجية', 'active', now() - interval '20 days', now() - interval '18 days', r.partner
      from (values ('ACC-1001', 'books', 'قيود الشهر وتسويات البنك والإقرار الضريبي', 300, null::text, null::date, 'أحمد المثالي'), ('ACC-1002', 'audit', 'مراجعة القوائم المالية للسنة', 240, 'partners', current_date - 25, 'نورة التجريبية')) r(lic, role, scope, n, by, on_, partner)
      join law_firms f on f.license_no = r.lic, (select extract(year from current_date)::int y) z""")
    q.append(f"""insert into acct_requests(company_id, engagement_id, kind, title, detail, due, status, answer, by_name, sent_at)
      select '{cid}', e.id, v.k, v.t, v.d, current_date + v.n, v.s, v.a, 'نورة التجريبية', case when v.s <> 'open' then now() - interval '1 day' end
      from acct_engagements e, (values ('doc', 'كشف حساب البنك للربع الأخير', 'بصيغة PDF أو Excel', 5, 'open', null::text), ('doc', 'عقد إيجار المستودع', null, 3, 'sent', 'أرفقنا العقد وملحق التجديد'), ('question', 'سبب زيادة مصروف الصيانة', null, 6, 'accepted', 'صيانة دورية لأجهزة التكييف في الفرعين')) v(k, t, d, n, s, a)
      where e.company_id = '{cid}' and e.role = 'audit'""")
    return "set session_replication_role = replica; " + '; '.join(q) + "; set session_replication_role = origin"
