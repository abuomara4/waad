-- 0245: a company with no VAT number charges no VAT (owner's go-ahead 2026-12-12, from the full user test).
-- Source: ZATCA «Guideline for Tax Invoicing and Records under VAT Provisions», Version 3 (May 2026), section 4.1.3
-- «Persons Prohibited from Issuing Tax Invoices»: «any person who is not registered for VAT purposes in the Kingdom is prohibited
-- from issuing a tax invoice», and one who issues such a document or collects VAT is fined up to SAR 100,000 (VAT Law, Article 44).
-- Every sales document line (invoice from the form, the point of sale, an order or a delivery) goes through sales_invoice_lines,
-- so the rule sits there: a line with VAT for a company without a VAT number is refused, with the reason.
create or replace function public.sil_vat_registered() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if coalesce(new.vat_rate, 0) > 0 and exists(select 1 from public.sales_invoices i join public.companies c on c.id = i.company_id
                                              where i.id = new.invoice_id and nullif(btrim(coalesce(c.vat_no, '')), '') is null) then
    raise exception 'منشأتك غير مسجلة في ضريبة القيمة المضافة، فلا تُحصَّل الضريبة: اجعل نسبة الضريبة 0%% أو سجّل الرقم الضريبي في إعدادات المنشأة (دليل الفوترة الضريبية 4.1.3، المادة 44 من نظام ضريبة القيمة المضافة)';
  end if;
  return new;
end $$;
drop trigger if exists sil_vat_registered on public.sales_invoice_lines;
create trigger sil_vat_registered before insert on public.sales_invoice_lines for each row execute function public.sil_vat_registered();
revoke all on function public.sil_vat_registered() from public, anon, authenticated;
