# الربط المباشر مع سلة وزد (0361)

الكود جاهز ومطفأ: ما لم تُدخل مفاتيح المنصة في Supabase تقول الشاشة «الربط المباشر غير متاح بعد» ولا يُطلب من أي منصة شيء. هذه خطواتك أنت، لأن الحساب والمفاتيح باسمك. **لا ترسل أي مفتاح في محادثة، ولا تضعه في GitHub.**

العنوان المستخدم أدناه (من `config/site.json`): `https://egfygyfmwqxshvwbevdd.supabase.co/functions/v1/stores`

## أولا: مفتاح التشفير (مرة واحدة للمنصتين)
1. Supabase ثم Edge Functions ثم Secrets.
2. أضف سرا باسم `STORE_TOKEN_KEY` وقيمته كلمة عشوائية من 40 حرفا فأكثر من مدير كلمات المرور عندك، واحفظ نسخة منها هناك.
3. لا تغيّره بعد ذلك: تغييره يفصل كل المتاجر المربوطة وتحتاج إعادة ربطها.

## ثانيا: سلة
1. سجّل في بوابة شركاء سلة `https://salla.partners` ووثّق هويتك (حساب الشريك غير حساب التاجر).
2. «تطبيقاتي» ثم أنشئ تطبيقا **عاما** من نوع «تطبيق عام». التطبيق الخاص لمتجر بعينه فقط. المطلوب: أيقونة 250×250، اسم عربي وإنجليزي، وصف، موقع، وبريد دعم.
3. الصلاحيات (App Scope): الطلبات **قراءة**، والمنتجات **قراءة وكتابة** (الكتابة لإرسال الكميات والأسعار). ومعها `offline_access` إن ظهرت.
4. نمط الربط (OAuth): «النمط السهل» Easy Mode، وهو المسموح وحده للتطبيقات المنشورة.
5. الإشعارات (Webhooks): العنوان `https://egfygyfmwqxshvwbevdd.supabase.co/functions/v1/stores/hook/salla` والحماية بالتوقيع (Signature). فعّل أحداث التطبيق (التفويض، الإعدادات، الحذف) وأحداث الطلبات: created، updated، status.updated، cancelled، refunded، deleted، products.updated، payment.updated، coupon.updated، total.price.updated.
6. إعدادات التطبيق (App Settings): أضف حقل نص واحدا معرّفه `waad_code` وعنوانه «رمز الربط من وعد». يلصق التاجر فيه الرمز الذي تعرضه شاشة «ربط المتاجر»، وبه يُعرف أي منشأة تخص المتجر.
7. الصق بنفسك في أسرار Supabase: `SALLA_CLIENT_ID` و`SALLA_CLIENT_SECRET` و`SALLA_WEBHOOK_SECRET` و`SALLA_APP_ID` (رقم التطبيق).
8. جرّب على متجر تجريبي من «App Testing»، ثم اطلب النشر. تراجع سلة التطبيق وصلاحياته ووثائق الخصوصية.

(للتجربة فقط قبل النشر يوجد نمط ثان: `SALLA_OAUTH_MODE=custom` وعنوان العودة `…/functions/v1/stores/callback/salla`. احذف السر قبل النشر.)

