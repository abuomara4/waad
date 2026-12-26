-- 0364 — the second review of 0359-0362 (findings R2, R3, R6)
--   R2 a locked manager, or a person with two-step verification who gave only the password, still read what is tied to him by name rather than by a
--      role: board papers through my_gov_bodies(), and rows that carry his user id. Roles, permissions and the employee file were closed already.
--   R3 saving a note on a repair recalculated its statutory warranty with today's settings
--   R6 the approval of a paid repair asked the customer's file, while the warranty and the rescission trust what the shop's buyer said he is

create or replace function public.c64_patch(p_fn text, p_from text, p_to text, p_n int default 1) returns void language plpgsql set search_path = public as $$
declare d text; o oid; n int;
begin
  select p.oid into strict o from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = p_fn;
  d := pg_get_functiondef(o);
  if position(p_to in d) > 0 then return; end if;   -- already patched
  n := (length(d) - length(replace(d, p_from, ''))) / length(p_from);
  if n <> p_n then raise exception 'c64_patch: % has the text % times (expected %)', p_fn, n, p_n; end if;
  execute replace(d, p_from, p_to);
end $$;
revoke all on function public.c64_patch(text, text, text, int) from public, anon, authenticated;

-- ======================================================================================================================
-- R2. what is tied to the person himself
-- ======================================================================================================================
-- the companies a lock closes to the caller now. For the policies below: asked once per statement, as a set (0219)
create or replace function public.shut_cos() returns setof uuid language sql stable security definer set search_path = public as $$
  select m.company_id from public.members m where m.user_id = (select auth.uid()) and public.lock_on(m.company_id) $$;
revoke all on function public.shut_cos() from public, anon; grant execute on function public.shut_cos() to authenticated;

-- the sets the policies read, and the functions a person calls about his own things
select public.c64_patch('my_gov_bodies', 'and public.tier_ok(m.company_id, ''riyada'')', 'and public.aal_ok_in(m.company_id) and public.tier_ok(m.company_id, ''riyada'')');
select public.c64_patch('my_ann_ids', 'and public.member_live(m.employee_id, m.role)', 'and public.aal_ok_in(m.company_id) and public.member_live(m.employee_id, m.role)');
select public.c64_patch('my_room_private', 'and public.member_live(m.employee_id, m.role)', 'and public.aal_ok_in(m.company_id) and public.member_live(m.employee_id, m.role)');
select public.c64_patch('my_firm_request_ids', 'where u.user_id = (select auth.uid()) and u.active', 'where public.aal_ok() and u.user_id = (select auth.uid()) and u.active');   -- an outside law firm: no company of his own to lock
select public.c64_patch('my_group_ids', 'where g.owner = (select auth.uid())', 'where g.owner = (select auth.uid()) and public.aal_ok()');   -- an owner is never locked
select public.c64_patch('my_group', 'from public.company_groups g where g.owner = auth.uid()', 'from public.company_groups g where g.owner = auth.uid() and public.aal_ok()');
select public.c64_patch('group_rename', 'where id = p_group and owner = auth.uid()', 'where id = p_group and owner = auth.uid() and public.aal_ok()');
select public.c64_patch('group_company_create', 'if auth.uid() is null or not exists', 'if auth.uid() is null or not coalesce(public.aal_ok(), false) or not exists');
select public.c64_patch('my_manager', 'where me.company_id = p_company', 'where public.aal_ok_in(p_company) and me.company_id = p_company');
select public.c64_patch('phish_mine', 'where t.user_id = (select auth.uid())', 'where public.aal_ok_in(p_company) and t.user_id = (select auth.uid())');
select public.c64_patch('phish_act', 'and user_id = (select auth.uid());', 'and user_id = (select auth.uid()) and public.aal_ok_in(company_id);');
select public.c64_patch('gov_disclose', 'and user_id = (select auth.uid()))', 'and user_id = (select auth.uid()) and public.aal_ok_in(company_id))');
select public.c64_patch('corr_ref_answer', 'if not found or r.to_user is distinct from me or', 'if not found or r.to_user is distinct from me or not coalesce(public.aal_ok_in(r.company_id), false) or');
select public.c64_patch('it_page_ack', 'and user_id = (select auth.uid()) and', 'and user_id = (select auth.uid()) and public.aal_ok_in(company_id) and');
select public.c64_patch('it_ticket_rate', 'if not found or t.requester is distinct from (select auth.uid()) then', 'if not found or t.requester is distinct from (select auth.uid()) or not coalesce(public.aal_ok_in(t.company_id), false) then');
select public.c64_patch('it_ticket_reopen', 'if not found or t.requester is distinct from (select auth.uid()) then', 'if not found or t.requester is distinct from (select auth.uid()) or not coalesce(public.aal_ok_in(t.company_id), false) then');
select public.c64_patch('chat_leave', 'where id = p_channel and kind = ''group''', 'where id = p_channel and public.aal_ok_in(company_id) and kind = ''group''');

