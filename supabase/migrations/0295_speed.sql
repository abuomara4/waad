-- 0295: speed review 2026-12-19 («every screen fast», measured on a 5,000-employee company).
-- 1. field_changes («سجل التغييرات»): the actor's name was looked up for every audit row of the period before the newest 1,000
--    were kept (35,000 rows after a 5,000-employee import: 2.9 s). The rows are now cut to the newest 1,000 first and only those
--    get a name, and each row's old and new records are unpacked once (not once per field). Same columns, same rows, same order.
-- 2. home_figures: the home page's three figures (staff at work, posted sales, posted purchases) counted and summed in the
--    database instead of downloading every row (a shop with 50,000 invoices sent each one's total to the phone on every start).
--    Security invoker: it reads through the caller's own row rules, so each figure is exactly what the old reads returned; a
--    non-member is refused like every other company function.
-- 3. app_start: the start of the system in ONE request instead of five rounds one after the other (each round trip is ~0.2 s from
--    Riyadh on 4G and ~0.6 s on a weak line, and a browser talking HTTP/1.1 sends at most six at once). It answers what boot()
--    asked separately: mfa_state, is_platform_admin, my_companies, and the chosen company's context (the reads of core.js
--    ctxFetch, in the same order and shape). Security invoker: every read goes through the caller's own row rules and the
--    functions' own checks, exactly as the separate requests did; a piece that fails answers what the app used when that
--    request failed. The context is left out while a two-step verification is pending (the app then asks after it), and a
--    company the caller does not belong to gets no answer at all (null: the app falls back to the separate requests).

create or replace function public.field_changes(p_company uuid, p_from date, p_to date, p_entity text, p_entity_id text) returns table(at timestamptz, actor text, action text, entity text, entity_id text, label text, field text, old_value text, new_value text)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  perform public.require_role(p_company, array['owner','admin']);
  return query
  with r as (
    -- the newest 1,000 of each kind first, in the index's order (company, time): the union's newest 1,000 are always among them
    (select a.id, a.at, a.actor, a.action, a.entity, a.entity_id, k.key field, left(k.ov, 300) old_value, left(k.nv, 300) new_value
       from public.audit_log a
       -- the old and new records are each unpacked once per row (data->'old'->key per key unpacked the whole stored record again: 0.65 ms a row)
       cross join lateral (select n.key, o.value #>> '{}' ov, n.value #>> '{}' nv
                             from jsonb_each(coalesce(a.data->'new', '{}'::jsonb)) n left join jsonb_each(coalesce(a.data->'old', '{}'::jsonb)) o on o.key = n.key
                            where o.value is distinct from n.value
                              and n.key not in ('updated_at','created_at','last_seen_at','last_sign_in_at') and n.key !~ '(token|hash|secret|password|_key$|^data$|^logo$|signature)') k
      where a.company_id = p_company and a.action = 'update' and a.at >= p_from and a.at < p_to + 1
        and (p_entity is null or a.entity = p_entity) and (p_entity_id is null or a.entity_id = p_entity_id)
      order by a.at desc limit 1000)
    union all
    (select a.id, a.at, a.actor, a.action, a.entity, a.entity_id, null, null, null
       from public.audit_log a
      where a.company_id = p_company and a.action in ('insert','delete') and a.at >= p_from and a.at < p_to + 1
        and (p_entity is null or a.entity = p_entity) and (p_entity_id is null or a.entity_id = p_entity_id)
      order by a.at desc limit 1000)
    order by 2 desc limit 1000)
  -- the record's name and the actor's name only for the rows shown
  select r.at, coalesce((select coalesce(e.full_name, u.email) from auth.users u left join public.members m on m.user_id = u.id and m.company_id = p_company
                          left join public.employees e on e.id = m.employee_id where u.id = r.actor limit 1), '—'),
         r.action, r.entity, r.entity_id,
         case when r.action = 'update' then coalesce(a.data->'new'->>'full_name', a.data->'new'->>'name', a.data->'new'->>'no', a.data->'new'->>'code', a.data->>'full_name', a.data->>'name', a.data->>'no')
              else coalesce(a.data->>'full_name', a.data->>'name', a.data->>'no', a.data->>'code') end,
         r.field, r.old_value, r.new_value
    from r join public.audit_log a on a.id = r.id order by r.at desc;
end $$;
revoke all on function public.field_changes(uuid, date, date, text, text) from public, anon;
grant execute on function public.field_changes(uuid, date, date, text, text) to authenticated;