## ثالثا: زد
1. سجّل في `https://partners.zid.sa`.
2. التطبيقات ثم إنشاء تطبيق **عام** (التطبيق الخاص لمتجر واحد ولا يخدم عملاءك).
3. عنوان التحويل (Redirection URL): `https://egfygyfmwqxshvwbevdd.supabase.co/functions/v1/stores/start/zid`
4. عنوان العودة (Callback URL)، ويجب أن يطابق حرفيا: `https://egfygyfmwqxshvwbevdd.supabase.co/functions/v1/stores/callback/zid`
5. الصلاحيات: بيانات المتجر (قراءة)، الطلبات (قراءة)، المنتجات (قراءة وكتابة)، مخزون المنتجات (قراءة وكتابة)، المواقع Inventory (قراءة)، الإشعارات Webhooks (قراءة وكتابة). ولكل صلاحية تكتب سببها.
6. تبويب Webhooks: مجموعة عنوانها `https://egfygyfmwqxshvwbevdd.supabase.co/functions/v1/stores/app/zid` وحدثها `app.market.application.uninstall`، وأضف لها ترويسة (Header) اسمها `X-Waad-App-Secret` وقيمتها كلمة عشوائية طويلة. هذه الأحداث لا توقّعها زد، فالترويسة هي الدليل.
7. الصق بنفسك في أسرار Supabase: `ZID_CLIENT_ID` و`ZID_CLIENT_SECRET` و`ZID_APP_EVENT_SECRET` (قيمة الترويسة نفسها).
8. جرّب على متجر تطوير (Development Store)، ثم قدّم للنشر. تطلب زد: السجل التجاري للشركة (أو الهوية للفرد)، حسابا بنكيا حتى للتطبيق المجاني، اتفاقية شراكة موقعة، وباقة واحدة على الأقل.

