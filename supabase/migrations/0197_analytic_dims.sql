-- 0197 — ten analytic dimensions (owner's request 2026-12-04; was «not built» in the finance spec of 0121).
-- Beside the cost centre, the company names up to ten dimensions of its own (region, product line, channel, campaign, vehicle…)
-- and their values. Each journal line may carry one value per dimension (journal_line_dims, beside the immutable lines). Lines get
-- them when posted: manual entries and drafts send {"dims": {"1": value, "3": value}} per line, post_journal stores them, and a
-- reversal carries its original's dimensions so they net to zero. dim_report gives revenue, expense and net per value of one
-- dimension for a period, with what was left without a value. Finance (je) manages them.

create table if not exists public.analytic_dims (
  company_id uuid not null references public.companies(id) on delete cascade,
  slot int not null check (slot between 1 and 10),
  name text not null check (length(btrim(name)) between 2 and 40), name_en text check (name_en is null or length(name_en) <= 40),
  active boolean not null default true,
  primary key (company_id, slot)
);
create table if not exists public.analytic_values (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  slot int not null check (slot between 1 and 10),
  code text not null check (length(btrim(code)) between 1 and 20),
  name text not null check (length(btrim(name)) between 1 and 80),
  active boolean not null default true,
  unique (company_id, slot, code),
  foreign key (company_id, slot) references public.analytic_dims(company_id, slot) on delete cascade
);
create index if not exists analytic_values_dim on public.analytic_values(company_id, slot);
create table if not exists public.journal_line_dims (
  line_id bigint primary key references public.journal_lines(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  d1 uuid references public.analytic_values(id), d2 uuid references public.analytic_values(id), d3 uuid references public.analytic_values(id),
  d4 uuid references public.analytic_values(id), d5 uuid references public.analytic_values(id), d6 uuid references public.analytic_values(id),
  d7 uuid references public.analytic_values(id), d8 uuid references public.analytic_values(id), d9 uuid references public.analytic_values(id),
  d10 uuid references public.analytic_values(id)
);
create index if not exists journal_line_dims_company_id_fk on public.journal_line_dims(company_id);
do $$ begin for i in 1..10 loop execute format('create index if not exists journal_line_dims_d%s_fk on public.journal_line_dims(d%s)', i, i); end loop; end $$;
create trigger journal_line_dims_immutable before update or delete on public.journal_line_dims for each row execute function public.block_change();

alter table public.analytic_dims enable row level security;
alter table public.analytic_values enable row level security;
alter table public.journal_line_dims enable row level security;
drop policy if exists ad_read on public.analytic_dims;
create policy ad_read on public.analytic_dims for select using (public.fin_can(company_id, 'je') or public.fin_can(company_id, 'ledger'));
drop policy if exists ad_write on public.analytic_dims;
create policy ad_write on public.analytic_dims for all using (public.fin_can(company_id, 'je')) with check (public.fin_can(company_id, 'je'));
drop policy if exists av_read on public.analytic_values;
create policy av_read on public.analytic_values for select using (public.fin_can(company_id, 'je') or public.fin_can(company_id, 'ledger'));
drop policy if exists av_write on public.analytic_values;
create policy av_write on public.analytic_values for all using (public.fin_can(company_id, 'je')) with check (public.fin_can(company_id, 'je'));
drop policy if exists jld_read on public.journal_line_dims;
create policy jld_read on public.journal_line_dims for select using (public.fin_can(company_id, 'je') or public.fin_can(company_id, 'ledger'));
revoke all on public.analytic_dims, public.analytic_values, public.journal_line_dims from anon;
revoke insert, update, delete on public.journal_line_dims from authenticated;
grant select, insert, update, delete on public.analytic_dims, public.analytic_values to authenticated;
grant select on public.journal_line_dims to authenticated;

-- the line's {"1": value, …} checked against the company's active dimensions → a row of d1..d10 (null when the line has none)
create or replace function public.jl_dims_row(p_company uuid, p_dims jsonb) returns uuid[]
language plpgsql stable security definer set search_path = public as $$
declare out uuid[] := array[null,null,null,null,null,null,null,null,null,null]::uuid[]; k text; v uuid; any_ boolean := false;
begin
  if p_dims is null or jsonb_typeof(p_dims) <> 'object' then return null; end if;
  for k in select jsonb_object_keys(p_dims) loop
    if k !~ '^([1-9]|10)$' then raise exception 'بعد تحليلي غير صحيح'; end if;
    v := nullif(p_dims->>k, '')::uuid;
    continue when v is null;
    if not exists(select 1 from public.analytic_values x join public.analytic_dims d on d.company_id = x.company_id and d.slot = x.slot
                  where x.id = v and x.company_id = p_company and x.slot = k::int and x.active and d.active) then raise exception 'قيمة البعد التحليلي غير صحيحة'; end if;
    out[k::int] := v; any_ := true;
  end loop;
  return case when any_ then out end;
end $$;

-- post_journal as in 0093, plus the lines' dimensions
create or replace function public.post_journal(p_company uuid, p_date date, p_memo text, p_source text, p_source_id uuid, p_lines jsonb, p_reverses uuid default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare jid uuid; l jsonb; d numeric := 0; c numeric := 0; n int := 0; pre text; dcc uuid := nullif(current_setting('waad.cc', true), '')::uuid; r record; dr uuid[];
begin
  for l in select * from jsonb_array_elements(p_lines) loop
    if round(coalesce((l->>'d')::numeric,0),2) = 0 and round(coalesce((l->>'c')::numeric,0),2) = 0 then continue; end if;
    if not exists(select 1 from public.accounts where company_id = p_company and code = l->>'a' and not is_header) then
      raise exception 'الحساب % غير موجود أو رئيسي', l->>'a'; end if;
    if nullif(l->>'cc', '') is not null and not exists(select 1 from public.cost_centers where id = (l->>'cc')::uuid and company_id = p_company) then
      raise exception 'مركز التكلفة غير موجود'; end if;
    d := d + round(coalesce((l->>'d')::numeric,0),2); c := c + round(coalesce((l->>'c')::numeric,0),2); n := n + 1;
  end loop;
  if n < 2 or d <> c then raise exception 'قيد غير متوازن (مدين % / دائن %)', d, c; end if;
  if dcc is not null and not exists(select 1 from public.cost_centers where id = dcc and company_id = p_company) then dcc := null; end if;
  pre := case p_source when 'manual' then 'JV' when 'reversal' then 'RJ' when 'opening' then 'OB' else 'AJ' end;
  insert into public.journal_entries(company_id, no, date, memo, source, source_id, reverses)
  values (p_company, public.next_doc_no(p_company, pre), p_date, p_memo, p_source, p_source_id, p_reverses) returning id into jid;
  insert into public.journal_lines(entry_id, company_id, account_code, debit, credit, cost_center_id, memo)
  select jid, p_company, x->>'a', round(coalesce((x->>'d')::numeric,0),2), round(coalesce((x->>'c')::numeric,0),2),
         coalesce(nullif(x->>'cc', '')::uuid, case when a.type in ('rev','exp') then dcc end), left(nullif(trim(x->>'m'), ''), 200)
  from jsonb_array_elements(p_lines) with ordinality t(x, o) join public.accounts a on a.company_id = p_company and a.code = x->>'a'
  where round(coalesce((x->>'d')::numeric,0),2) <> 0 or round(coalesce((x->>'c')::numeric,0),2) <> 0
  order by t.o;
  -- the k-th kept line ↔ the k-th inserted line (ids follow the insert order)
  for r in with src as (select x, row_number() over (order by o) rn from jsonb_array_elements(p_lines) with ordinality t(x, o)
                        where (round(coalesce((x->>'d')::numeric,0),2) <> 0 or round(coalesce((x->>'c')::numeric,0),2) <> 0) and x ? 'dims'),
                ins as (select id, row_number() over (order by id) rn from public.journal_lines where entry_id = jid)
           select ins.id, src.x->'dims' dims from src join ins on ins.rn = src.rn loop
    dr := public.jl_dims_row(p_company, r.dims);
    if dr is not null then
      insert into public.journal_line_dims(line_id, company_id, d1, d2, d3, d4, d5, d6, d7, d8, d9, d10) values (r.id, p_company, dr[1], dr[2], dr[3], dr[4], dr[5], dr[6], dr[7], dr[8], dr[9], dr[10]);
    end if;
  end loop;
  return jid;
end $$;

-- a reversal carries the original lines' dimensions
create or replace function public.reverse_journal(p_entry uuid, p_date date default current_date) returns uuid
language plpgsql security definer set search_path = public as $$
declare j public.journal_entries;
begin
  select * into j from public.journal_entries where id = p_entry;
  if not found then raise exception 'القيد غير موجود'; end if;
  perform public.require_fin(j.company_id, 'jepost');
  if j.source <> 'manual' then raise exception 'القيود الآلية تُعكس بإلغاء مستندها'; end if;
  if exists(select 1 from public.journal_entries where reverses = p_entry) then raise exception 'القيد معكوس مسبقاً'; end if;
  return public.post_journal(j.company_id, p_date, 'عكس ' || j.no || ' — ' || j.memo, 'reversal', null,
    (select jsonb_agg(jsonb_build_object('a', l.account_code, 'd', l.credit, 'c', l.debit, 'cc', l.cost_center_id)
        || case when x.line_id is null then '{}'::jsonb else jsonb_build_object('dims', jsonb_strip_nulls(jsonb_build_object('1', x.d1, '2', x.d2, '3', x.d3, '4', x.d4, '5', x.d5,
             '6', x.d6, '7', x.d7, '8', x.d8, '9', x.d9, '10', x.d10))) end order by l.id)
     from public.journal_lines l left join public.journal_line_dims x on x.line_id = l.id where l.entry_id = p_entry), p_entry);
end $$;

-- revenue, expense and net per value of one dimension (lines without a value = «بدون»)
create or replace function public.dim_report(p_company uuid, p_slot int, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not (public.fin_can(p_company, 'je') or public.fin_can(p_company, 'ledger') or public.fin_can(p_company, 'reports')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_slot not between 1 and 10 then raise exception 'بعد تحليلي غير صحيح'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('value', v, 'code', vc, 'name', vn, 'revenue', rev, 'expense', ex, 'net', rev - ex) order by vc nulls last)
    from (select (array[x.d1, x.d2, x.d3, x.d4, x.d5, x.d6, x.d7, x.d8, x.d9, x.d10])[p_slot] v,
                 max(av.code) vc, max(av.name) vn,
                 sum(case when a.type = 'rev' then l.credit - l.debit else 0 end) rev, sum(case when a.type = 'exp' then l.debit - l.credit else 0 end) ex
            from public.journal_lines l join public.journal_entries j on j.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
            left join public.journal_line_dims x on x.line_id = l.id
            left join public.analytic_values av on av.id = (array[x.d1, x.d2, x.d3, x.d4, x.d5, x.d6, x.d7, x.d8, x.d9, x.d10])[p_slot]
           where l.company_id = p_company and j.date between p_from and p_to and a.type in ('rev', 'exp')
           group by 1) z), '[]');
end $$;

revoke all on function public.jl_dims_row(uuid, jsonb) from public, anon, authenticated;
revoke all on function public.dim_report(uuid, int, date, date) from public, anon;
grant execute on function public.dim_report(uuid, int, date, date) to authenticated;
notify pgrst, 'reload schema';
