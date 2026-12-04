-- 0204 — «تحليل الصفقات الخاسرة» (lost deals analysis, 2026-12-04, owner's Excel-templates list): a lost opportunity keeps its
-- free-text reason and now also a category, so the losses can be counted and valued by reason. Old lost rows have no category
-- and show as «غير مصنفة» until someone picks one. The category is cleared whenever the opportunity is reopened, like the reason.
alter table public.crm_leads add column if not exists lost_cat text
  check (lost_cat is null or lost_cat in ('price','competitor','budget','timing','no_response','needs','relationship','other'));

-- runs after crm_leads_guard (triggers fire in name order), which already clears lost_reason outside 'lost'
create or replace function public.crm_lead_lost_cat() returns trigger
language plpgsql set search_path = public as $$
begin
  if new.stage <> 'lost' then new.lost_cat := null; end if;
  return new;
end $$;
revoke all on function public.crm_lead_lost_cat() from public, anon, authenticated;
drop trigger if exists crm_leads_lostcat on public.crm_leads;
create trigger crm_leads_lostcat before insert or update on public.crm_leads for each row execute function public.crm_lead_lost_cat();

-- the forms library gains a seventh section «الحوكمة والامتثال» (owner's decision 2026-12-04): personal data register and
-- requests log, cybersecurity checklist, business continuity plan. A company's own templates may be filed under it too.
alter table public.form_templates drop constraint if exists form_templates_dept_check;
alter table public.form_templates add constraint form_templates_dept_check check (dept in ('hr','finance','sales','purch','stock','proj','gov'));