## التكلفة المذكورة رسميا
- زد: الانضمام مجاني، وتأخذ نسبة من إيراد التطبيق إذا بعته من متجر تطبيقاتها ([صفحة المطورين](https://zid.sa/en/partners/developers/)).
- سلة: لم نجد صفحة رسمية تذكر رسما لحساب الشريك؛ اسألهم قبل التسجيل.
- متجر العميل في زد: التطبيق الخاص يحتاج باقة فيها API؛ راجع إن كان التطبيق العام كذلك.

## قبل أول عميل: ما لا يُعرف إلا بمتجر تجريبي حقيقي
- هل سعر البند في سلة للحبة أم للسطر، وهل خصم التوصيل ضمن الخصومات (الطلب يُحجز للمراجعة إن لم تطابق الأرقام).
- هل السعر المرسل شامل الضريبة في كل منصة: جرّب صنفا واحدا، ثم اضبط «أسعار المتجر شاملة الضريبة».
- أدلة زد تذكر `api.zid.sa`، وصفحات نقاط الاتصال تذكر نطاقا آخر (`zidpay.org`). الكود يستخدم الأول فقط ولا يرسل مفتاحا لغيره.
- صيغة تاريخ البحث في طلبات زد، وحقل انتهاء المفتاح في سلة، وشكل الطلب المسترد جزئيا.

---

## How it works (for the next session)
- Edge Function `supabase/functions/stores` (thin) → `_shared/stores_core.ts` (all routes, dependencies passed in) and `_shared/stores.ts` (pure: signatures, AES-GCM sealing, order → Waad shape). Tests: `stores_test.ts`, `stores_core_test.ts`, against `stores_mock.ts` (invented Salla and Zid; also the server of the browser tests).
- Keys: sealed with `STORE_TOKEN_KEY` before they reach `store_link_secrets` (no grants; not in exports, audit or, in clear, in a backup). Renewal: `sl_refresh_begin` gives one holder for one version (Salla closes the store's access when a refresh token is used twice); Zid every 300 days.
- Linking: Zid (and Salla custom mode) = state of 10 minutes used once → server-side exchange → keys wait for the same signed-in user (`store_link_confirm`), so a link opened in another person's browser never completes. Salla easy mode = signed `app.store.authorize` + a one-time code typed in the store's app settings (`sl_install_claim`).
- A webhook is believed only with its signature, recorded once per body (`store_events`, no content), answered, then the order is READ AGAIN from the store. `.github/scripts/store_links.py` (notify.yml, 10 minutes) handles what was missed. The catch-up ends only at an order last changed before the watermark (Salla's list gives no change time, so the page's last order is asked for it), keeps its place when a run is cut (`sl_progress`) and moves the watermark only after a whole pass. OPEN until a real store: that Salla's `sort_by=updated_at-desc` sorts as named.
- Orders: `store_orders` → `shop_orders` (accepted from either screen) → `store_order_accept` → sales order with the store's own net and VAT. Held when: unknown item, parts ≠ total by a halala, VAT more than a halala from 15%, other currency, no phone or name, a partial refund. After acceptance nothing is reversed alone: `attention`.
- The company's price and discount rules (0323, 0341) still apply to these sales orders: a store discount above the company's limit waits for the manager before delivery or invoice.
- Invoices: `store_links.invoice_by` empty or `platform` → trigger `sl_invoice_guard` refuses a Waad invoice; `waad` allows it, `auto_invoice` posts it at acceptance. A disconnected store's card still asks it (`store_link_invoicer`), and linking the same store again moves its orders and matched items to the new link. With `platform` the book stock goes down only when the store's option `issue_stock` is on (next line); without it the delivery note still counts in what is offered.
- Goods out of the books when the platform invoices (0365, off by default, `store_links.issue_stock`): each delivery note posts its pieces from 1300 to 5100 at the item's own cost (`store_issues` / `sl_issue`, called by `delivery_post`; period and module locks refuse the delivery whole). `delivery_void` brings back what is still out, `store_issue_return` part of it, both at the cost they left with; a part the driver brought back (`dn_partial`) returns the same way (`sl_issue_partial`) and is still to deliver. Once per note; an order with any Waad invoice is left alone, and `sl_invoice_guard` refuses a Waad invoice while a note is out. `sales_order_lines.issued` keeps `delivered_uninvoiced(_wh)` and `stock_reserved` from counting them twice; an order whose goods all left is closed. A delivery from before the option: `store_issue_late`, on a day the screen asks for (its own, or today when that month is closed; `sl_late_from` = the first open day). While the vehicle is out (`dstatus = 'out'`) `store_issue_return` is refused: the driver's round says what came back, less what had returned before it left. `delivery_void` and `dn_partial` lock the order before its lines, as `delivery_post` does. A store linked again keeps `issue_stock`.
- Revenue of those orders stays the company's own journal entry from the platform's report: `#/storebooks` (permission `je`, no branch limit) lists the handed over orders without one, `store_books_cover` names the entry on them and says the difference in net; a reversed entry puts its orders back on the list. No accounting or tax rule is stated: the accountant decides.
- Out: per item, off by default, free quantity in the channel's warehouse, less goods delivered without a Waad invoice, less what the linked stores sold and is not handed over (`sl_sold`: held, unpaid, ready and accepted orders), less the safety quantity; the channel's price. Salla option prices are not sent (its page contradicts itself).

## Sources (read 2026-12-26)
### Salla
- App types: public (App Store) or private; app keys, webhook URL + webhook secret, events, scope, settings form are all on the app's page in the partners portal; testing on a demo store there. https://docs.salla.dev/partner-apis/create-app.md
- Authorisation: Easy Mode (token arrives in the webhook app.store.authorize) is «the only way allowed for published apps»; Custom Mode (callback URL) is for testing. Authorise https://accounts.salla.sa/oauth2/auth, token and refresh https://accounts.salla.sa/oauth2/token, install https://s.salla.sa/apps/install/{app-id}, API https://api.salla.dev/admin/v2. Access token 14 days; refresh token 1 month, SINGLE USE: a second (or parallel) use revokes everything and the merchant must reinstall; the page asks for a lock. offline_access is needed for a refresh token. https://docs.salla.dev/authorization.md
- app.store.authorize data: access_token, expires, refresh_token, scope, token_type. Envelope: event, merchant, created_at, data. app.settings.updated carries data.settings (the app's own form). app.uninstalled exists. https://docs.salla.dev/partner-apis/app-events.md . OPEN: unit of `expires` (sample 1634819484 looks like a unix time, the authorisation page shows 1209599 seconds): the code accepts both.
- Webhook proof: X-Salla-Security-Strategy: Signature, X-Salla-Signature = hex HMAC-SHA256 of the body with the webhook secret. About 30 s to answer, 3 tries about 5 minutes apart. No delivery id. https://docs.salla.dev/webhooks.md
- Order events: order.created, .updated, .status.updated, .cancelled, .refunded, .deleted, .products.updated, .payment.updated, .coupon.updated, .total.price.updated ... (same page)
- Orders: GET /orders (from_date, to_date yyyy-mm-dd, page in sequence, sort_by=updated_at-desc) https://docs.salla.dev/orders/list.md ; GET /orders/{id}?format=light: reference_id, status.slug, payment_method, amounts{sub_total, shipping_cost, cash_on_delivery, tax, discounts[], total}, customer https://docs.salla.dev/orders/details.md ; GET /orders/items?order_id= : sku, quantity, amounts{price_without_tax, total_discount, tax{percent, amount}, total} https://docs.salla.dev/order-items/list.md . Scope orders.read.
- The order.created sample adds up as sub_total 186 - discount 5 + shipping 15 + COD 0 + tax 0 = 196. https://docs.salla.dev/webhook-events/orders.md
- OPEN: whether item price_without_tax is per unit or per line (the code takes the reading whose sum equals sub_total, else holds the order); whether discounts[].discount includes a shipping discount (held if the sum does not fit); how a partial refund shows.
- Status slugs in the sample list: payment_pending, under_review, in_progress, completed, delivering, delivered, shipped, canceled, restored, restoring. https://docs.salla.dev/5394150e0 (GET /orders/statuses)
- Stock: POST /products/quantities/bulk {products:[{identifer_type: id|variant_id|sku, identifer, quantity, mode: overwrite}]} (spelled so), 201 = queued. https://docs.salla.dev/product-quantity/update-bulk.md . Price: POST /products/prices/bulkPrice {products:[{id, price}]} https://docs.salla.dev/product/update-bulk-product-prices.md ; an option (variant): PUT /products/variants/{id} https://docs.salla.dev/product-variants/update.md (the page says every field is optional, its schema marks all required: OPEN, so variant prices are not sent). Scope products.read_write. OPEN: whether the price sent includes VAT.
- Products: GET /products page, per_page: id, sku, gtin, name, price, quantity, skus[]{id, sku, barcode}. https://docs.salla.dev/product/list-product.md
- Rate: Plus 120, Pro 360, Special 720 a minute, then 1 a second; Retry-After, X-RateLimit-Remaining. https://docs.salla.dev/rate-limiting.md
- Publishing: review by Salla, usually at least one revision; privacy documents, scopes and listing are examined. https://docs.salla.dev/playbook/launch-grow/publish-app.md . Private app: partners account + ID verification, review, then «request access» to the store's URL; a merchant has one free private app. https://help.salla.sa/en/article/create-and-publish-private-apps/ddivmwvwi575q35dx8o8a2wx . Cost of the partner account: OPEN (no official page found with a figure).
- Revoking a token by API: OPEN (nothing documented); uninstalling in the store does it.

### Zid
- App types: public (review, one app for many stores) or private (one merchant store + one development store, no review, the store needs the Professional, Elite or Enterprise plan or the Direct Integration add-on). https://docs.zid.sa/private-apps-2556976m0.md
- OAuth: https://oauth.zid.sa/oauth/authorize (client_id, redirect_uri exact, response_type=code, state required, PKCE S256 recommended; scope is NOT sent), POST https://oauth.zid.sa/oauth/token form-encoded. Answer: authorization (→ Authorization: Bearer), access_token (→ X-Manager-Token), refresh_token, expires_in. Code 10 minutes, once. authorization about 3 years, refresh token 1 year and replaced at each refresh: refresh on a schedule, one at a time per store. Uninstall revokes all. https://docs.zid.sa/authorization-2536541m0.md
- The code is exchanged inside the callback on the server; tokens never in a page, URL or log; never ask the merchant for a store id. https://docs.zid.sa/public-apps-oauth-requirements-2536542m0.md
- Six headers on every call: Authorization, X-Manager-Token, Store-Id, Role: Manager, Accept-Language, Accept; product paths end with «/». https://docs.zid.sa/credentials-and-headers-2537308m0.md
- Host: the guides say https://api.zid.sa (/v1). OPEN: the endpoint pages name another «production» host (zidpay.org); the code uses only api.zid.sa and never sends a token elsewhere.
- Store: GET /v1/managers/account/store → store{id, uuid, title}. https://docs.zid.sa/get-store-core-details-47477968e0.md (scope third_store_details_read)
- Webhooks: POST /v1/managers/webhooks {event, target_url, original_id, conditions?, username?, password?}; with username and password each delivery carries X-Signature = lowercase hex HMAC-SHA256 of the raw body keyed with the password. DELETE /v1/managers/webhooks?original_id=. https://docs.zid.sa/create-webhook-47477903e0.md https://docs.zid.sa/receive-webhooks-2566196m0.md https://docs.zid.sa/delete-webhook-47477904e0.md . 10 s to answer, 3 tries (5 then 15 minutes), missed events never replayed, no order, no delivery id.
- App events (app.market.application.uninstall ...) carry NO signature: a secret header of our own is set on the webhook group. https://docs.zid.sa/app-events-2566285m0.md
- Order events: order.create, order.status.update, order.payment_status.update, order.refund.create; the body is the order itself. order.create comes again when an order is edited. https://docs.zid.sa/order-events-2566202m0.md
- Orders: GET /v1/managers/store/orders?payload_type=default&date_attribute=updated_at&date_from=&cursor= (next_cursor null = end) https://docs.zid.sa/list-orders-47478075e0.md ; GET /v1/managers/store/orders/{id}/view https://docs.zid.sa/view-order-47478076e0.md . Status: new, preparing, ready, indelivery, delivered, cancelled, reverse_in_progress, partially_reversed, reversed. A refund does not change payment_status. https://docs.zid.sa/order-status-and-order-sync-2537235m0.md . OPEN: the exact text format of date_from.
- Money: payment.invoice[] {code, value} is the source of truth: sub_totals_before_vat, coupon and products_discount (negative), vat, shipping, zid_cod, free_shipping_coupon, shipping_discount, coupon_cod_discount, *_redemption, total; unknown codes go to review. Up to 14 decimals. https://docs.zid.sa/money-vat-and-currency-2537234m0.md https://docs.zid.sa/discounts-coupons-and-bundle-offers-2537239m0.md . Lines: net_price_with_additions (before VAT, per unit), quantity, tax_percentage (a fraction; 1 or more = percent). https://docs.zid.sa/order-fields-reference-2537236m0.md
- Stock: POST /v1/locations/{pk}/stock-update/ [{product_id, available_quantity}] all or nothing, unknown ids skipped silently. https://docs.zid.sa/update-product-stock-for-location-47477939e0.md . Price: PATCH /v1/products/bulk-update/ [{id, price}] https://docs.zid.sa/update-products-in-bulk-47478294e0.md . Locations GET /v1/locations/ (is_default). OPEN: whether the price includes VAT (is_vat_self_paid).
- Rate: 60 a minute per app and store; Retry-After. https://docs.zid.sa/rate-limits-2537305m0.md
- Publishing: partnership details, CR certificate for a company (ID document for an individual), bank account even for a free app, signed agreement, at least one plan, test on a development store. https://docs.zid.sa/submitting-your-app-for-review-2536534m0.md . Development stores: up to 50. https://docs.zid.sa/development-stores-2566165m0.md . Joining is free; a share of the solution's revenue once it sells (20% default for subscription apps, from the search summary of help-partner.zid.sa). https://zid.sa/en/partners/developers/

### Who issues the tax invoice
- Zid: «Generate invoices via Zid» issues an invoice for every order; turn it off only when another system issues them, so an order does not get two; turning it off ends the link with Fatoora. https://help.zid.sa/en/sales-settings/invoice
- Salla: its ZATCA app uploads the store's invoices to the authority automatically; the page says nothing about another accounting system. https://help.salla.sa (ربط متجرك بالفوترة الإلكترونية لهيئة الزكاة)
- So Waad asks the company, issues nothing until it answers, and warns about two invoices. No law is stated.
