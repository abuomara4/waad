-- 0268: review round 2 (2026-12-15), finance and sales: petty-cash VAT in the VAT return, document-level VAT so the books and the
-- ZATCA e-invoice agree, a ZATCA document that can never be built no longer holds its chain, offline till sales dated when they were
-- made, the withholding-tax remittance marks only what it paid, and a till credit sale above the approval rule is sent for approval
-- from the till (owner's decision WAD-64, 2026-12-15).


-- ======================================================================================================================
-- 1. The VAT return left out petty-cash VAT. petty_claim_decide (0125) debits 1400 with the VAT of the claim's tax invoices (the
--    supplier's VAT number is required by petty_claim_submit, 0160), but vat_summary / vat_docs added input VAT only from purchase
--    bills and purchase credit notes, so the return showed more VAT due than the books. Approved petty claims (the only other posting
--    that debits 1400: every function was searched for '1400') now count: the lines with VAT as standard-rated purchases, on the
--    claim's date; their drill-down kind is 'petty'. Lines without VAT are not counted as zero-rated purchases: they are usually
--    outside the scope of VAT (fees, fines), and the claim does not say which.
create or replace function public.vat_summary(p_company uuid, p_from date, p_to date)
returns table(sales_taxable numeric, sales_zero numeric, output_vat numeric, purchases_taxable numeric, purchases_zero numeric, input_vat numeric, net_vat numeric)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'vat');
  return query
  with s as (select coalesce(sum(l.amount) filter (where l.vat_rate > 0),0) t, coalesce(sum(l.amount) filter (where l.vat_rate = 0),0) z, coalesce(sum(l.vat),0) v
             from public.sales_invoice_lines l join public.sales_invoices i on i.id = l.invoice_id
             where i.company_id = p_company and i.status = 'posted' and i.date between p_from and p_to),
       p as (select coalesce(sum(l.amount) filter (where l.vat_rate > 0),0) t, coalesce(sum(l.amount) filter (where l.vat_rate = 0),0) z, coalesce(sum(l.vat),0) v
             from public.purchase_bill_lines l join public.purchase_bills b on b.id = l.bill_id
             where b.company_id = p_company and b.status = 'posted' and b.date between p_from and p_to),
       pc as (select coalesce(sum((x->>'amount')::numeric), 0) t, coalesce(sum((x->>'vat')::numeric), 0) v
             from public.petty_claims c cross join lateral jsonb_array_elements(c.lines) x
             where c.company_id = p_company and c.status = 'approved' and c.date between p_from and p_to and coalesce((x->>'vat')::numeric, 0) > 0),
       cs as (select coalesce(sum(l.amount) filter (where l.vat_rate > 0),0) t, coalesce(sum(l.amount) filter (where l.vat_rate = 0),0) z, coalesce(sum(l.vat),0) v
             from public.credit_note_lines l join public.credit_notes n on n.id = l.note_id
             where n.company_id = p_company and n.kind = 'sales' and n.date between p_from and p_to),
       cp as (select coalesce(sum(l.amount) filter (where l.vat_rate > 0),0) t, coalesce(sum(l.amount) filter (where l.vat_rate = 0),0) z, coalesce(sum(l.vat),0) v
             from public.credit_note_lines l join public.credit_notes n on n.id = l.note_id
             where n.company_id = p_company and n.kind = 'purchase' and n.date between p_from and p_to)
  select s.t - cs.t, s.z - cs.z, s.v - cs.v, p.t + pc.t - cp.t, p.z - cp.z, p.v + pc.v - cp.v, (s.v - cs.v) - (p.v + pc.v - cp.v) from s, p, pc, cs, cp;
end $$;

create or replace function public.vat_docs(p_company uuid, p_from date, p_to date, p_box text)
returns table(kind text, id uuid, doc_id uuid, no text, date date, party text, amount numeric, vat numeric)
language plpgsql stable security definer set search_path = public as $$
declare z boolean := p_box like '%zero'; s boolean := p_box like 'sales%';
begin
  perform public.require_fin(p_company, 'vat');
  if p_box not in ('sales','sales_zero','purch','purch_zero') then raise exception 'خانة غير معروفة'; end if;
  return query
  select x.kind, x.id, x.doc_id, x.no, x.date, coalesce(p.name, x.who), x.amount, x.vat from (
    select case when i.doc_type = 'debit' then 'debit' else 'invoice' end kind, i.id, i.id doc_id, i.no, i.date, i.party_id, null::text who,
           sum(l.amount) amount, sum(l.vat) vat
      from public.sales_invoices i join public.sales_invoice_lines l on l.invoice_id = i.id
     where s and i.company_id = p_company and i.status = 'posted' and i.date between p_from and p_to and (l.vat_rate = 0) = z group by i.id
    union all
    select 'bill', b.id, b.id, coalesce(b.supplier_ref, b.no), b.date, b.party_id, null, sum(l.amount), sum(l.vat)
      from public.purchase_bills b join public.purchase_bill_lines l on l.bill_id = b.id
     where not s and b.company_id = p_company and b.status = 'posted' and b.date between p_from and p_to and (l.vat_rate = 0) = z group by b.id
    union all
    select 'petty', c.id, c.id, c.no, c.date, null::uuid, (select e.full_name from public.petty_funds f join public.employees e on e.id = f.employee_id where f.id = c.fund_id),
           sum((x->>'amount')::numeric), sum((x->>'vat')::numeric)
      from public.petty_claims c cross join lateral jsonb_array_elements(c.lines) x
     where p_box = 'purch' and c.company_id = p_company and c.status = 'approved' and c.date between p_from and p_to and coalesce((x->>'vat')::numeric, 0) > 0
     group by c.id
    union all
    select 'credit', n.id, n.doc_id, n.no, n.date, n.party_id, null, -sum(l.amount), -sum(l.vat)
      from public.credit_notes n join public.credit_note_lines l on l.note_id = n.id
     where n.company_id = p_company and n.kind = case when s then 'sales' else 'purchase' end and n.date between p_from and p_to and (l.vat_rate = 0) = z group by n.id
  ) x left join public.parties p on p.id = x.party_id
  order by x.date, x.no;
end $$;


