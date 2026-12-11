-- 0244: one account owns several SEPARATE companies (owner's go-ahead 2026-12-11, «اضبط المجاني»).
-- Before: a second company only inside a group (0140), and groups are in «مؤسسات» (0242). Now the owner of a company on any
-- plan adds another independent company from the same account: it starts like any new company (pending or trial per the
-- platform rules, its own subscription, chart of accounts and departments, through the companies triggers), and the owner
-- moves between them from the company list at the top. No shared data and no group reports: those stay in groups.
-- An employee or a member invited by several companies already switches between them (0005 accept_invite, my_companies).

create or replace function public.owner_company_create(p_name text, p_vat text default null, p_cr text default null, p_consent boolean default false)
returns uuid language plpgsql security definer set search_path = public as $$
declare cid uuid; nm text := btrim(coalesce(p_name, '')); v text := nullif(btrim(coalesce(p_vat, '')), ''); c text := nullif(btrim(coalesce(p_cr, '')), '');
begin
  if (select auth.uid()) is null or not exists(select 1 from public.members where user_id = (select auth.uid()) and role = 'owner') then
    raise exception 'إضافة منشأة أخرى لصاحب منشأة في وعد' using errcode = '42501'; end if;
  if not public.aal_ok() then raise exception 'أكمل التحقق بخطوتين أولا' using errcode = '42501'; end if;
  if not coalesce(p_consent, false) then raise exception 'يلزم الموافقة على تخزين البيانات خارج المملكة'; end if;
  if length(nm) < 3 then raise exception 'اسم المنشأة 3 أحرف على الأقل'; end if;
  if v is not null and v !~ '^3[0-9]{13}3$' then raise exception 'الرقم الضريبي 15 رقما يبدأ وينتهي بـ 3'; end if;
  if c is not null and c !~ '^[0-9]{10}$' then raise exception 'السجل التجاري 10 أرقام'; end if;
  if (select count(*) from public.members where user_id = (select auth.uid()) and role = 'owner') >= 10 then
    raise exception 'الحد الأعلى 10 منشآت مستقلة لكل حساب، وللأكثر استخدم مجموعة المنشآت'; end if;
  if exists(select 1 from public.members m join public.companies x on x.id = m.company_id
            where m.user_id = (select auth.uid()) and m.role = 'owner' and lower(btrim(x.name)) = lower(nm)) then
    raise exception 'لديك منشأة بهذا الاسم'; end if;
  insert into public.companies(name, vat_no, cr_no, xfer_consent_at) values (nm, v, c, now()) returning id into cid;
  insert into public.members(company_id, user_id, role) values (cid, (select auth.uid()), 'owner');
  perform public.seed_company(cid);
  -- the owner's own details carry over from the first company they own (phone, size, sector, how they heard of Waad)
  update public.companies n set owner_phone = o.owner_phone, size_band = o.size_band, industry = o.industry, heard_from = o.heard_from
    from (select x.* from public.members m join public.companies x on x.id = m.company_id
          where m.user_id = (select auth.uid()) and m.role = 'owner' and x.id <> cid order by m.created_at limit 1) o
   where n.id = cid;
  return cid;
end $$;
revoke all on function public.owner_company_create(text, text, text, boolean) from public, anon;
grant execute on function public.owner_company_create(text, text, text, boolean) to authenticated;

-- the companies this account owns, with their subscription state (for the «منشآتك» card)
create or replace function public.my_owned_companies() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'vat_no', c.vat_no, 'group_id', c.group_id,
           'status', s.status, 'plan', s.plan, 'trial_ends', s.trial_ends, 'sub_ends', s.sub_ends) order by m.created_at), '[]')
    from public.members m join public.companies c on c.id = m.company_id left join public.company_subscriptions s on s.company_id = c.id
   where m.user_id = (select auth.uid()) and m.role = 'owner'
$$;
revoke all on function public.my_owned_companies() from public, anon;
grant execute on function public.my_owned_companies() to authenticated;

notify pgrst, 'reload schema';
