-- 0228: «مسارات الاعتماد» — one approval engine for any financial document (owner's request 2026-12-09, Waad for large companies).
-- The owner/admin sets rules: a document type, an amount above which approval is needed, and up to five ordered steps (a role or a
-- named user). Enforcement is on the server: a deferred check on each document table refuses a document above a rule's amount unless
-- it is created by an approved request. The screens send the document for approval with the exact call that creates it (appr_submit
-- dry-runs it to know its type and amount); after the last step approves, the maker issues it (appr_execute runs the same call).
-- Nothing is posted, numbered or sent to ZATCA before approval. Rules: maker ≠ approver, one person acts once per request (the owner
-- may override both), a rejection needs a reason. System jobs (no signed-in user), POS sales, opening balances and payment batches
-- (they have their own second approval, 0208) are not gated.

create table if not exists public.appr_rules (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  doc_type text not null check (doc_type in ('sales_invoice','sales_order','quote','credit_note','payment_out','journal','purchase_order','purchase_bill')),
  min_amount numeric(16,2) not null default 0 check (min_amount >= 0),
  steps jsonb not null check (jsonb_typeof(steps) = 'array' and jsonb_array_length(steps) between 1 and 5),
  active boolean not null default true,
  note text check (length(note) <= 500),
  created_at timestamptz not null default now(),
  unique (company_id, doc_type, min_amount)
);
create table if not exists public.appr_requests (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  doc_type text not null,
  amount numeric(16,2) not null,
  title text check (length(title) <= 300),
  rpc text not null, args jsonb not null,
  maker uuid not null, maker_name text,
  steps jsonb not null, step int not null default 0,
  status text not null default 'pending' check (status in ('pending','approved','rejected','cancelled','done')),
  doc_id uuid, done_at timestamptz, decided_at timestamptz,
  created_at timestamptz not null default now(),
  unique (company_id, no)
);
create table if not exists public.appr_actions (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.appr_requests(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  step int not null, actor uuid not null, actor_name text, ok boolean not null, note text check (length(note) <= 1000),
  at timestamptz not null default now()
);
create index if not exists appr_rules_co on public.appr_rules(company_id, doc_type);
create index if not exists appr_requests_co on public.appr_requests(company_id, status);
create index if not exists appr_requests_maker on public.appr_requests(maker);
create index if not exists appr_requests_doc on public.appr_requests(doc_id);
create index if not exists appr_actions_req on public.appr_actions(request_id);
create index if not exists appr_actions_co on public.appr_actions(company_id);

alter table public.appr_rules enable row level security;
alter table public.appr_requests enable row level security;
alter table public.appr_actions enable row level security;
-- every member reads the rules (to know what needs approval); owner/admin write them
create policy appr_rules_read on public.appr_rules for select using (company_id in (select public.my_cos()));
create policy appr_rules_write on public.appr_rules for all using (company_id in (select public.role_cos(array['owner','admin']))) with check (company_id in (select public.role_cos(array['owner','admin'])));
-- requests and their history: the maker, and the company's management roles (approvers come from them); written only by functions
create policy appr_requests_read on public.appr_requests for select using (maker = (select auth.uid()) or company_id in (select public.role_cos(array['owner','admin','hr','finance','accountant','storekeeper','sales','purch'])));
create policy appr_actions_read on public.appr_actions for select using (company_id in (select public.role_cos(array['owner','admin','hr','finance','accountant','storekeeper','sales','purch']))
  or request_id in (select r.id from public.appr_requests r where r.maker = (select auth.uid())));
grant select on public.appr_requests, public.appr_actions to authenticated;
grant select, insert, update, delete on public.appr_rules to authenticated;

-- steps: [{"role": "finance"} | {"user": "<uuid>"}, "label": "..."]
create or replace function public.appr_rules_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare s jsonb;
begin
  for s in select * from jsonb_array_elements(new.steps) loop
    if s ? 'role' then
      if s->>'role' not in ('owner','admin','hr','finance','accountant','storekeeper','sales','purch') then raise exception 'دور غير معروف في خطوة الاعتماد'; end if;
    elsif s ? 'user' then
      if not exists(select 1 from public.members m where m.company_id = new.company_id and m.user_id::text = s->>'user') then raise exception 'المعتمد ليس في منشأتك'; end if;
    else raise exception 'كل خطوة تحتاج دورا أو شخصا'; end if;
  end loop;
  return new;
end $$;
drop trigger if exists appr_rules_guard on public.appr_rules;
create trigger appr_rules_guard before insert or update on public.appr_rules for each row execute function public.appr_rules_guard();

-- the type and amount of a gated row, read at the end of the transaction (totals are set after the lines)
create or replace function public.appr_doc_of(p_table text, p_id uuid, out doc_type text, out amount numeric, out company_id uuid)
language plpgsql stable security definer set search_path = public as $$
begin
  if p_table = 'sales_invoices' then
    select case when s.doc_type = 'invoice' then 'sales_invoice' end, s.total, s.company_id into doc_type, amount, company_id
      from public.sales_invoices s where s.id = p_id and not coalesce(s.is_opening, false) and s.pos_shift_id is null;
  elsif p_table = 'sales_orders' then
    select case s.kind when 'order' then 'sales_order' else 'quote' end, s.total, s.company_id into doc_type, amount, company_id from public.sales_orders s where s.id = p_id;
  elsif p_table = 'credit_notes' then
    select 'credit_note', c.total, c.company_id into doc_type, amount, company_id from public.credit_notes c where c.id = p_id;
  elsif p_table = 'payments' then
    select 'payment_out', p.amount, p.company_id into doc_type, amount, company_id from public.payments p where p.id = p_id and p.direction = 'out' and p.batch_id is null;
  elsif p_table = 'journal_entries' then
    select 'journal', (select coalesce(sum(l.debit), 0) from public.journal_lines l where l.entry_id = j.id), j.company_id into doc_type, amount, company_id
      from public.journal_entries j where j.id = p_id and j.source = 'manual';
  elsif p_table = 'purchase_orders' then
    select 'purchase_order', o.total, o.company_id into doc_type, amount, company_id from public.purchase_orders o where o.id = p_id;
  elsif p_table = 'purchase_bills' then
    select 'purchase_bill', b.total, b.company_id into doc_type, amount, company_id from public.purchase_bills b where b.id = p_id and not coalesce(b.is_opening, false);
  end if;
end $$;

-- the gate: a deferred check on every gated table
create or replace function public.appr_gate() returns trigger language plpgsql security definer set search_path = public as $$
declare d record; rq uuid;
begin
  if (select auth.uid()) is null then return null; end if;   -- system jobs
  if not exists(select 1 from public.appr_rules r where r.company_id = new.company_id and r.active) then return null; end if;   -- most companies: no rule, no cost
  -- an edit is checked only when it raises the amount (a status change or a lower amount needs no new approval)
  if tg_op = 'UPDATE' and coalesce((to_jsonb(new)->>tg_argv[0])::numeric, 0) <= coalesce((to_jsonb(old)->>tg_argv[0])::numeric, 0) then return null; end if;
  select * into d from public.appr_doc_of(tg_table_name, new.id);
  if d.doc_type is null then return null; end if;
  if not exists(select 1 from public.appr_rules r where r.company_id = d.company_id and r.doc_type = d.doc_type and r.active and d.amount > r.min_amount) then return null; end if;
  -- already approved for this document at this amount or more (an edit that does not raise it)
  if exists(select 1 from public.appr_requests q where q.company_id = d.company_id and q.doc_id = new.id and q.status = 'done' and q.amount + 0.01 >= d.amount) then return null; end if;
  rq := nullif(current_setting('waad.appr_req', true), '')::uuid;
  if rq is not null and exists(select 1 from public.appr_requests q where q.id = rq and q.company_id = d.company_id and q.doc_type = d.doc_type and q.status = 'approved' and q.amount + 0.01 >= d.amount) then
    update public.appr_requests set status = 'done', doc_id = new.id, done_at = now() where id = rq;
    return null;
  end if;
  raise exception 'WAAD_APPR' using detail = jsonb_build_object('type', d.doc_type, 'amount', d.amount)::text, hint = 'يحتاج هذا المستند اعتمادا قبل إصداره';
end $$;
do $$ declare t text[]; begin
  foreach t slice 1 in array array[['sales_invoices','total'],['sales_orders','total'],['credit_notes','total'],['payments','amount'],['purchase_orders','total'],['purchase_bills','total']] loop
    execute format('drop trigger if exists appr_gate on public.%I', t[1]);
    execute format('create constraint trigger appr_gate after insert or update of %I on public.%I deferrable initially deferred for each row execute function public.appr_gate(%L)', t[2], t[1], t[2]);
  end loop;
  -- a manual journal is checked when it is posted (its lines come in the same transaction)
  drop trigger if exists appr_gate on public.journal_entries;
  create constraint trigger appr_gate after insert on public.journal_entries deferrable initially deferred for each row execute function public.appr_gate('none');
end $$;

-- the calls a request may carry (each creates one gated document); $1 = company, $2 = the screen's arguments
create or replace function public.appr_call_sql(p_rpc text) returns text language sql immutable set search_path = public as $$
  select case p_rpc
    when 'sales_doc_save_wh' then 'select public.sales_doc_save_wh($1, $2->''p_doc'')::text'
    when 'record_payment' then 'select public.record_payment($1, $2->''p_doc'')::text'
    when 'record_payment_fx' then 'select public.record_payment_fx($1, $2->''p_doc'')::text'
    when 'post_credit_note_cc' then 'select public.post_credit_note_cc($1, $2->''p_doc'')::text'
    when 'post_manual_journal' then 'select public.post_manual_journal($1, ($2->>''p_date'')::date, $2->>''p_memo'', $2->''p_lines'')::text'
    when 'po_save_wh' then 'select public.po_save_wh($1, $2->''p_doc'')::text'
    when 'po_bill' then 'select public.po_bill($1, $2->''p_doc'')::text'
  end
$$;
create or replace function public.appr_type_ar(p text) returns text language sql immutable set search_path = public as $$
  select case p when 'sales_invoice' then 'فاتورة مبيعات' when 'sales_order' then 'أمر بيع' when 'quote' then 'عرض سعر' when 'credit_note' then 'إشعار دائن'
    when 'payment_out' then 'سند صرف' when 'journal' then 'قيد يومية يدوي' when 'purchase_order' then 'أمر شراء' when 'purchase_bill' then 'فاتورة مشتريات' else p end
$$;

-- send a document for approval: dry-run the call (rolled back) to learn its type and amount, then record the request
create or replace function public.appr_submit(p_company uuid, p_rpc text, p_args jsonb, p_title text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare q text := public.appr_call_sql(p_rpc); m text; det text; d jsonb; r public.appr_rules; id uuid; no text; dup public.appr_requests;
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if q is null then raise exception 'هذا المستند يتجاوز حد الاعتماد، أنشئه من شاشته المعتادة ليُرسل للاعتماد'; end if;
  begin
    execute q using p_company, p_args;
    set constraints all immediate;
    raise exception 'WAAD_PROBE_OK';
  exception when others then
    get stacked diagnostics m = message_text, det = pg_exception_detail;
  end;
  set constraints all deferred;
  if m = 'WAAD_PROBE_OK' then raise exception 'هذا المستند لا يحتاج اعتمادا، احفظه مباشرة'; end if;
  if m is distinct from 'WAAD_APPR' then raise exception '%', m; end if;
  d := det::jsonb;
  select * into r from public.appr_rules where company_id = p_company and doc_type = d->>'type' and active and (d->>'amount')::numeric > min_amount order by min_amount desc limit 1;
  -- the same document sent twice while waiting: return the open request
  select * into dup from public.appr_requests where company_id = p_company and maker = (select auth.uid()) and rpc = p_rpc and args = p_args and status in ('pending','approved') limit 1;
  if found then return jsonb_build_object('id', dup.id, 'no', dup.no, 'type', dup.doc_type, 'amount', dup.amount, 'again', true); end if;
  no := public.next_doc_no(p_company, 'AP');
  insert into public.appr_requests(company_id, no, doc_type, amount, title, rpc, args, maker, maker_name, steps)
  values (p_company, no, d->>'type', (d->>'amount')::numeric, nullif(btrim(coalesce(p_title, '')), ''), p_rpc, p_args, (select auth.uid()), public.signer_name(p_company), r.steps)
  returning appr_requests.id into id;
  return jsonb_build_object('id', id, 'no', no, 'type', d->>'type', 'amount', (d->>'amount')::numeric);
end $$;

-- may the signed-in user act on this request's current step?
create or replace function public.appr_can_act(p public.appr_requests) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare s jsonb := p.steps->p.step; me uuid := (select auth.uid());
begin
  if p.status <> 'pending' or s is null then return false; end if;
  if public.has_role(p.company_id, array['owner']) then return true; end if;
  if p.maker = me then return false; end if;
  if exists(select 1 from public.appr_actions a where a.request_id = p.id and a.actor = me) then return false; end if;
  return (s ? 'role' and public.has_role(p.company_id, array[s->>'role'])) or (s->>'user' = me::text);
end $$;

create or replace function public.appr_act(p_id uuid, p_ok boolean, p_note text default null) returns text
language plpgsql security definer set search_path = public as $$
declare p public.appr_requests;
begin
  select * into p from public.appr_requests where id = p_id for update;
  if not found then raise exception 'غير موجود'; end if;
  if p.status <> 'pending' then raise exception 'الطلب ليس بانتظار الاعتماد'; end if;
  if p.maker = (select auth.uid()) and not public.has_role(p.company_id, array['owner']) then raise exception 'لا تعتمد مستندا طلبته بنفسك'; end if;
  if not public.appr_can_act(p) then raise exception 'ليست خطوتك في هذا الاعتماد' using errcode = '42501'; end if;
  if not p_ok and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
  insert into public.appr_actions(request_id, company_id, step, actor, actor_name, ok, note)
  values (p.id, p.company_id, p.step, (select auth.uid()), public.signer_name(p.company_id), p_ok, nullif(btrim(coalesce(p_note, '')), ''));
  if not p_ok then update public.appr_requests set status = 'rejected', decided_at = now() where id = p.id; return 'rejected'; end if;
  if p.step + 1 >= jsonb_array_length(p.steps) then update public.appr_requests set status = 'approved', decided_at = now() where id = p.id; return 'approved'; end if;
  update public.appr_requests set step = p.step + 1 where id = p.id; return 'next';
end $$;

-- issue the approved document: run the same call with the request as its approval
create or replace function public.appr_execute(p_id uuid) returns text
language plpgsql security definer set search_path = public as $$
declare p public.appr_requests; res text;
begin
  select * into p from public.appr_requests where id = p_id for update;
  if not found then raise exception 'غير موجود'; end if;
  if not (p.maker = (select auth.uid()) or public.has_role(p.company_id, array['owner','admin'])) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p.status = 'done' then raise exception 'صدر المستند من قبل'; end if;
  if p.status <> 'approved' then raise exception 'لم يكتمل اعتماد الطلب'; end if;
  perform set_config('waad.appr_req', p.id::text, true);
  execute public.appr_call_sql(p.rpc) using p.company_id, p.args into res;
  set constraints all immediate;
  set constraints all deferred;
  perform set_config('waad.appr_req', '', true);
  if (select status from public.appr_requests where id = p.id) <> 'done' then raise exception 'تغيّر المستند عن المعتمد، أرسله للاعتماد من جديد'; end if;
  return res;
end $$;

create or replace function public.appr_cancel(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare p public.appr_requests;
begin
  select * into p from public.appr_requests where id = p_id for update;
  if not found or not (p.maker = (select auth.uid()) or public.has_role(p.company_id, array['owner','admin'])) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p.status not in ('pending','approved') then raise exception 'لا يمكن إلغاء هذا الطلب'; end if;
  update public.appr_requests set status = 'cancelled', decided_at = now() where id = p.id;
end $$;

-- what waits for me now
create or replace function public.appr_inbox(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'no', p.no, 'type', p.doc_type, 'amount', p.amount, 'title', p.title, 'maker', p.maker_name,
      'step', p.step + 1, 'steps', jsonb_array_length(p.steps), 'at', p.created_at) order by p.created_at)
    from public.appr_requests p where p.company_id = p_company and p.status = 'pending' and public.appr_can_act(p)), '[]');
end $$;

revoke all on function public.appr_submit(uuid, text, jsonb, text), public.appr_act(uuid, boolean, text), public.appr_execute(uuid), public.appr_cancel(uuid),
  public.appr_inbox(uuid), public.appr_type_ar(text) from public, anon;
grant execute on function public.appr_submit(uuid, text, jsonb, text), public.appr_act(uuid, boolean, text), public.appr_execute(uuid), public.appr_cancel(uuid),
  public.appr_inbox(uuid), public.appr_type_ar(text) to authenticated;
revoke all on function public.appr_gate(), public.appr_rules_guard(), public.appr_doc_of(text, uuid), public.appr_call_sql(text), public.appr_can_act(public.appr_requests)
  from public, anon, authenticated;
notify pgrst, 'reload schema';