-- decisions and steps open to the person named on the row, beside a role that was checked already
select public.c64_patch('appr_acts_for', 'if p.status <> ''pending'' or p.steps->p.step is null then return null; end if;', 'if p.status <> ''pending'' or p.steps->p.step is null or not coalesce(public.aal_ok_in(p.company_id), false) then return null; end if;');   -- an approver named in the rule, or covering for one
select public.c64_patch('can_act', 'if me is null or coalesce(', 'if me is null or not coalesce(public.aal_ok_in(r.company_id), false) or coalesce(');   -- the delegate himself: the check below runs as the one who delegated
select public.c64_patch('it_request_decide', '(t.approver_user = (select auth.uid()) or', '((t.approver_user = (select auth.uid()) and public.aal_ok_in(t.company_id)) or');
select public.c64_patch('it_review_decide', '(i.reviewer_user = (select auth.uid()) or', '((i.reviewer_user = (select auth.uid()) and public.aal_ok_in(i.company_id)) or');
select public.c64_patch('it_ticket_note', 'or t.requester = (select auth.uid()))', 'or (t.requester = (select auth.uid()) and public.aal_ok_in(t.company_id)))');
select public.c64_patch('it_ticket_update', 'not (t.requester = (select auth.uid()) and', 'not (t.requester = (select auth.uid()) and public.aal_ok_in(t.company_id) and');
select public.c64_patch('legal_request_answer', 'not (r.requester = (select auth.uid()) and', 'not (r.requester = (select auth.uid()) and public.aal_ok_in(r.company_id) and');
select public.c64_patch('gov_member_record', 'coalesce(g.user_id = (select auth.uid()), false)', 'coalesce(g.user_id = (select auth.uid()) and public.aal_ok_in(g.company_id), false)');
select public.c64_patch('csa_file', 'or i.owner_user = (select auth.uid()))', 'or (i.owner_user = (select auth.uid()) and public.aal_ok_in(i.company_id)))');
select public.c64_patch('doc_share_revoke', '(created_by = (select auth.uid()) or', '((created_by = (select auth.uid()) and public.aal_ok_in(company_id)) or');
select public.c64_patch('delegation_end', '(g.from_user = auth.uid() or', '((g.from_user = auth.uid() and public.aal_ok_in(g.company_id)) or');
select public.c64_patch('mpass_cancel', '(m.requested_by = (select auth.uid()) or', '((m.requested_by = (select auth.uid()) and public.aal_ok_in(m.company_id)) or');
select public.c64_patch('room_cancel', 'or b.created_by = (select auth.uid()))', 'or (b.created_by = (select auth.uid()) and public.aal_ok_in(b.company_id)))');
select public.c64_patch('room_cancel_x', 'or b.created_by = (select auth.uid()))', 'or (b.created_by = (select auth.uid()) and public.aal_ok_in(b.company_id)))');
select public.c64_patch('visitor_move', 'coalesce(x.created_by = (select auth.uid()), false)', 'coalesce(x.created_by = (select auth.uid()) and public.aal_ok_in(x.company_id), false)');
select public.c64_patch('appt_step', 'coalesce(a.requested_by = (select auth.uid()), false)', 'coalesce(a.requested_by = (select auth.uid()) and public.aal_ok_in(a.company_id), false)');
select public.c64_patch('mtg_void', 'coalesce(x.created_by = (select auth.uid()), false)', 'coalesce(x.created_by = (select auth.uid()) and public.aal_ok_in(x.company_id), false)');
select public.c64_patch('mtg_action_step', 'coalesce(x.created_by = (select auth.uid()), false)', 'coalesce(x.created_by = (select auth.uid()) and public.aal_ok_in(x.company_id), false)');
select public.c64_patch('supply_req_decide', 'if r.requester <> (select auth.uid()) then', 'if r.requester <> (select auth.uid()) or not coalesce(public.aal_ok_in(r.company_id), false) then');
select public.c64_patch('cancel_request', 'if r.created_by is distinct from (select auth.uid()) then', 'if r.created_by is distinct from (select auth.uid()) or not coalesce(public.aal_ok_in(r.company_id), false) then');   -- a transfer his manager asked for
select public.c64_patch('req_owner_ok', 'then r.created_by = (select auth.uid()) else', 'then r.created_by = (select auth.uid()) and public.aal_ok_in(r.company_id) else');

