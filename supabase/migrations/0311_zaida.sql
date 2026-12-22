-- 0311: «زائدة» clean-up, group C (owner's list 2026-12-22): parts of the system a company switches on or off, so the menu
-- does not show the point of sale, customer service or manufacturing to a company that does not use them.
--   uses_pos  «نستخدم نقطة البيع» (the till, its offers, gift cards and the restaurant screens)
--   uses_cs   «نستخدم خدمة العملاء» (tickets, field service, knowledge base, returns, complaints, satisfaction)
--   uses_mfg  «نصنّع منتجاتنا» (bills of materials, production orders, the production plan, work centres)
-- null = not chosen yet: the app follows the business activity chosen at sign-up (app/src/core.js usesOn). Only the menu reads
-- them: every page still opens by its address, and no data is touched. Set by the owner or an admin (companies_update, 0001).
alter table public.companies add column if not exists uses_pos boolean;
alter table public.companies add column if not exists uses_cs boolean;
alter table public.companies add column if not exists uses_mfg boolean;
comment on column public.companies.uses_pos is 'menu: the company uses the point of sale (null = by business activity)';
comment on column public.companies.uses_cs is 'menu: the company uses customer service (null = by business activity)';
comment on column public.companies.uses_mfg is 'menu: the company manufactures its products (null = by business activity)';