-- ======================================================================================================================
-- 2. Document-level VAT. ZATCA's XML Implementation Standard (v1.2, 2023-05-19, ch. 10 «Rounding», p. 29): «VAT category tax amount
--    (BT-110) shall be rounded on document level and not as a summation of rounded Invoice line VAT amounts»; BR-CO-17 / BR-S-09
--    (pp. 38-39): category tax amount = taxable amount × rate / 100, rounded to two decimals. The standard has no rule tying a line's
--    VAT (KSA-11) to its amount × rate (BR-KSA-51: KSA-12 = BT-131 + KSA-11; BR-KSA-52: KSA-11 present; BR-KSA-DEC-03: two decimals).
--    Waad rounded each line and added them up, so many equal lines drifted (222 × 1.03 at 15%: 33.30 posted against 34.30), the
--    builder refused the document and its whole chain waited. Now each rate's VAT is round(Σ line amounts × rate / 100, 2) and the
--    lines carry it: each line gets its exact VAT rounded down or up (never more than a halala from it) by cumulative rounding, so
--    any run of consecutive lines is within a halala of its own exact VAT. Books, VAT return, printed invoice and e-invoice agree.
--
--    vat_alloc: amounts, optional lower/upper bounds per line (null = the exact VAT rounded down / up), the rate → each line's VAT.
--    The total is round(Σ exact) kept within the bounds' sums (lines pushed back inside their bounds give or take the halalas, the
--    furthest from their exact VAT first, ties to the earlier line). Pure; app/src/pos.js computes the same total.
create or replace function public.vat_alloc(p_amt numeric[], p_rate numeric, p_lo numeric[] default null, p_hi numeric[] default null) returns numeric[]
language plpgsql immutable set search_path = public as $$
declare n int := coalesce(array_length(p_amt, 1), 0); ex numeric[]; lo numeric[]; hi numeric[]; v numeric[]; i int; best int; tgt numeric; tot numeric := 0; cum numeric := 0;
begin
  if n = 0 then return '{}'; end if;
  if coalesce(p_rate, 0) = 0 then return array_fill(0::numeric, array[n]); end if;
  ex := array_fill(0::numeric, array[n]); lo := ex; hi := ex; v := ex;
  for i in 1 .. n loop
    ex[i] := p_amt[i] * p_rate;                                   -- in halalas
    lo[i] := coalesce(round(p_lo[i] * 100), floor(ex[i]));
    hi[i] := greatest(coalesce(round(p_hi[i] * 100), ceil(ex[i])), lo[i]);
    -- cumulative rounding: each line = round(running total) − round(running total before it), so every run of consecutive lines
    -- (and a credit note returning some of them) stays within a halala of its exact VAT
    cum := cum + ex[i];
    v[i] := least(greatest(round(cum) - round(cum - ex[i]), lo[i]), hi[i]);
    tot := tot + v[i];
  end loop;
  tgt := round((select sum(x) from unnest(ex) x));
  tgt := least(greatest(tgt, (select sum(x) from unnest(lo) x)), (select sum(x) from unnest(hi) x));
  while tot < tgt loop
    best := null;
    for i in 1 .. n loop
      if v[i] < hi[i] and (best is null or ex[i] - v[i] > ex[best] - v[best]) then best := i; end if;
    end loop;
    exit when best is null;
    v[best] := v[best] + 1; tot := tot + 1;
  end loop;
  while tot > tgt loop
    best := null;
    for i in 1 .. n loop
      if v[i] > lo[i] and (best is null or v[i] - ex[i] > v[best] - ex[best]) then best := i; end if;
    end loop;
    exit when best is null;
    v[best] := v[best] - 1; tot := tot - 1;
  end loop;
  for i in 1 .. n loop v[i] := v[i] / 100; end loop;
  return v;
end $$;
revoke all on function public.vat_alloc(numeric[], numeric, numeric[], numeric[]) from public, anon, authenticated;