-- the jobs that write the phone and e-mail notices ask the same functions with no sign-in at all: judge the person as when signed in, as
-- appr_push_due does (0303). Without it whoever turned two-step verification on would no longer hear of announcements and approvals
select public.c64_patch('push_due', 'perform set_config(''request.jwt.claim.sub'', u.user_id::text, true);', 'perform set_config(''request.jwt.claim.sub'', u.user_id::text, true); perform set_config(''request.jwt.claims'', ''{"aal":"aal2"}'', true);');
select public.c64_patch('push_due', 'perform set_config(''request.jwt.claim.sub'', '''', true);', 'perform set_config(''request.jwt.claim.sub'', '''', true); perform set_config(''request.jwt.claims'', '''', true);');
select public.c64_patch('approval_reminders_due', 'perform set_config(''request.jwt.claim.sub'', u.user_id::text, true);', 'perform set_config(''request.jwt.claim.sub'', u.user_id::text, true); perform set_config(''request.jwt.claims'', ''{"aal":"aal2"}'', true);');
select public.c64_patch('approval_reminders_due', 'perform set_config(''request.jwt.claim.sub'', '''', true);', 'perform set_config(''request.jwt.claim.sub'', '''', true); perform set_config(''request.jwt.claims'', '''', true);');
select public.c64_patch('c21_push_due', 'perform set_config(''request.jwt.claim.sub'', u.user_id::text, true);', 'perform set_config(''request.jwt.claim.sub'', u.user_id::text, true); perform set_config(''request.jwt.claims'', ''{"aal":"aal2"}'', true);');
select public.c64_patch('c21_push_due', 'perform set_config(''request.jwt.claim.sub'', '''', true);', 'perform set_config(''request.jwt.claim.sub'', '''', true); perform set_config(''request.jwt.claims'', '''', true);');

-- tables whose policies name the caller himself (auth.uid()): one restrictive policy each, the person first (second factor, domain, address), then
-- the companies locked to him. Left open on purpose, nothing of a company's business in them: members (which companies he is in), nav_prefs,
-- notif_settings, user_langs, terms_acceptance (his own choices, needed before the screens open)
do $$
declare t text;
begin
  for t in select distinct p.tablename from pg_policies p where p.schemaname = 'public' and p.policyname <> 'person_open'
      and (coalesce(p.qual, '') || coalesce(p.with_check, '') ~ 'auth\.uid\(\)' or p.tablename = 'legal_templates')   -- approved templates: any member, through tier_cos()
      and p.tablename not in ('members', 'nav_prefs', 'notif_settings', 'user_langs', 'terms_acceptance')
      and exists(select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = p.tablename and c.column_name = 'company_id') loop
    execute format('drop policy if exists person_open on public.%I', t);
    execute format('create policy person_open on public.%I as restrictive for all to authenticated using (company_id is null or ((select public.aal_ok()) and company_id not in (select public.shut_cos())))
      with check (company_id is null or ((select public.aal_ok()) and company_id not in (select public.shut_cos())))', t);
  end loop;
  -- no company on the row: the person's own check (what a lock closes there is closed by the channel or the survey itself)
  foreach t in array array['company_groups', 'group_readers', 'chat_reads', 'survey_takers'] loop
    execute format('drop policy if exists person_open on public.%I', t);
    execute format('create policy person_open on public.%I as restrictive for all to authenticated using ((select public.aal_ok())) with check ((select public.aal_ok()))', t);
  end loop;
end $$;
select public.fp_rebuild();   -- board_packs_fp reads with its owner's rights: it copies the policies of its table (0358)

-- ======================================================================================================================
-- R3 and R6. repairs
-- ======================================================================================================================
-- the end of the statutory warranty is worked out when the order is opened and again only when the customer, the item, the sale or the delivery
-- changes; misuse and the day he noticed change whether the repair is free, not how long the warranty runs
create or replace function public.cs_rma_cp_trg() returns trigger language plpgsql security definer set search_path = public as $$
declare tk public.service_tickets; si public.sales_invoices;
begin
  if tg_op = 'INSERT' and new.ticket_id is not null then
    select * into tk from public.service_tickets where id = new.ticket_id;
    if new.sale_invoice_id is null and tk.item_id is not distinct from new.item_id then new.sale_invoice_id := tk.invoice_id; end if;
    new.known_on := coalesce(new.known_on, (tk.created_at at time zone 'Asia/Riyadh')::date);
  end if;
  if tg_op = 'INSERT' or (new.party_id, new.item_id, new.sale_invoice_id, new.sold_on, new.delivered_on) is distinct from (old.party_id, old.item_id, old.sale_invoice_id, old.sold_on, old.delivered_on) then
    if new.sale_invoice_id is not null then
      select * into si from public.sales_invoices where id = new.sale_invoice_id and company_id = new.company_id;
      new.sold_on := public.sale_day(si.id); if tg_op = 'INSERT' then new.delivered_on := public.sale_delivered_on(si.id); end if;
    end if;
    new.statutory_until := public.stat_warranty(new.company_id, new.party_id is not null and public.sale_consumer(si.order_id, new.party_id), new.item_id, new.sold_on, new.delivered_on);
  end if;
  -- free by law: marked so; no longer free (misuse, told too late, other dates): the mark stays only where the company's own warranty covers it
  if public.cs_rma_free(new) then new.in_warranty := true;
  elsif tg_op = 'UPDATE' and public.cs_rma_free(old) then new.in_warranty := public.cs_rma_own(new); end if;
  if tg_op = 'UPDATE' and new.status in ('in_repair', 'repaired') and old.status not in ('in_repair', 'repaired') and new.kind <> 'inspect' and not new.in_warranty then
    if public.cs_rma_needs_ok(new) and not exists(select 1 from public.cs_rma_quotes q where q.rma_id = new.id and q.status = 'approved') then
      raise exception 'أبلغ العميل بأعمال الإصلاح ومدتها وتكلفتها وسجّل موافقته الصريحة قبل البدء (المادة 10 من نظام حماية المستهلك)'; end if;
  end if;
  return new;
end $$;
drop trigger if exists cs_rma_cp on public.cs_rma;
create trigger cs_rma_cp before insert or update of status, party_id, item_id, sale_invoice_id, sold_on, delivered_on, known_on, misuse on public.cs_rma for each row execute function public.cs_rma_cp_trg();

-- the customer of a repair is a consumer when he said so in the shop that sold him the unit, else by his file
create or replace function public.cs_rma_buyer(r public.cs_rma) returns boolean language sql stable security definer set search_path = public as $$
  select r.party_id is not null and public.sale_consumer((select i.order_id from public.sales_invoices i where i.id = r.sale_invoice_id), r.party_id) $$;
revoke all on function public.cs_rma_buyer(public.cs_rma) from public, anon, authenticated;
select public.c64_patch('cs_rma_needs_ok', 'r.party_id is not null and public.cp_consumer(r.party_id)', 'public.cs_rma_buyer(r)');
select public.c64_patch('cs_rma_consumer', 'r.party_id is not null and public.cp_consumer(r.party_id)', 'public.cs_rma_buyer(r)');

-- after the independent review: the approval lists ask for the lock only once the person is named (they ran it on every row), and the
-- step of the HR manager named in the settings asks what every other step asks: that he is let into this company now (the lock, the
-- second factor, and that he is still a member)
do $$ declare d text; begin
 d := pg_get_functiondef('public.can_act'::regproc);
 d := replace(d, 'if me is null or not coalesce(public.aal_ok_in(r.company_id), false) or coalesce(', 'if me is null or coalesce(');
 d := replace(d, 'between g.from_date and g.to_date loop
    begin', 'between g.from_date and g.to_date loop
    if not coalesce(public.aal_ok_in(r.company_id), false) then return false; end if;
    begin');
 if position('aal_ok_in' in d)=0 then raise 'no'; end if; execute d;
 d := pg_get_functiondef('public.appr_acts_for'::regproc);
 d := replace(d, ' or not coalesce(public.aal_ok_in(p.company_id), false) then return null; end if;', ' then return null; end if;');
 d := replace(d, 'if p.maker = me then return null; end if;', 'if p.maker = me or not coalesce(public.aal_ok_in(p.company_id), false) then return null; end if;');
 if position('aal_ok_in' in d)=0 then raise 'no2'; end if; execute d;
end $$;
do $$ declare d text; begin
 d := pg_get_functiondef('public.appr_acts_for'::regproc);
 d := replace(d, 'if p.maker = me or not coalesce(public.aal_ok_in(p.company_id), false) then return null; end if;', 'if p.maker = me then return null; end if;');
 d := replace(d, 'if (s->''users'') ? me::text then return me::text; end if;', 'if (s->''users'') ? me::text then return case when public.aal_ok_in(p.company_id) then me::text end; end if;');
 d := replace(d, 'coalesce(dl.to_date, td) loop
', 'coalesce(dl.to_date, td) loop
    if not coalesce(public.aal_ok_in(p.company_id), false) then return null; end if;
');
 if (length(d)-length(replace(d,'aal_ok_in','')))/9 <> 2 then raise 'no'; end if; execute d;
 d := pg_get_functiondef('public.can_act_self'::regproc);
 if position('public.is_member(r.company_id)' in split_part(split_part(d, 'when ''h''', 2), 'when ''f''', 1)) = 0 then
   d := replace(d, 'c.hr_manager = auth.uid())', 'c.hr_manager = auth.uid()) and public.is_member(r.company_id)'); end if;
 if position('auth.uid()) and public.is_member(r.company_id)
' in d)=0 then raise 'no3'; end if; execute d;
end $$;

drop function public.c64_patch(text, text, text, int);
notify pgrst, 'reload schema';
