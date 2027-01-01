# Sub-processor assessments · تقييم المزوّدين

> Version 1 · 6 December 2026 · NCA CCC-2:2024 4-1-P-1-4 (third-party risk). Review every 12 months, when a provider or plan
> changes, and when storage moves inside the Kingdom. Every certification below is quoted from the provider's own page on
> the date above; a certification belongs to the provider, and Waad's free plans do not always give access to the report.

| Provider | What Waad uses | Company data there | Region | Certifications (provider's own page) | DPA | Report access on Waad's plan |
|---|---|---|---|---|---|---|
| Supabase | Database, sign-in, file storage | All company data | Tokyo, Japan (AWS) | SOC 2 Type II and ISO 27001 — [supabase.com/security](https://supabase.com/security) | [supabase.com/legal/dpa](https://supabase.com/legal/dpa) | SOC 2 report and ISO certificate only on Team/Enterprise plans ([docs](https://supabase.com/docs/guides/security/soc-2-compliance)) — not on the free plan |
| GitHub | Hosting the system's static files (Pages), Actions, encrypted backups as artifacts | Encrypted backups and encrypted scan reports only; no readable company data | United States | ISO/IEC 27001:2022, SOC 3, CSA CAIQ — [compliance reports](https://docs.github.com/en/organizations/keeping-your-organization-secure/managing-security-settings-for-your-organization/accessing-compliance-reports-for-your-organization) | Not on the pages read | Reports are downloaded from an organization's settings; the repository is on a personal account |
| Google | «Sign in with Google» for users who choose it; the team's alert e-mail | Sign-in: the user's own Google identity. E-mail: names of companies and notices, no records | Global | ISO 27001, SOC 2 and SOC 3 for audited services — [Cloud Data Processing Addendum §7.4](https://cloud.google.com/terms/data-processing-addendum) | Same addendum (covers Workspace and Cloud Identity) | The team's alert mailbox is a consumer Gmail account, which that addendum does not cover. Move alerts to a Workspace mailbox with the own domain |
| Cloudflare | Hosting the public website (Pages) and its visit statistics (Web Analytics) | None (public website only) | Global | SOC 2 Type II with Pages and Web Analytics in scope — [SOC 2](https://www.cloudflare.com/trust-hub/compliance-resources/soc-2/); ISO 27001, ISO 27701, ISO 27018, PCI DSS listed on [GDPR page](https://www.cloudflare.com/trust-hub/gdpr/) | [cloudflare-customer-dpa](https://www.cloudflare.com/cloudflare-customer-dpa/) | SOC 2 report from the dashboard after an NDA |

## Risks and what we do

| Risk | Provider | Treatment |
|---|---|---|
| All company data sits with one provider, outside the Kingdom | Supabase | Daily encrypted backup on GitHub (another provider) and a monthly restore test; the move inside the Kingdom with the own domain (owner's decision) |
| The free plan has no SLA and no access to the SOC 2 report | Supabase | Moving to a paid plan with the own domain (owner's decision); until then no availability percentage is promised |
| A leaked repository secret | GitHub | Secrets only in GitHub's encrypted secrets; public logs print counts only; rotation steps in `the incident plan kept by the owner` |
| The alert mailbox is a personal account | Google | The owner confirms two-step verification is on for it; move to a company mailbox with the own domain |
| Visitor statistics on the public site | Cloudflare | Cookie-free Web Analytics; no company data on the public site |

## Review log

| Date | By | Change |
|---|---|---|
| 2026-12-06 | Waad | First assessment |