-- post_sales_invoice (0003, unchanged otherwise): the lines' VAT is spread per rate before the totals and the journal are written.
-- Every sales path goes through it (till, orders, recurring, claims, rentals, consignments, debit notes).
create or replace function public.post_sales_invoice(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  iid uuid; l jsonb; it public.items; st record; q numeric; pr numeric; vr numeric; amt numeric; vt numeric; cst numeric;
  sub numeric := 0; v_vat numeric := 0; cogs numeric := 0; rev_goods numeric := 0; rev_svc numeric := 0;
  d date := coalesce((p_doc->>'date')::date, current_date); pid uuid := (p_doc->>'party')::uuid; no text; g record; va numeric[];
begin
  perform public.require_fin(p_company, 'sales');
  if not exists(select 1 from public.parties where id = pid and company_id = p_company and kind = 'customer') then raise exception 'اختر العميل'; end if;
  if d > current_date then raise exception 'تاريخ الفاتورة لا يكون في المستقبل'; end if;
  if (p_doc->>'due') is not null and (p_doc->>'due')::date < d then raise exception 'تاريخ الاستحقاق قبل تاريخ الفاتورة'; end if;
  if jsonb_array_length(coalesce(p_doc->'lines','[]')) = 0 then raise exception 'أضف بنداً واحداً على الأقل'; end if;
  -- stock availability per item (aggregated across lines)
  for l in select jsonb_build_object('item', x->>'item', 'qty', sum((x->>'qty')::numeric)) from jsonb_array_elements(p_doc->'lines') x group by x->>'item' loop
    select * into it from public.items where id = (l->>'item')::uuid and company_id = p_company;
    if not found then raise exception 'صنف غير موجود'; end if;
    if it.type = 'stock' then
      select * into st from public.stock_state(it.id);
      if (l->>'qty')::numeric > st.qty then raise exception 'الكمية المتوفرة من «%» % فقط', it.name, st.qty; end if;
    end if;
  end loop;
  no := public.next_doc_no(p_company, 'INV');
  insert into public.sales_invoices(company_id, no, date, due_date, party_id, subtotal, vat, total, note)
  values (p_company, no, d, coalesce((p_doc->>'due')::date, d), pid, 0, 0, 0, p_doc->>'note') returning id into iid;
  for l in select * from jsonb_array_elements(p_doc->'lines') loop
    select * into it from public.items where id = (l->>'item')::uuid;
    q := (l->>'qty')::numeric; pr := round((l->>'price')::numeric, 2); vr := coalesce((l->>'vat')::numeric, 15);
    if q is null or q <= 0 then raise exception 'الكمية أكبر من صفر'; end if;
    if pr is null or pr < 0 then raise exception 'أدخل السعر'; end if;
    amt := round(q * pr, 2); vt := round(amt * vr / 100, 2); cst := 0;
    if it.type = 'stock' then
      select * into st from public.stock_state(it.id);
      cst := case when st.qty = q then st.value else round(st.avg_cost * q, 2) end;
      insert into public.stock_moves(company_id, item_id, date, qty, value, source, source_id) values (p_company, it.id, d, -q, -cst, 'sale', iid);
      rev_goods := rev_goods + amt;
    else rev_svc := rev_svc + amt; end if;
    insert into public.sales_invoice_lines(invoice_id, item_id, qty, unit_price, vat_rate, amount, vat, cost) values (iid, it.id, q, pr, vr, amt, vt, cst);
    sub := sub + amt; cogs := cogs + cst;
  end loop;
  -- document-level VAT per rate (ZATCA standard ch. 10, BR-CO-17)
  for g in select vat_rate, array_agg(id order by id) ids, array_agg(amount order by id) amts from public.sales_invoice_lines where invoice_id = iid and vat_rate > 0 group by vat_rate loop
    va := public.vat_alloc(g.amts, g.vat_rate);
    update public.sales_invoice_lines l set vat = x.v from unnest(g.ids, va) x(id, v) where l.id = x.id and l.vat is distinct from x.v;
  end loop;
  select coalesce(sum(vat), 0) into v_vat from public.sales_invoice_lines where invoice_id = iid;
  update public.sales_invoices set subtotal = sub, vat = v_vat, total = sub + v_vat where id = iid;
  perform public.post_journal(p_company, d, 'فاتورة مبيعات ' || no, 'sales', iid, jsonb_build_array(
    jsonb_build_object('a','1200','d',sub + v_vat), jsonb_build_object('a','4100','c',rev_goods), jsonb_build_object('a','4200','c',rev_svc),
    jsonb_build_object('a','2200','c',v_vat), jsonb_build_object('a','5100','d',cogs), jsonb_build_object('a','1300','c',cogs)));
  return iid;
end $$;

-- post_credit_note (0265): a sales credit note's VAT is spread the same way, within what is left of each invoice line's VAT: a line
-- returning the last of its quantity still takes exactly what is left (the notes of a line add up to the line, 0265), the others take
-- their exact share rounded down or up, never more than what is left. So the note's VAT is round(Σ amounts × rate) whenever the
-- invoice's VAT allows it; only when it does not (three returns of 0.10 from 3 × 0.10 = 0.30 + 0.05: 0.02 + 0.02 + 0.01) the last
-- note takes what is left — crediting more VAT than the invoice charged would be wrong in the books and the return.
-- Purchase notes keep their line figures (they follow the supplier's document, not a ZATCA document of ours).
create or replace function public.post_credit_note(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  k text := p_doc->>'kind'; did uuid := (p_doc->>'doc')::uuid; d date := coalesce((p_doc->>'date')::date, current_date);
  rsn text := trim(coalesce(p_doc->>'reason','')); nid uuid; no text; l jsonb; q numeric; used numeric; u_amt numeric; u_vat numeric; u_cst numeric;
  src record; ddate date; pid uuid; st text; amt numeric; vt numeric; cst numeric; it public.items; ss record;
  sub numeric := 0; v_vat numeric := 0; cogs numeric := 0; acc jsonb := '{}'; lines jsonb := '[]'; a text;
  mine jsonb := '{}'; m jsonb; prep jsonb := '[]'; i int; r numeric; va numeric[]; ix int[]; am numeric[]; lo numeric[]; hi numeric[]; x jsonb;
begin
  perform public.require_fin(p_company, 'void');
  if k not in ('sales','purchase') then raise exception 'نوع الإشعار غير صالح'; end if;
  if length(rsn) < 3 then raise exception 'اكتب سبب الإشعار'; end if;
  if k = 'sales' then select date, party_id, status into ddate, pid, st from public.sales_invoices where id = did and company_id = p_company for update;
  else select date, party_id, status into ddate, pid, st from public.purchase_bills where id = did and company_id = p_company for update; end if;
  if ddate is null then raise exception 'المستند غير موجود'; end if;
  if st <> 'posted' then raise exception 'المستند ملغى'; end if;
  if d < ddate then raise exception 'التاريخ قبل تاريخ الفاتورة'; end if;
  if d > current_date then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  if jsonb_array_length(coalesce(p_doc->'lines','[]')) = 0 then raise exception 'أدخل كمية مرتجع لبند واحد على الأقل'; end if;
  -- pass 1: each line's share, bounds for its VAT (what this note took of the same line before counts as used)
  for l in select * from jsonb_array_elements(p_doc->'lines') loop
    q := (l->>'qty')::numeric;
    if q is null or q <= 0 then raise exception 'الكمية أكبر من صفر'; end if;
    if k = 'sales' then
      select id, item_id, null::text account_code, qty, unit_price, vat_rate, amount, vat, cost into src from public.sales_invoice_lines where id = (l->>'line')::bigint and invoice_id = did;
    else
      select id, item_id, account_code, qty, unit_price, vat_rate, amount, vat, 0::numeric cost into src from public.purchase_bill_lines where id = (l->>'line')::bigint and bill_id = did;
    end if;
    if not found then raise exception 'بند غير موجود في الفاتورة'; end if;
    select coalesce(sum(cl.qty),0), coalesce(sum(cl.amount),0), coalesce(sum(cl.vat),0), coalesce(sum(cl.cost),0) into used, u_amt, u_vat, u_cst
      from public.credit_note_lines cl join public.credit_notes n on n.id = cl.note_id where n.doc_id = did and cl.src_line = src.id;
    m := coalesce(mine->(src.id::text), '{"q":0,"a":0,"v":0,"c":0}');
    used := used + (m->>'q')::numeric; u_amt := u_amt + (m->>'a')::numeric; u_vat := u_vat + (m->>'v')::numeric; u_cst := u_cst + (m->>'c')::numeric;
    if q > src.qty - used then raise exception 'كمية المرتجع أكبر من المتاح (%)', src.qty - used; end if;
    r := greatest(src.vat - u_vat, 0);
    if q = src.qty - used then
      -- the last of the line: exactly what is left
      amt := greatest(src.amount - u_amt, 0); vt := r; cst := greatest(src.cost - u_cst, 0);
      x := jsonb_build_object('lo', vt, 'hi', vt);
    else
      amt := least(round(src.amount * q / src.qty, 2), greatest(src.amount - u_amt, 0));
      vt := least(round(amt * src.vat_rate / 100, 2), r);
      cst := least(round(src.cost / src.qty * q, 2), greatest(src.cost - u_cst, 0));
      x := jsonb_build_object('lo', least(floor(amt * src.vat_rate) / 100, r), 'hi', least(ceil(amt * src.vat_rate) / 100, r));
    end if;
    prep := prep || jsonb_build_array(x || jsonb_build_object('src', src.id, 'item', src.item_id, 'acc', src.account_code, 'qty', q, 'price', src.unit_price,
      'rate', src.vat_rate, 'amt', amt, 'vt', vt, 'cst', cst));
    mine := jsonb_set(mine, array[src.id::text], jsonb_build_object('q', (m->>'q')::numeric + q, 'a', (m->>'a')::numeric + amt, 'v', (m->>'v')::numeric + vt, 'c', (m->>'c')::numeric + cst));
  end loop;
  -- pass 2 (sales): the note's VAT per rate at document level, within each line's bounds
  if k = 'sales' then
    for r in select distinct (e->>'rate')::numeric from jsonb_array_elements(prep) e where (e->>'rate')::numeric > 0 loop
      select array_agg((o - 1)::int order by o), array_agg((e->>'amt')::numeric order by o), array_agg((e->>'lo')::numeric order by o), array_agg((e->>'hi')::numeric order by o)
        into ix, am, lo, hi from jsonb_array_elements(prep) with ordinality t(e, o) where (e->>'rate')::numeric = r;
      va := public.vat_alloc(am, r, lo, hi);
      for i in 1 .. array_length(ix, 1) loop prep := jsonb_set(prep, array[ix[i]::text, 'vt'], to_jsonb(va[i])); end loop;
    end loop;
  end if;
  no := public.next_doc_no(p_company, case k when 'sales' then 'CN' else 'DN' end);
  insert into public.credit_notes(company_id, no, kind, doc_id, party_id, date, reason, subtotal, vat, total)
  values (p_company, no, k, did, pid, d, rsn, 0, 0, 0) returning id into nid;
  for x in select * from jsonb_array_elements(prep) loop
    q := (x->>'qty')::numeric; amt := (x->>'amt')::numeric; vt := (x->>'vt')::numeric; cst := (x->>'cst')::numeric; it := null;
    if x->>'item' is not null then select * into it from public.items where id = (x->>'item')::uuid; end if;
    if k = 'sales' then
      a := case when it.type = 'service' then '4200' else '4100' end;
      if it.type = 'stock' then
        insert into public.stock_moves(company_id, item_id, date, qty, value, source, source_id, note) values (p_company, it.id, d, q, cst, 'return', nid, rsn);
        cogs := cogs + cst;
      else cst := 0; end if;
    else
      cst := 0;
      if x->>'item' is null then a := x->>'acc';
      elsif it.type = 'stock' then
        a := '1300';
        select * into ss from public.stock_state(it.id);
        if ss.qty < q then raise exception 'الكمية المتوفرة من «%» % فقط', it.name, ss.qty; end if;
        insert into public.stock_moves(company_id, item_id, date, qty, value, source, source_id, note) values (p_company, it.id, d, -q, -amt, 'return', nid, rsn);
      else a := '5500'; end if;
    end if;
    insert into public.credit_note_lines(note_id, src_line, item_id, account_code, qty, unit_price, vat_rate, amount, vat, cost)
    values (nid, (x->>'src')::bigint, (x->>'item')::uuid, x->>'acc', q, (x->>'price')::numeric, (x->>'rate')::numeric, amt, vt, cst);
    acc := jsonb_set(acc, array[a], to_jsonb(coalesce((acc->>a)::numeric,0) + amt));
    sub := sub + amt; v_vat := v_vat + vt;
  end loop;
  update public.credit_notes set subtotal = sub, vat = v_vat, total = sub + v_vat where id = nid;
  if k = 'sales' then
    for a in select jsonb_object_keys(acc) loop lines := lines || jsonb_build_array(jsonb_build_object('a',a,'d',(acc->>a)::numeric)); end loop;
    lines := lines || jsonb_build_array(jsonb_build_object('a','2200','d',v_vat), jsonb_build_object('a','1200','c',sub + v_vat),
                                       jsonb_build_object('a','1300','d',cogs), jsonb_build_object('a','5100','c',cogs));
    perform public.post_journal(p_company, d, 'إشعار دائن ' || no, 'sales_return', nid, lines);
  else
    lines := jsonb_build_array(jsonb_build_object('a','2100','d',sub + v_vat), jsonb_build_object('a','1400','c',v_vat));
    for a in select jsonb_object_keys(acc) loop lines := lines || jsonb_build_array(jsonb_build_object('a',a,'c',(acc->>a)::numeric)); end loop;
    perform public.post_journal(p_company, d, 'مرتجع مشتريات ' || no, 'purchase_return', nid, lines);
  end if;
  return nid;
end $$;
revoke all on function public.post_credit_note(uuid, jsonb) from public, anon;
grant execute on function public.post_credit_note(uuid, jsonb) to authenticated;


-- ======================================================================================================================
-- 3. A document ZATCA's builder can never build (a data error, not a network one) was retried every 10 minutes for ever and, being
--    'error', held every later document of its unit (zatca_claim waits on 'pending'/'error'). The sender now marks it 'failed'
--    (process.ts: a ZDocError from zatca.ts): final, shown on the invoice and in the ZATCA card, and not waited on. The chain goes on
--    the way it already does after a refusal ('rejected', which never held the chain): the next document's previous-invoice hash
--    (KSA-13) is the hash of the last document of the unit that was built. A failed document was never signed, so it has no hash.
alter table public.zatca_docs drop constraint if exists zatca_docs_status_check;
alter table public.zatca_docs add constraint zatca_docs_status_check check (status in ('pending','reported','cleared','warning','rejected','error','failed'));

create or replace function public.zatca_unit_prev_hash(p_company uuid, p_unit uuid, p_icv bigint) returns text
language plpgsql stable security definer set search_path = public as $$
declare h text; ok boolean;
begin
  if p_icv <= 1 then return 'NWZlY2ViNjZmZmM4NmYzOGQ5NTI3ODZjNmQ2OTZjNzljMmRiYzIzOWRkNGU5MWI0NjcyOWQ3M2EyN2ZiNTdlOQ=='; end if;
  select z.hash, true into h, ok from public.zatca_docs z
   where z.company_id = p_company and z.unit is not distinct from p_unit and z.icv < p_icv and not (z.status = 'failed' and z.hash is null)
   order by z.icv desc limit 1;
  if not coalesce(ok, false) then return 'NWZlY2ViNjZmZmM4NmYzOGQ5NTI3ODZjNmQ2OTZjNzljMmRiYzIzOWRkNGU5MWI0NjcyOWQ3M2EyN2ZiNTdlOQ=='; end if;
  return h;   -- null while that document waits to be signed
end $$;
revoke all on function public.zatca_unit_prev_hash(uuid, uuid, bigint) from public, anon, authenticated;


-- ======================================================================================================================
-- 4. An offline till sale was booked on the day it reached the server: pos_sale dated the invoice, its due date and its receipts
--    current_date, so a sale made offline on the last evening of a month landed in the next month and VAT period. pos_sale_offline now
--    hands pos_sale the sale's own day (Riyadh time of p_at, never after today) through a transaction-local setting that only it sets;
--    a day already closed in the books (books_closed_through) is not reopened: the sale then takes today's date, as before, and keeps
--    its real time in pos_offline_sales.sold_at. ZATCA keeps IssueDate = the moment it was issued and the sale day as supply date (0265).
create or replace function public.pos_sale(p_company uuid, p_shift uuid, p_doc jsonb, p_cash numeric, p_card numeric, p_cheque jsonb default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare s public.pos_shifts; l jsonb; it public.items; lim numeric; disc numeric := 0; pr numeric; q numeric; iid uuid; tot numeric;
  ca numeric := round(coalesce(p_cash, 0), 2); cd numeric := round(coalesce(p_card, 0), 2); pty uuid := nullif(p_doc->>'party', '')::uuid;
  cq numeric := round(coalesce((p_cheque->>'amount')::numeric, 0), 2); cp public.pos_promos; has_cp boolean := false; listed numeric := 0; pp numeric; mgr boolean;
  d date := least(coalesce(nullif(current_setting('waad.pos_date', true), '')::date, current_date), current_date);
begin
  perform public.require_fin(p_company, 'sales');
  select * into s from public.pos_shifts where id = p_shift and company_id = p_company;
  if not found or s.status <> 'open' or s.opened_by <> auth.uid() then raise exception 'افتح ورديتك أولا'; end if;
  if ca < 0 or cd < 0 or cq < 0 then raise exception 'المبلغ لا يكون سالبا'; end if;
  if cq > 0 and exists(select 1 from public.parties where id = pty and name = 'عميل نقدي') then raise exception 'الدفع بشيك لعميل مسجّل — اختر العميل'; end if;
  select pos_max_disc into lim from public.companies where id = p_company;
  mgr := public.has_role(p_company, array['owner','admin','finance']);
  if nullif(btrim(coalesce(p_doc->>'coupon', '')), '') is not null then
    select * into cp from public.pos_promos where company_id = p_company and kind = 'coupon' and code = upper(btrim(p_doc->>'coupon')) for update;
    if not found or not public.pos_promo_live(cp) then raise exception 'الكوبون غير صالح أو منتهي'; end if;
    has_cp := true;
  end if;
  for l in select x from jsonb_array_elements(coalesce(p_doc->'lines', '[]')) x loop
    select * into it from public.items where id = nullif(l->>'item', '')::uuid and company_id = p_company;
    if found then listed := listed + round(coalesce((l->>'qty')::numeric, 0) * it.sale_price, 2); end if;
  end loop;
  if has_cp and listed < cp.min_total then raise exception 'الكوبون لمشتريات من % فأكثر', cp.min_total; end if;
  for l in select x from jsonb_array_elements(coalesce(p_doc->'lines', '[]')) x loop
    select * into it from public.items where id = nullif(l->>'item', '')::uuid and company_id = p_company;
    if not found then raise exception 'صنف غير موجود'; end if;
    pr := round((l->>'price')::numeric, 2); q := (l->>'qty')::numeric;
    if pr is null or q is null or q <= 0 or pr < 0 then raise exception 'تحقق من الكمية والسعر'; end if;
    if it.sale_price > 0 and pr < it.sale_price then
      select coalesce(max(p.pct), 0) into pp from public.pos_promos p where p.company_id = p_company and p.kind = 'auto' and public.pos_promo_live(p) and public.pos_promo_fits(p, it.id, it.category);
      if has_cp and public.pos_promo_fits(cp, it.id, it.category) then pp := greatest(pp, cp.pct); end if;
      if (1 - pr / it.sale_price) * 100 > pp + lim + 0.005 and not mgr then
        raise exception 'الخصم على «%» أكبر من الحد المسموح (%)', it.name, (pp + lim) || '%'; end if;
      disc := disc + round(q * (it.sale_price - pr), 2);
    end if;
  end loop;
  perform set_config('waad.pos_shift', p_shift::text, true); perform set_config('waad.pos_disc', disc::text, true);
  iid := public.post_sales_invoice_sn(p_company, jsonb_build_object('party', pty, 'date', d, 'due', d, 'lines', p_doc->'lines'));
  perform set_config('waad.pos_shift', '', true); perform set_config('waad.pos_disc', '', true);
  if has_cp then insert into public.pos_promo_uses(promo_id, invoice_id, company_id) values (cp.id, iid, p_company); end if;
  select total into tot from public.sales_invoices where id = iid;
  if ca + cd + cq > tot + 0.005 then raise exception 'المدفوع أكبر من الإجمالي'; end if;
  if cq > 0 then perform public.cheque_save(p_company, jsonb_build_object('direction', 'in', 'party', pty, 'invoice', iid, 'amount', cq, 'issue_date', d,
    'due_date', coalesce(nullif(p_cheque->>'due_date', ''), d::text), 'cheque_no', p_cheque->>'cheque_no', 'bank', p_cheque->>'bank', 'note', 'نقطة البيع')); end if;
  if cd > 0 then perform public.record_payment(p_company, jsonb_build_object('direction', 'in', 'party', pty, 'invoice', iid, 'amount', cd, 'date', d, 'account', '1120')); end if;
  if ca > 0 then perform public.record_payment(p_company, jsonb_build_object('direction', 'in', 'party', pty, 'invoice', iid, 'amount', ca, 'date', d, 'account', '1110')); end if;
  return iid;
end $$;

create or replace function public.pos_sale_offline(p_company uuid, p_shift uuid, p_doc jsonb, p_cash numeric, p_card numeric, p_client text, p_at timestamptz) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c public.companies; inv uuid; r jsonb; sd date;
begin
  select * into c from public.companies where id = p_company;
  if not found or not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not c.pos_offline then raise exception 'البيع دون اتصال غير مفعّل في منشأتك'; end if;
  if p_client is null or p_client !~ '^[A-Za-z0-9-]{8,64}$' then raise exception 'معرّف البيع غير صحيح' using errcode = '22023'; end if;
  select invoice_id into inv from public.pos_offline_sales where company_id = p_company and client_id = p_client;
  if found then return jsonb_build_object('invoice', inv, 'duplicate', true); end if;   -- already sent: a retry does nothing
  if p_at is null or p_at > now() + interval '2 minutes' or p_at < now() - interval '72 hours' then raise exception 'وقت البيع دون اتصال غير صحيح' using errcode = '22023'; end if;
  if coalesce((p_doc->>'points')::int, 0) <> 0 then raise exception 'لا تُستخدم النقاط دون اتصال' using errcode = '22023'; end if;
  -- the sale's own day, unless that day is already closed in the books
  sd := least((p_at at time zone 'Asia/Riyadh')::date, current_date);
  if c.books_closed_through is null or sd > c.books_closed_through then perform set_config('waad.pos_date', sd::text, true); end if;
  r := public.pos_sale_pts(p_company, p_shift, p_doc || jsonb_build_object('client', coalesce(nullif(btrim(coalesce(p_doc->>'client', '')), ''), p_client)),
                           coalesce(p_cash, 0), coalesce(p_card, 0), null);
  perform set_config('waad.pos_date', '', true);
  if coalesce((r->>'duplicate')::boolean, false) then return r; end if;
  insert into public.pos_offline_sales(company_id, client_id, invoice_id, sold_at) values (p_company, p_client, (r->>'invoice')::uuid, p_at);
  return r || jsonb_build_object('offline', true);
end $$;
revoke all on function public.pos_sale_offline(uuid, uuid, jsonb, numeric, numeric, text, timestamptz) from public, anon;
grant execute on function public.pos_sale_offline(uuid, uuid, jsonb, numeric, numeric, text, timestamptz) to authenticated;


-- ======================================================================================================================
-- 5. wht_remit (0257) locked the month's open rows, added them up, posted, then marked "every open row of the month" remitted: a
--    row committed by someone else in between (READ COMMITTED: the update takes a new snapshot) was marked remitted without being
--    paid. The rows locked are the rows added up and the only rows marked.
create or replace function public.wht_remit(p_company uuid, p_month date, p_account text, p_date date) returns numeric
language plpgsql security definer set search_path = public as $$
declare ms date := date_trunc('month', p_month)::date; amt numeric; ids uuid[]; jid uuid; d date := coalesce(p_date, current_date);
begin
  perform public.require_fin(p_company, 'purch');
  if p_account not in (select code from public.accounts where company_id = p_company and parent_code = '1100' and not is_header) then raise exception 'اختر الصندوق أو البنك'; end if;
  -- the month's open rows are locked and added up in one statement: a second remittance waits, then finds nothing left to pay
  select array_agg(x.id), coalesce(sum(x.tax), 0) into ids, amt
    from (select w.id, w.tax from public.wht_records w where w.company_id = p_company and date_trunc('month', w.date) = ms and w.remitted_at is null for update) x;
  if amt <= 0 then raise exception 'لا توجد ضريبة استقطاع غير مسددة لهذا الشهر'; end if;
  if amt > public.account_balance(p_company, p_account, d) then raise exception 'الرصيد المتاح %', public.account_balance(p_company, p_account, d); end if;
  jid := public.post_journal(p_company, d, 'سداد ضريبة الاستقطاع لشهر ' || to_char(ms, 'YYYY-MM'), 'wht', null,
    jsonb_build_array(jsonb_build_object('a', '2360', 'd', amt), jsonb_build_object('a', p_account, 'c', amt)));
  update public.wht_records set remitted_at = d, remit_entry = jid where id = any(ids);
  return amt;
end $$;
revoke all on function public.wht_remit(uuid, date, text, date) from public, anon;
grant execute on function public.wht_remit(uuid, date, text, date) to authenticated;


-- ======================================================================================================================
-- 6. WAD-64, owner's decision (2026-12-15): a till sale whose UNPAID part is above the sales-invoice approval rule (appr_doc_of,
--    0262) is sent for approval from the till. Nothing is recorded while it waits: appr_submit tries the sale inside a savepoint and
--    rolls it back (no invoice, stock move, payment, ZATCA document or sale key), and keeps the call (cart, payments, sale key). The
--    approvers see it in «مسارات الاعتماد» and the bell (appr_inbox). On approval the cashier completes it from the till with the SAME
--    cart: pos_appr_complete refuses a cart that changed, then runs the stored call through appr_execute, so prices, discounts and stock
--    are checked again and the sale key keeps it to one invoice. On rejection the cashier sees the reason and takes payment instead.
--    Nobody approves a till sale he sent himself, the owner included.
create or replace function public.appr_call_sql(p_rpc text) returns text language sql immutable set search_path = public as $$
  select case p_rpc
    when 'sales_doc_save_wh' then 'select public.sales_doc_save_wh($1, $2->''p_doc'')::text'
    when 'record_payment' then 'select public.record_payment($1, $2->''p_doc'')::text'
    when 'record_payment_fx' then 'select public.record_payment_fx($1, $2->''p_doc'')::text'
    when 'post_credit_note_cc' then 'select public.post_credit_note_cc($1, $2->''p_doc'')::text'
    when 'post_manual_journal' then 'select public.post_manual_journal($1, ($2->>''p_date'')::date, $2->>''p_memo'', $2->''p_lines'')::text'
    when 'po_save_wh' then 'select public.po_save_wh($1, $2->''p_doc'')::text'
    when 'po_bill' then 'select public.po_bill($1, $2->''p_doc'')::text'
    when 'pos_sale_pts' then 'select public.pos_sale_held($1, ''pos_sale_pts'', $2)::text'
    when 'pos_sale_gift' then 'select public.pos_sale_held($1, ''pos_sale_gift'', $2)::text'
  end
$$;
revoke all on function public.appr_call_sql(text) from public, anon, authenticated;

-- the till call kept in the request, run on the cashier's open shift (the one he sent it from, or his new one if he closed it)
create or replace function public.pos_sale_held(p_company uuid, p_rpc text, p_args jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare sh uuid := nullif(p_args->>'p_shift', '')::uuid;
begin
  if not exists(select 1 from public.pos_shifts s where s.id = sh and s.company_id = p_company and s.status = 'open' and s.opened_by = (select auth.uid())) then
    select s.id into sh from public.pos_shifts s where s.company_id = p_company and s.status = 'open' and s.opened_by = (select auth.uid()) order by s.opened_at desc limit 1;
    if sh is null then raise exception 'افتح ورديتك أولا'; end if;
  end if;
  if p_rpc = 'pos_sale_pts' then
    return public.pos_sale_pts(p_company, sh, p_args->'p_doc', (p_args->>'p_cash')::numeric, (p_args->>'p_card')::numeric, nullif(p_args->'p_cheque', 'null'::jsonb));
  elsif p_rpc = 'pos_sale_gift' then
    return public.pos_sale_gift(p_company, sh, p_args->'p_doc', (p_args->>'p_cash')::numeric, (p_args->>'p_card')::numeric, nullif(p_args->'p_cheque', 'null'::jsonb),
                                p_args->>'p_gift_code', (p_args->>'p_gift')::numeric);
  end if;
  raise exception 'غير مصرح' using errcode = '42501';
end $$;
revoke all on function public.pos_sale_held(uuid, text, jsonb) from public, anon, authenticated;

-- the cashier sends the sale for approval (the title tells the approver what it is)
create or replace function public.pos_appr_submit(p_company uuid, p_rpc text, p_args jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare pn text; n int;
begin
  if p_rpc not in ('pos_sale_pts','pos_sale_gift') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.require_fin(p_company, 'sales');
  if nullif(btrim(coalesce(p_args->'p_doc'->>'client', '')), '') is null then raise exception 'معرّف البيع غير صحيح' using errcode = '22023'; end if;
  select name into pn from public.parties where id = nullif(p_args->'p_doc'->>'party', '')::uuid and company_id = p_company;
  n := jsonb_array_length(coalesce(p_args->'p_doc'->'lines', '[]'));
  return public.appr_submit(p_company, p_rpc, p_args, left('نقطة البيع: بيع آجل — ' || coalesce(pn, '') || ' — ' || n || ' بند', 300));
end $$;
revoke all on function public.pos_appr_submit(uuid, text, jsonb) from public, anon;
grant execute on function public.pos_appr_submit(uuid, text, jsonb) to authenticated;

-- where the sent sale stands (the maker, the owner or an admin): pending | approved | rejected (with the reason) | cancelled | done
create or replace function public.pos_appr_status(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare p public.appr_requests;
begin
  select * into p from public.appr_requests where id = p_id;
  if not found or p.rpc not in ('pos_sale_pts','pos_sale_gift') or not (p.maker = (select auth.uid()) or public.has_role(p.company_id, array['owner','admin'])) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('id', p.id, 'no', p.no, 'status', p.status, 'amount', p.amount, 'invoice', p.doc_id,
    'note', (select a.note from public.appr_actions a where a.request_id = p.id and not a.ok order by a.at desc limit 1),
    'by', (select a.actor_name from public.appr_actions a where a.request_id = p.id order by a.at desc limit 1));
end $$;
revoke all on function public.pos_appr_status(uuid) from public, anon;
grant execute on function public.pos_appr_status(uuid) to authenticated;

-- the cashier completes the approved sale: only with the cart and payments that were approved (the shift may be a new one)
create or replace function public.pos_appr_complete(p_id uuid, p_rpc text, p_args jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare p public.appr_requests; res text;
begin
  select * into p from public.appr_requests where id = p_id for update;
  if not found or p.rpc not in ('pos_sale_pts','pos_sale_gift') or not (p.maker = (select auth.uid()) or public.has_role(p.company_id, array['owner','admin'])) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p.status = 'done' then return jsonb_build_object('invoice', p.doc_id, 'duplicate', true, 'status', 'done'); end if;
  if p.status in ('pending','rejected','cancelled') then return public.pos_appr_status(p_id); end if;
  if p_rpc is distinct from p.rpc or (p_args - 'p_shift') is distinct from (p.args - 'p_shift') then
    raise exception 'تغيّر البيع بعد إرساله للاعتماد، فلا يُكمل بهذا الاعتماد: ألغِ الطلب وأرسل البيع الجديد للاعتماد'; end if;
  res := public.appr_execute(p_id);
  return res::jsonb || jsonb_build_object('status', 'done');
end $$;
revoke all on function public.pos_appr_complete(uuid, text, jsonb) from public, anon;
grant execute on function public.pos_appr_complete(uuid, text, jsonb) to authenticated;

-- no self-approval of a till sale (owner included); otherwise as 0231
create or replace function public.appr_acts_for(p public.appr_requests) returns text
language plpgsql stable security definer set search_path = public as $$
declare s jsonb; me uuid := (select auth.uid()); td date := public.riyadh_today(); u text; r text;
begin
  if p.status <> 'pending' or p.steps->p.step is null then return null; end if;
  s := public.appr_norm(p.steps->p.step);
  if p.maker = me and p.rpc in ('pos_sale_pts','pos_sale_gift') then return null; end if;
  if public.has_role(p.company_id, array['owner']) then return ''; end if;
  if p.maker = me then return null; end if;
  if exists(select 1 from public.appr_actions a where a.request_id = p.id and a.actor = me) then return null; end if;
  if (s->'users') ? me::text then return me::text; end if;
  for r in select * from jsonb_array_elements_text(s->'roles') loop
    if public.has_role(p.company_id, array[r]) then return ''; end if;
  end loop;
  -- covering for someone on leave (approval delegations, 0135)
  for u in select dl.from_user::text from public.approval_delegations dl
            where dl.company_id = p.company_id and dl.to_user = me and td between dl.from_date and coalesce(dl.to_date, td) loop
    if (s->'users') ? u and not exists(select 1 from public.appr_actions a where a.request_id = p.id and a.step = p.step and a.for_user::text = u) then return u; end if;
    for r in select * from jsonb_array_elements_text(s->'roles') loop
      if public.appr_user_has_role(p.company_id, u::uuid, r) then return ''; end if;
    end loop;
  end loop;
  -- escalated: no one acted within the rule's hours → the system admin may act
  if p.escalate_hours is not null and now() > p.step_at + make_interval(hours => p.escalate_hours) and public.has_role(p.company_id, array['admin']) then return ''; end if;
  return null;
end $$;

create or replace function public.appr_act(p_id uuid, p_ok boolean, p_note text default null) returns text
language plpgsql security definer set search_path = public as $$
declare p public.appr_requests; s jsonb; fu text; left_n int;
begin
  select * into p from public.appr_requests where id = p_id for update;
  if not found then raise exception 'غير موجود'; end if;
  if p.status <> 'pending' then raise exception 'الطلب ليس بانتظار الاعتماد'; end if;
  if p.maker = (select auth.uid()) and (p.rpc in ('pos_sale_pts','pos_sale_gift') or not public.has_role(p.company_id, array['owner'])) then raise exception 'لا تعتمد مستندا طلبته بنفسك'; end if;
  fu := public.appr_acts_for(p);
  if fu is null then raise exception 'ليست خطوتك في هذا الاعتماد' using errcode = '42501'; end if;
  if not p_ok and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
  insert into public.appr_actions(request_id, company_id, step, actor, actor_name, ok, note, for_user)
  values (p.id, p.company_id, p.step, (select auth.uid()), public.signer_name(p.company_id), p_ok, nullif(btrim(coalesce(p_note, '')), ''), nullif(fu, '')::uuid);
  if not p_ok then update public.appr_requests set status = 'rejected', decided_at = now() where id = p.id; return 'rejected'; end if;
  s := public.appr_norm(p.steps->p.step);
  -- «all»: the step waits until every named person (or his delegate) approved; the owner's approval closes it
  if s->>'mode' = 'all' and not public.has_role(p.company_id, array['owner']) then
    select count(*) into left_n from jsonb_array_elements_text(s->'users') u(x)
     where not exists(select 1 from public.appr_actions a where a.request_id = p.id and a.step = p.step and a.ok and coalesce(a.for_user, a.actor)::text = u.x);
    if left_n > 0 then return 'waiting'; end if;
  end if;
  if p.step + 1 >= jsonb_array_length(p.steps) then update public.appr_requests set status = 'approved', decided_at = now() where id = p.id; return 'approved'; end if;
  update public.appr_requests set step = p.step + 1, step_at = now() where id = p.id; return 'next';
end $$;

-- ======================================================================================================================
-- 7. RLS performance (0219's rule, review round 2): the finance/sales policies that chose the permission per row called the definer
--    function fin_can(company_id, CASE …) once for every row (a party list of 50,000 rows = 50,000 calls). They now test the row's
--    company against the SET of companies where the user holds that permission (perm_cos, 0219), worked out once per statement.
--    Access is identical: fin_can(c, p) is true exactly when c IN perm_cos(p) (perm_cos = the user's companies where fin_can holds),
--    and the CASE keeps the same choice of permission (an unexpected or null kind/direction still falls to 'purch'). Measured on
--    50,000 parties and 50,000 payments of one company: a count went from ~26 s to ~20 ms; every test user sees the same rows.
drop policy if exists party_read on public.parties;
create policy party_read on public.parties for select using (
  case kind when 'customer' then company_id in (select public.perm_cos('sales')) else company_id in (select public.perm_cos('purch')) end);
drop policy if exists party_write on public.parties;
create policy party_write on public.parties for insert with check (
  case kind when 'customer' then company_id in (select public.perm_cos('sales')) else company_id in (select public.perm_cos('purch')) end);
drop policy if exists party_update on public.parties;
create policy party_update on public.parties for update
  using (case kind when 'customer' then company_id in (select public.perm_cos('sales')) else company_id in (select public.perm_cos('purch')) end)
  with check (case kind when 'customer' then company_id in (select public.perm_cos('sales')) else company_id in (select public.perm_cos('purch')) end);
drop policy if exists pay_read on public.payments;
create policy pay_read on public.payments for select using (
  case direction when 'in' then company_id in (select public.perm_cos('sales')) else company_id in (select public.perm_cos('purch')) end);
drop policy if exists ch_read on public.cheques;
create policy ch_read on public.cheques for select using (
  case direction when 'in' then company_id in (select public.perm_cos('sales')) else company_id in (select public.perm_cos('purch')) end);
drop policy if exists cn_read on public.credit_notes;
create policy cn_read on public.credit_notes for select using (
  case kind when 'sales' then company_id in (select public.perm_cos('sales')) else company_id in (select public.perm_cos('purch')) end);
drop policy if exists agreements_all on public.agreements;
create policy agreements_all on public.agreements for all
  using (case when direction = 'sale' then company_id in (select public.perm_cos('sales')) else company_id in (select public.perm_cos('purch')) end)
  with check (case when direction = 'sale' then company_id in (select public.perm_cos('sales')) else company_id in (select public.perm_cos('purch')) end);
drop policy if exists agreement_files_all on public.agreement_files;
create policy agreement_files_all on public.agreement_files for all
  using (exists(select 1 from public.agreements a where a.id = agreement_files.agreement_id and a.company_id = agreement_files.company_id
    and case when a.direction = 'sale' then a.company_id in (select public.perm_cos('sales')) else a.company_id in (select public.perm_cos('purch')) end))
  with check (exists(select 1 from public.agreements a where a.id = agreement_files.agreement_id and a.company_id = agreement_files.company_id
    and case when a.direction = 'sale' then a.company_id in (select public.perm_cos('sales')) else a.company_id in (select public.perm_cos('purch')) end));

notify pgrst, 'reload schema';
