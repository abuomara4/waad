-- 0425: a finance manager limited to some branches waited up to 8 seconds for the tax alerts (load test of 2027-01-02): the branch and the proof were
-- asked for every invoice of the company. Now the few invoices with an export line are found first, and only those are asked about. Same answer.
create or replace function public.exports_open(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not (public.fin_can(p_company, 'sales') or public.fin_can(p_company, 'vat')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((
    with x as materialized (
      select s.id, sum(l.amount) a from public.sales_invoices s join public.sales_invoice_lines l on l.invoice_id = s.id and l.vat_code = 'VATEX-SA-32'
       where s.company_id = p_company and s.status = 'posted' and not s.is_opening group by s.id having sum(l.amount) is not null),
    o as materialized (select (p_company in (select public.unscoped_cos())) wide, (p_company not in (select public.rep_own_cos())) alls)
    select jsonb_agg(jsonb_build_object('id', s.id, 'no', s.no, 'date', s.date, 'party', p.name, 'total', x.a, 'due', s.date + 90, 'days', s.date + 90 - public.riyadh_today()) order by s.date, s.no)
      from x cross join o join public.sales_invoices s on s.id = x.id join public.parties p on p.id = s.party_id
     where not public.export_proof_ok(s.export_doc)
       and (o.wide or public.branch_ok(p_company, s.branch_id)) and (o.alls or s.sales_rep_id in (select public.my_emp_ids()))
       and x.a > coalesce((select sum(cl.amount) from public.credit_note_lines cl join public.credit_notes n on n.id = cl.note_id where n.doc_id = s.id and public.cnl_code(cl) = 'VATEX-SA-32'), 0)), '[]');
end $$;