create or replace function public.home_figures(p_company uuid) returns table(emps bigint, sales numeric, purch numeric)
language plpgsql stable security invoker set search_path = public as $$
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query select
    (select count(*) from public.employees e where e.company_id = p_company and e.end_date is null),
    (select coalesce(sum(s.total), 0) from public.sales_invoices s where s.company_id = p_company and s.status = 'posted'),
    (select coalesce(sum(b.total), 0) from public.purchase_bills b where b.company_id = p_company and b.status = 'posted');
end $$;
revoke all on function public.home_figures(uuid) from public, anon;
grant execute on function public.home_figures(uuid) to authenticated;

create or replace function public.app_start(p_company uuid) returns jsonb
language plpgsql volatile security invoker set search_path = public as $$
declare
  uid uuid := (select auth.uid()); mfa jsonb; plat boolean; comps jsonb; c jsonb; cid uuid; emp uuid; roles text[]; fr text[];
  ctx jsonb[] := '{}'; v jsonb;
begin
  if uid is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  begin mfa := public.mfa_state(); exception when others then mfa := null; end;
  begin plat := coalesce(public.is_platform_admin(), false); exception when others then plat := false; end;
  select coalesce(jsonb_agg(to_jsonb(x) - 'n' order by n), '[]'::jsonb) into comps from public.my_companies() with ordinality x(company_id, name, role, employee_id, code, must_change_password, roles, perms, group_id, group_name, n);
  -- a company that is not the user's gets no answer at all (the app then asks separately, as before, and opens the first)
  if p_company is not null and not exists(select 1 from jsonb_array_elements(comps) e where (e->>'company_id')::uuid = p_company) then return null; end if;
  -- the company boot() opens: the one asked for, else the first (core.js loadContext)
  select e into c from jsonb_array_elements(comps) with ordinality a(e, n) order by (e->>'company_id')::uuid is distinct from p_company, n limit 1;
  if c is null or (mfa is not null and case when coalesce((mfa->>'enrolled')::boolean, false) then coalesce(mfa->>'aal', '') <> 'aal2' else coalesce((mfa->>'required')::boolean, false) end) then
    return jsonb_build_object('mfa', mfa, 'plat', plat, 'comps', comps, 'c', c, 'ctx', null);
  end if;
  cid := (c->>'company_id')::uuid; emp := nullif(c->>'employee_id', '')::uuid;
  roles := coalesce(nullif(array(select jsonb_array_elements_text(c->'roles')), '{}'), array[c->>'role']);
  fr := array(select r from unnest(array['accountant','storekeeper','manager','employee']) r where r = any(roles));
  -- 0 companies, 1 subscription, 2 renewal, 3 role permissions, 4 my employee record, 5 a petty fund, 6 one of my team
  ctx := ctx || coalesce((select jsonb_agg(to_jsonb(t)) from public.companies t where t.id = cid), '[]'::jsonb);
  begin v := coalesce((select jsonb_agg(to_jsonb(t)) from public.company_subscriptions t where t.company_id = cid), '[]'::jsonb); exception when others then v := '[]'; end; ctx := ctx || v;
  begin v := public.my_renewal(cid); exception when others then v := null; end; ctx := array_append(ctx, v);
  ctx := ctx || case when cardinality(fr) > 0 then coalesce((select jsonb_agg(jsonb_build_object('perm', t.perm)) from public.finance_permissions t where t.company_id = cid and t.role = any(fr)), '[]'::jsonb) else '[]'::jsonb end;
  ctx := ctx || case when emp is not null then coalesce((select jsonb_agg(to_jsonb(t)) from public.employees t where t.id = emp), '[]'::jsonb) else '[]'::jsonb end;
  begin v := case when emp is not null then coalesce((select jsonb_agg(jsonb_build_object('id', t.id)) from (select id from public.petty_funds where employee_id = emp limit 1) t), '[]'::jsonb) else '[]'::jsonb end; exception when others then v := '[]'; end; ctx := ctx || v;
  begin v := case when emp is not null then coalesce((select jsonb_agg(x) from (select x from public.my_team(cid) x where x->>'end_date' is null limit 1) t), '[]'::jsonb) else '[]'::jsonb end; exception when others then v := '[]'; end; ctx := ctx || v;
  -- 7 my group, 8 the plan, 9 custom fields, 10 my projects, 11 my deliveries
  begin v := case when c->>'group_id' is not null then public.my_group() end; exception when others then v := null; end; ctx := array_append(ctx, v);
  begin v := public.my_plan(cid); exception when others then v := null; end; ctx := array_append(ctx, v);
  begin v := coalesce((select jsonb_agg(to_jsonb(t) order by t.sort, t.created_at) from public.custom_fields t where t.company_id = cid), '[]'::jsonb); exception when others then v := '[]'; end; ctx := ctx || v;
  begin v := case when emp is not null then coalesce(public.my_time_projects(cid), '[]'::jsonb) else '[]'::jsonb end; exception when others then v := '[]'; end; ctx := array_append(ctx, v);
  begin v := case when emp is not null then coalesce(public.my_deliveries(cid), '[]'::jsonb) else '[]'::jsonb end; exception when others then v := '[]'; end; ctx := array_append(ctx, v);
  -- 12 delegations, 13 IT, 14 legal, 15 governance team, 16 my open resolutions, 17 board, 18 support teams, 19 GRC teams
  begin v := coalesce((select jsonb_agg(jsonb_build_object('perm', t.perm, 'granted_at', t.granted_at, 'granted_by_name', t.granted_by_name)) from public.dept_delegations t where t.company_id = cid and t.user_id = uid), '[]'::jsonb); exception when others then v := '[]'; end; ctx := ctx || v;
  begin v := coalesce((select jsonb_agg(jsonb_build_object('user_id', t.user_id)) from public.it_team t where t.company_id = cid and t.user_id = uid), '[]'::jsonb); exception when others then v := '[]'; end; ctx := ctx || v;
  begin v := coalesce((select jsonb_agg(jsonb_build_object('user_id', t.user_id)) from public.legal_team t where t.company_id = cid and t.user_id = uid), '[]'::jsonb); exception when others then v := '[]'; end; ctx := ctx || v;
  begin v := coalesce((select jsonb_agg(jsonb_build_object('user_id', t.user_id)) from public.gov_team t where t.company_id = cid and t.user_id = uid), '[]'::jsonb); exception when others then v := '[]'; end; ctx := ctx || v;
  begin v := case when emp is not null then coalesce((select jsonb_agg(jsonb_build_object('id', t.id)) from public.gov_resolutions t where t.owner_emp = emp and t.status in ('open','in_progress')), '[]'::jsonb) else '[]'::jsonb end; exception when others then v := '[]'; end; ctx := ctx || v;
  begin v := coalesce((select jsonb_agg(jsonb_build_object('id', t.id)) from public.gov_members t where t.company_id = cid and t.user_id = uid), '[]'::jsonb); exception when others then v := '[]'; end; ctx := ctx || v;
  begin v := case when emp is not null then coalesce((select jsonb_agg(jsonb_build_object('team_id', t.team_id)) from public.cs_team_members t where t.employee_id = emp and t.active), '[]'::jsonb) else '[]'::jsonb end; exception when others then v := '[]'; end; ctx := ctx || v;
  begin v := coalesce((select jsonb_agg(jsonb_build_object('area', t.area)) from public.grc_team t where t.company_id = cid and t.user_id = uid), '[]'::jsonb); exception when others then v := '[]'; end; ctx := ctx || v;
  -- 20 ZATCA settings, 21 ZATCA units, 22 menu preferences, 23 sole-owner approval mode
  begin v := coalesce((select jsonb_agg(jsonb_build_object('enabled', t.enabled)) from public.zatca_settings t where t.company_id = cid), '[]'::jsonb); exception when others then v := '[]'; end; ctx := ctx || v;
  begin v := coalesce((select jsonb_agg(jsonb_build_object('branch_id', t.branch_id)) from public.zatca_units t where t.company_id = cid and t.enabled), '[]'::jsonb); exception when others then v := '[]'; end; ctx := ctx || v;
  begin v := coalesce((select jsonb_agg(to_jsonb(t)) from public.nav_prefs t where t.company_id = cid), '[]'::jsonb); exception when others then v := '[]'; end; ctx := ctx || v;
  begin v := public.solo_info(cid); exception when others then v := null; end; ctx := array_append(ctx, v);
  return jsonb_build_object('mfa', mfa, 'plat', plat, 'comps', comps, 'c', c, 'ctx', to_jsonb(ctx));
end $$;
revoke all on function public.app_start(uuid) from public, anon;
grant execute on function public.app_start(uuid) to authenticated;

notify pgrst, 'reload schema';
