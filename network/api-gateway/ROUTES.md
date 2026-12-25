<!-- GENERATED FILE - do not hand-edit. Run `python3 generate_routes.py` -->
<!-- after changing routes in a *.tf file to bring this back in sync.    -->

# HTTP API routes

One row per route defined in the `*.tf` files here. `Auth` is `NONE` (no token required),
`JWT` (a valid access token from the TENANT user pool in the `Authorization`
header, validated by the `cognito` authorizer; the Lambda then checks the
token's tenant_id against the resource) or `JWT (operator)` (an access token
from the OPERATOR user pool with the `platform/admin` scope, validated by the
`platform` authorizer).

| Method | Path | Auth | Lambda |
|---|---|---|---|
| GET | `/locations/{locationId}` | JWT | get-location |
| GET | `/locations` | JWT | get-location |
| GET | `/locations/{locationId}/public-info` | NONE | get-location |
| POST | `/locations` | JWT | create-location |
| PUT | `/locations/{locationId}` | JWT | create-location |
| GET | `/locations/{locationId}/menu` | NONE | get-menu |
| GET | `/locations/{locationId}/menu/{proxy+}` | JWT | get-menu |
| POST | `/locations/{locationId}/menu/{proxy+}` | JWT | manage-menu |
| PUT | `/locations/{locationId}/menu/{proxy+}` | JWT | manage-menu |
| DELETE | `/locations/{locationId}/menu/{proxy+}` | JWT | manage-menu |
| GET | `/locations/{locationId}/availability` | NONE | get-availability |
| POST | `/locations/{locationId}/reservations` | NONE | create-pending-reservation |
| POST | `/locations/{locationId}/reservations/manual` | JWT | create-pending-reservation |
| POST | `/locations/{locationId}/reservations/{reservationId}/guarantee-link` | JWT | create-pending-reservation |
| POST | `/locations/{locationId}/reservations/{reservationId}/confirm` | NONE | create-pending-reservation |
| POST | `/locations/{locationId}/holds` | NONE | create-pending-reservation |
| DELETE | `/locations/{locationId}/holds/{holdId}` | NONE | create-pending-reservation |
| GET | `/locations/{locationId}/reservations/{reservationId}/change` | NONE | create-pending-reservation |
| POST | `/locations/{locationId}/reservations/{reservationId}/change` | NONE | create-pending-reservation |
| POST | `/locations/{locationId}/reservations/{reservationId}/change/{holdId}/confirm` | NONE | create-pending-reservation |
| DELETE | `/locations/{locationId}/reservations/{reservationId}/change/{holdId}` | NONE | create-pending-reservation |
| GET | `/locations/{locationId}/reservations` | JWT | get-reservation |
| GET | `/locations/{locationId}/reservations/{reservationId}` | JWT | get-reservation |
| GET | `/locations/{locationId}/reservations/{reservationId}/guest` | NONE | get-reservation |
| GET | `/k/{code}` | NONE | get-reservation |
| GET | `/locations/{locationId}/ordering` | NONE | get-order |
| GET | `/locations/{locationId}/order-status/{orderId}` | NONE | get-order |
| POST | `/order` | NONE | payment-intent |
| POST | `/locations/{locationId}/reservations/{reservationId}/cancel` | NONE | cancel-reservation |
| POST | `/locations/{locationId}/reservations/{reservationId}/status` | JWT | mark-arrived |
| PATCH | `/locations/{locationId}/reservations/{reservationId}` | JWT | mark-arrived |
| POST | `/locations/{locationId}/reservations/{reservationId}/payment` | JWT | mark-arrived |
| POST | `/locations/{locationId}/tables/{tableId}/block` | JWT | block-table |
| GET | `/locations/{locationId}/layout-elements/{proxy+}` | JWT | manage-layout-element |
| POST | `/locations/{locationId}/layout-elements/{proxy+}` | JWT | manage-layout-element |
| PUT | `/locations/{locationId}/layout-elements/{proxy+}` | JWT | manage-layout-element |
| DELETE | `/locations/{locationId}/layout-elements/{proxy+}` | JWT | manage-layout-element |
| POST | `/locations/{locationId}/layout/publish` | JWT | publish-layout |
| GET | `/locations/{locationId}/layout/versions` | JWT | list-layout-version |
| DELETE | `/locations/{locationId}/layout/versions/{versionId}` | JWT | list-layout-version |
| GET | `/locations/{locationId}/layout/active` | NONE | list-layout-version |
| POST | `/locations/{locationId}/layout/versions/{versionId}/activate` | JWT | activate-layout-version |
| PUT | `/locations/{locationId}/layout/pending-activation` | JWT | activate-layout-version |
| DELETE | `/locations/{locationId}/layout/pending-activation` | JWT | activate-layout-version |
| POST | `/auth/{proxy+}` | NONE | manage-auth |
| POST | `/auth/login` | NONE | manage-auth |
| POST | `/auth/refresh` | NONE | manage-auth |
| GET | `/users/{proxy+}` | JWT | manage-user |
| POST | `/users/{proxy+}` | JWT | manage-user |
| PUT | `/users/{proxy+}` | JWT | manage-user |
| DELETE | `/users/{proxy+}` | JWT | manage-user |
| GET | `/list-users` | JWT | manage-user |
| GET | `/menu-images/presigned-url` | JWT | pre-signed-url |
| GET | `/locations/{locationId}/orders` | JWT | manage-order |
| POST | `/locations/{locationId}/orders` | JWT | manage-order |
| PUT | `/locations/{locationId}/orders` | JWT | manage-order |
| DELETE | `/locations/{locationId}/orders` | JWT | manage-order |
| GET | `/locations/{locationId}/orders/{proxy+}` | JWT | manage-order |
| POST | `/locations/{locationId}/orders/{proxy+}` | JWT | manage-order |
| PUT | `/locations/{locationId}/orders/{proxy+}` | JWT | manage-order |
| DELETE | `/locations/{locationId}/orders/{proxy+}` | JWT | manage-order |
| GET | `/locations/{locationId}/catering/settings` | NONE | catering-settings |
| PUT | `/locations/{locationId}/catering/settings` | JWT | catering-settings |
| GET | `/locations/{locationId}/catering/menu` | NONE | catering-settings |
| GET | `/locations/{locationId}/catering/menu/dishes` | JWT | catering-settings |
| POST | `/locations/{locationId}/catering/menu/dishes` | JWT | catering-settings |
| PUT | `/locations/{locationId}/catering/menu/dishes/{dishId}` | JWT | catering-settings |
| DELETE | `/locations/{locationId}/catering/menu/dishes/{dishId}` | JWT | catering-settings |
| GET | `/locations/{locationId}/catering/menu/packages` | JWT | catering-settings |
| POST | `/locations/{locationId}/catering/menu/packages` | JWT | catering-settings |
| PUT | `/locations/{locationId}/catering/menu/packages/{packageId}` | JWT | catering-settings |
| DELETE | `/locations/{locationId}/catering/menu/packages/{packageId}` | JWT | catering-settings |
| GET | `/locations/{locationId}/catering/discount-tiers` | NONE | catering-discount-tiers |
| POST | `/locations/{locationId}/catering/discount-tiers` | JWT | catering-discount-tiers |
| PUT | `/locations/{locationId}/catering/discount-tiers/{tierId}` | JWT | catering-discount-tiers |
| DELETE | `/locations/{locationId}/catering/discount-tiers/{tierId}` | JWT | catering-discount-tiers |
| POST | `/locations/{locationId}/catering/requests` | NONE | catering-requests |
| GET | `/locations/{locationId}/catering/requests` | JWT | catering-requests |
| POST | `/locations/{locationId}/catering/quote` | NONE | catering-requests |
| GET | `/locations/{locationId}/catering/requests/{requestId}` | JWT | catering-offer |
| GET | `/locations/{locationId}/catering/requests/{requestId}/documents/{docId}` | JWT | catering-offer |
| PUT | `/locations/{locationId}/catering/requests/{requestId}/offer` | JWT | catering-offer |
| POST | `/locations/{locationId}/catering/requests/{requestId}/offer/version` | JWT | catering-offer |
| POST | `/locations/{locationId}/catering/requests/{requestId}/offer/send` | JWT | catering-offer |
| POST | `/locations/{locationId}/catering/requests/{requestId}/decline` | JWT | catering-offer |
| POST | `/locations/{locationId}/catering/requests/{requestId}/cancel` | JWT | catering-offer |
| POST | `/locations/{locationId}/catering/requests/{requestId}/refund` | JWT | catering-offer |
| POST | `/locations/{locationId}/catering/requests/{requestId}/delivered` | JWT | catering-offer |
| GET | `/locations/{locationId}/catering/invoices` | JWT | catering-offer |
| POST | `/locations/{locationId}/catering/invoices/{invoiceId}/mark-paid` | JWT | catering-offer |
| POST | `/locations/{locationId}/catering/requests/{requestId}/restaurant-sign` | JWT | catering-offer |
| POST | `/locations/{locationId}/catering/requests/{requestId}/restaurant-sign/status` | JWT | catering-offer |
| GET | `/locations/{locationId}/catering/requests/{requestId}/customer` | NONE | catering-customer |
| POST | `/locations/{locationId}/catering/requests/{requestId}/customer/sign` | NONE | catering-customer |
| POST | `/locations/{locationId}/catering/requests/{requestId}/customer/sign/status` | NONE | catering-customer |
| POST | `/locations/{locationId}/catering/requests/{requestId}/customer/accept` | NONE | catering-customer |
| POST | `/locations/{locationId}/catering/requests/{requestId}/customer/change` | NONE | catering-customer |
| POST | `/locations/{locationId}/catering/requests/{requestId}/customer/reject` | NONE | catering-customer |
| POST | `/locations/{locationId}/catering/requests/{requestId}/customer/checkout` | NONE | catering-customer |
| GET | `/locations/{locationId}/catering/requests/{requestId}/customer/documents/{docId}` | NONE | catering-customer |
| POST | `/webhooks/signing/catering` | NONE | catering-signing-webhook |
| GET | `/platform/plans` | JWT (operator) | platform-tenants |
| GET | `/platform/tenants` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants` | JWT (operator) | platform-tenants |
| GET | `/platform/tenants/{tenantId}` | JWT (operator) | platform-tenants |
| PATCH | `/platform/tenants/{tenantId}` | JWT (operator) | platform-tenants |
| PUT | `/platform/tenants/{tenantId}/plan` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/suspend` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/resume` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/offboard` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/purge` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/restore` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/onboarding/retry` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/dev-twin` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/dev-twin/content` | JWT (operator) | platform-tenants |
| GET | `/platform/tenants/{tenantId}/site` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/site/retry` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/site/invite` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/site/redeploy` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/site/archive` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/site/mount` | JWT (operator) | platform-tenants |
| GET | `/platform/tenants/{tenantId}/users` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/owners` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/users` | JWT (operator) | platform-tenants |
| PATCH | `/platform/tenants/{tenantId}/users/{userId}` | JWT (operator) | platform-tenants |
| DELETE | `/platform/tenants/{tenantId}/users/{userId}` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/users/{userId}/disable` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/users/{userId}/enable` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/users/{userId}/resend-invite` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/users/{userId}/reset-two-step` | JWT (operator) | platform-tenants |
| GET | `/platform/tenants/{tenantId}/locations` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/locations` | JWT (operator) | platform-tenants |
| PATCH | `/platform/tenants/{tenantId}/locations/{locationId}` | JWT (operator) | platform-tenants |
| DELETE | `/platform/tenants/{tenantId}/locations/{locationId}` | JWT (operator) | platform-tenants |
| GET | `/platform/printers` | JWT (operator) | platform-tenants |
| GET | `/platform/tenants/{tenantId}/printers` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/locations/{locationId}/printers` | JWT (operator) | platform-tenants |
| PATCH | `/platform/tenants/{tenantId}/locations/{locationId}/printers/{deviceId}` | JWT (operator) | platform-tenants |
| DELETE | `/platform/tenants/{tenantId}/locations/{locationId}/printers/{deviceId}` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/locations/{locationId}/printers/{deviceId}/test` | JWT (operator) | platform-tenants |
| GET | `/platform/notices` | JWT (operator) | platform-tenants |
| POST | `/platform/notices/seen` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/domains` | JWT (operator) | platform-tenants |
| DELETE | `/platform/tenants/{tenantId}/domains/{domain}` | JWT (operator) | platform-tenants |
| GET | `/platform/domains/search` | JWT (operator) | platform-tenants |
| GET | `/platform/domains/dns-scan` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/domains/documents` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/domains/registrations` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/domains/connections` | JWT (operator) | platform-tenants |
| GET | `/platform/tenants/{tenantId}/zones/{domain}/document` | JWT (operator) | platform-tenants |
| GET | `/platform/tenants/{tenantId}/zones/{domain}/transfer` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/zones/{domain}/transfer` | JWT (operator) | platform-tenants |
| GET | `/platform/domains/tlds` | JWT (operator) | platform-tenants |
| GET | `/platform/domains/transfer-check` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/domains/transfers` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/domains/records` | JWT (operator) | platform-tenants |
| DELETE | `/platform/tenants/{tenantId}/zones/{domain}` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/zones/{domain}/check` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/zones/{domain}/retry` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/zones/{domain}/notify` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/zones/{domain}/auth-code` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/zones/{domain}/simulate` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/stripe/account-link` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/stripe/sync` | JWT (operator) | platform-tenants |
| GET | `/platform/operators` | JWT (operator) | platform-tenants |
| POST | `/platform/operators` | JWT (operator) | platform-tenants |
| PATCH | `/platform/operators/{username}` | JWT (operator) | platform-tenants |
| DELETE | `/platform/operators/{username}` | JWT (operator) | platform-tenants |
| POST | `/platform/operators/{username}/resend-invite` | JWT (operator) | platform-tenants |
| GET | `/platform/outbox` | JWT (operator) | platform-tenants |
| GET | `/platform/outbox/{messageId}` | JWT (operator) | platform-tenants |
| GET | `/platform/mail/template` | JWT (operator) | platform-tenants |
| PUT | `/platform/mail/template` | JWT (operator) | platform-tenants |
| POST | `/platform/mail/preview` | JWT (operator) | platform-tenants |
| GET | `/platform/mail/recipients` | JWT (operator) | platform-tenants |
| GET | `/platform/mail/newsletters` | JWT (operator) | platform-tenants |
| POST | `/platform/mail/newsletters` | JWT (operator) | platform-tenants |
| GET | `/platform/mail/newsletters/{newsletterId}` | JWT (operator) | platform-tenants |
| GET | `/platform/finance/overview` | JWT (operator) | platform-tenants |
| GET | `/platform/finance/tenants/{tenantId}` | JWT (operator) | platform-tenants |
| POST | `/platform/finance/rebuild` | JWT (operator) | platform-tenants |
| POST | `/platform/finance/stripe-sync` | JWT (operator) | platform-tenants |
| GET | `/platform/tenants/{tenantId}/billing` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/billing/subscription` | JWT (operator) | platform-tenants |
| PATCH | `/platform/tenants/{tenantId}/billing/subscription` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/billing/card-link` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/billing/invoices/{invoiceId}/remind` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/billing/invoice` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/billing/credit-notes` | JWT (operator) | platform-tenants |
| GET | `/platform/finance/invoices` | JWT (operator) | platform-tenants |
| POST | `/platform/finance/invoicing` | JWT (operator) | platform-tenants |
| GET | `/platform/cost-report` | JWT (operator) | platform-tenants |
| POST | `/platform/cost-report/seen` | JWT (operator) | platform-tenants |
| GET | `/platform/cost-report/file` | JWT (operator) | platform-tenants |
| GET | `/platform/cost-report/drive` | JWT (operator) | platform-tenants |
| POST | `/platform/cost-report/drive/connect` | JWT (operator) | platform-tenants |
| POST | `/platform/cost-report/drive/callback` | JWT (operator) | platform-tenants |
| POST | `/platform/cost-report/drive/disconnect` | JWT (operator) | platform-tenants |
| POST | `/platform/cost-report/drive/upload` | JWT (operator) | platform-tenants |
| GET | `/platform/website` | JWT (operator) | platform-tenants |
| GET | `/platform/me/backdrops` | JWT (operator) | platform-tenants |
| POST | `/platform/me/backdrops/upload` | JWT (operator) | platform-tenants |
| POST | `/platform/me/backdrops/{id}/complete` | JWT (operator) | platform-tenants |
| PUT | `/platform/me/backdrops/selected` | JWT (operator) | platform-tenants |
| DELETE | `/platform/me/backdrops/{id}` | JWT (operator) | platform-tenants |
| GET | `/platform/me/avatar` | JWT (operator) | platform-tenants |
| POST | `/platform/me/avatar/upload` | JWT (operator) | platform-tenants |
| POST | `/platform/me/avatar/complete` | JWT (operator) | platform-tenants |
| DELETE | `/platform/me/avatar` | JWT (operator) | platform-tenants |
| GET | `/platform/tenants/{tenantId}/booqy-access` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/booqy-access/grants` | JWT (operator) | platform-tenants |
| DELETE | `/platform/tenants/{tenantId}/booqy-access/grants/{operator}` | JWT (operator) | platform-tenants |
| POST | `/platform/tenants/{tenantId}/booqy-access/sessions` | JWT (operator) | platform-tenants |
| DELETE | `/platform/tenants/{tenantId}/booqy-access/sessions/{sessionId}` | JWT (operator) | platform-tenants |
| GET | `/tenant` | JWT | tenant-account |
| PATCH | `/tenant` | JWT | tenant-account |
| POST | `/tenant/stripe/account-link` | JWT | tenant-account |
| GET | `/tenant/booqy-access` | JWT | tenant-account |
| GET | `/insights` | JWT | insights |
| GET | `/site-config` | NONE | tenant-site-config |
| GET | `/marketing/{proxy+}` | JWT | marketing |
| POST | `/marketing/{proxy+}` | JWT | marketing |
| PUT | `/marketing/{proxy+}` | JWT | marketing |
| DELETE | `/marketing/{proxy+}` | JWT | marketing |
| POST | `/t` | NONE | marketing-public |
| GET | `/m/c/{token}` | NONE | marketing-public |
| GET | `/m/u/{token}` | NONE | marketing-public |
| POST | `/m/u/{token}` | NONE | marketing-public |
| GET | `/m/offer` | NONE | marketing-public |
| POST | `/m/signup` | NONE | marketing-public |
| POST | `/m/code` | NONE | marketing-public |
| GET | `/m/s/{token}` | NONE | marketing-public |
| POST | `/m/s/{token}` | NONE | marketing-public |
| GET | `/locations/{locationId}/accounting` | JWT | accounting |
| PUT | `/locations/{locationId}/accounting` | JWT | accounting |
| GET | `/locations/{locationId}/accounting/export` | JWT | accounting |
| GET | `/tenant/billing` | JWT | tenant-account |
| POST | `/tenant/billing/card-session` | JWT | tenant-account |
| POST | `/tenant/terms/accept` | JWT | tenant-account |
| POST | `/tenant/dpa/accept` | JWT | tenant-account |
| GET | `/locations/{locationId}/events` | JWT | events-tickets |
| POST | `/locations/{locationId}/events` | JWT | events-tickets |
| GET | `/locations/{locationId}/events/{eventId}` | JWT | events-tickets |
| PUT | `/locations/{locationId}/events/{eventId}` | JWT | events-tickets |
| DELETE | `/locations/{locationId}/events/{eventId}` | JWT | events-tickets |
| POST | `/locations/{locationId}/events/{eventId}/cancel` | JWT | events-tickets |
| POST | `/locations/{locationId}/events/{eventId}/publish` | JWT | events-tickets |
| PUT | `/locations/{locationId}/events/{eventId}/ticket-types/{typeId}` | JWT | events-tickets |
| DELETE | `/locations/{locationId}/events/{eventId}/ticket-types/{typeId}` | JWT | events-tickets |
| PUT | `/locations/{locationId}/events/{eventId}/occurrences/{occurrenceId}` | JWT | events-tickets |
| POST | `/locations/{locationId}/events/{eventId}/occurrences/{occurrenceId}/cancel` | JWT | events-tickets |
| GET | `/locations/{locationId}/events/{eventId}/occurrences/{occurrenceId}/guest-list` | JWT | events-tickets |
| POST | `/locations/{locationId}/events/{eventId}/occurrences/{occurrenceId}/check-ins` | JWT | events-tickets |
| GET | `/locations/{locationId}/events/{eventId}/orders` | JWT | events-tickets |
| POST | `/locations/{locationId}/events/tickets/{ticketId}/refund` | JWT | events-tickets |
| GET | `/locations/{locationId}/events/jobs/{jobId}` | JWT | events-tickets |
| GET | `/public/locations/{locationId}/events` | NONE | events-tickets |
| GET | `/public/locations/{locationId}/events/{eventId}` | NONE | events-tickets |
| POST | `/public/locations/{locationId}/events/checkout` | NONE | events-tickets |
| GET | `/public/tickets/{token}` | NONE | events-tickets |
| GET | `/public/tickets/{token}/pass` | NONE | events-tickets |
| POST | `/public/tickets/{token}/transfers` | NONE | events-tickets |
| POST | `/public/ticket-transfers/{transferToken}/accept` | NONE | events-tickets |
| DELETE | `/public/tickets/{token}/transfers/{transferId}` | NONE | events-tickets |
| GET | `/public/locations/{locationId}/gift-cards/offer` | NONE | gift-cards |
| POST | `/public/locations/{locationId}/gift-cards/checkout` | NONE | gift-cards |
| POST | `/public/locations/{locationId}/gift-cards/balance` | NONE | gift-cards |
| GET | `/tenant/gift-cards/settings` | JWT | gift-cards |
| PUT | `/tenant/gift-cards/settings` | JWT | gift-cards |
| GET | `/tenant/gift-cards` | JWT | gift-cards |
| GET | `/tenant/gift-cards/{cardId}` | JWT | gift-cards |
| POST | `/tenant/gift-cards/{cardId}/adjust` | JWT | gift-cards |
| POST | `/tenant/gift-cards/{cardId}/refund` | JWT | gift-cards |
| POST | `/tenant/gift-cards/{cardId}/resend` | JWT | gift-cards |
| GET | `/tenant/google-business/connection` | JWT | google-business |
| POST | `/tenant/google-business/connection/start` | JWT | google-business |
| POST | `/tenant/google-business/connection/callback` | JWT | google-business |
| DELETE | `/tenant/google-business/connection` | JWT | google-business |
| GET | `/tenant/google-business/locations` | JWT | google-business |
| GET | `/locations/{locationId}/google-business` | JWT | google-business |
| PUT | `/locations/{locationId}/google-business/link` | JWT | google-business |
| DELETE | `/locations/{locationId}/google-business/link` | JWT | google-business |
| POST | `/locations/{locationId}/google-business/sync` | JWT | google-business |
| PUT | `/locations/{locationId}/google-business/review-settings` | JWT | google-business |
| GET | `/platform/tenants/{tenantId}/google-business` | JWT (operator) | platform-tenants |
| GET | `/tenant/guests` | JWT | guest-crm |
| POST | `/tenant/guests/search` | JWT | guest-crm |
| GET | `/tenant/guests/{guestId}` | JWT | guest-crm |
| PATCH | `/tenant/guests/{guestId}` | JWT | guest-crm |
| POST | `/locations/{locationId}/guests/lookup` | JWT | guest-crm |
| GET | `/tenant/guest-segments` | JWT | guest-crm |
| PUT | `/tenant/guest-segments/{segmentId}` | JWT | guest-crm |
| DELETE | `/tenant/guest-segments/{segmentId}` | JWT | guest-crm |
| GET | `/tenant/guest-segments/{segmentId}/preview` | JWT | guest-crm |
| POST | `/tenant/guest-segments/{segmentId}/exports` | JWT | guest-crm |
| POST | `/tenant/guests/rebuild` | JWT | guest-crm |
| GET | `/platform/help-assistant` | JWT (operator) | help-assistant |
| POST | `/platform/help-assistant/answers` | JWT (operator) | help-assistant |
| GET | `/tenant/help-assistant` | JWT | help-assistant |
| POST | `/tenant/help-assistant/answers` | JWT | help-assistant |
| GET | `/tenant/meta-ads/connection` | JWT | meta-ads |
| POST | `/tenant/meta-ads/connection/start` | JWT | meta-ads |
| POST | `/tenant/meta-ads/connection/callback` | JWT | meta-ads |
| GET | `/tenant/meta-ads/assets` | JWT | meta-ads |
| PUT | `/tenant/meta-ads/connection` | JWT | meta-ads |
| DELETE | `/tenant/meta-ads/connection` | JWT | meta-ads |
| POST | `/locations/{locationId}/meta-ads/copy` | JWT | meta-ads |
| POST | `/locations/{locationId}/meta-ads/campaigns` | JWT | meta-ads |
| GET | `/locations/{locationId}/meta-ads/campaigns` | JWT | meta-ads |
| GET | `/locations/{locationId}/meta-ads/campaigns/{campaignId}` | JWT | meta-ads |
| POST | `/locations/{locationId}/meta-ads/campaigns/{campaignId}/activate` | JWT | meta-ads |
| POST | `/locations/{locationId}/meta-ads/campaigns/{campaignId}/pause` | JWT | meta-ads |
| GET | `/locations/{locationId}/meta-ads/insights` | JWT | meta-ads |
| GET | `/platform/meta-ads/settings` | JWT (operator) | platform-tenants |
| PUT | `/platform/meta-ads/settings` | JWT (operator) | platform-tenants |
| PUT | `/platform/tenants/{tenantId}/meta-ads` | JWT (operator) | platform-tenants |
| GET | `/platform/tenants/{tenantId}/meta-ads` | JWT (operator) | platform-tenants |
| GET | `/locations/{locationId}/personalliggare` | JWT | personalliggare |
| POST | `/locations/{locationId}/personalliggare/check-in` | JWT | personalliggare |
| POST | `/locations/{locationId}/personalliggare/check-out` | JWT | personalliggare |
| POST | `/locations/{locationId}/personalliggare/corrections` | JWT | personalliggare |
| GET | `/locations/{locationId}/personalliggare/inspection` | JWT | personalliggare |
| GET | `/locations/{locationId}/personalliggare/export` | JWT | personalliggare |
| GET | `/tenant/personalliggare/persons` | JWT | personalliggare |
| PUT | `/tenant/personalliggare/persons/{personId}` | JWT | personalliggare |
| POST | `/locations/{locationId}/personalliggare/code/lookup` | JWT | personalliggare |
| POST | `/locations/{locationId}/personalliggare/code/register` | JWT | personalliggare |
| PUT | `/tenant/personalliggare/persons/{personId}/code` | JWT | personalliggare |
| DELETE | `/tenant/personalliggare/persons/{personId}/code` | JWT | personalliggare |
| PUT | `/locations/{locationId}/personalliggare/me/code` | JWT | personalliggare |
| DELETE | `/locations/{locationId}/personalliggare/me/code` | JWT | personalliggare |
| GET | `/platform/tenants/{tenantId}/personalliggare/export` | JWT (operator) | platform-tenants |
| GET | `/tenant/phone-agent` | JWT | phone-agent |
| PUT | `/tenant/phone-agent/config` | JWT | phone-agent |
| GET | `/locations/{locationId}/phone-agent` | JWT | phone-agent |
| PUT | `/locations/{locationId}/phone-agent` | JWT | phone-agent |
| POST | `/locations/{locationId}/phone-agent/kill-switch` | JWT | phone-agent |
| POST | `/locations/{locationId}/phone-agent/simulate` | JWT | phone-agent |
| GET | `/locations/{locationId}/phone-agent/calls` | JWT | phone-agent |
| GET | `/locations/{locationId}/phone-agent/calls/{callId}` | JWT | phone-agent |
| DELETE | `/locations/{locationId}/phone-agent/calls/{callId}/recording` | JWT | phone-agent |
| GET | `/locations/{locationId}/phone-agent/callbacks` | JWT | phone-agent |
| POST | `/locations/{locationId}/phone-agent/callbacks/{callbackId}/close` | JWT | phone-agent |
| GET | `/locations/{locationId}/phone-agent/reservations/{reservationId}/call` | JWT | phone-agent |
| POST | `/locations/{locationId}/phone-agent/setup` | JWT | phone-agent |
| GET | `/platform/tenants/{tenantId}/phone-agent` | JWT (operator) | platform-tenants |
| PUT | `/platform/tenants/{tenantId}/phone-agent` | JWT (operator) | platform-tenants |
| GET | `/platform/phone-agent/settings` | JWT (operator) | platform-tenants |
| PUT | `/platform/phone-agent/settings` | JWT (operator) | platform-tenants |
| GET | `/locations/{locationId}/print` | JWT | print-jobs |
| GET | `/locations/{locationId}/print/{proxy+}` | JWT | print-jobs |
| POST | `/locations/{locationId}/print/{proxy+}` | JWT | print-jobs |
| PUT | `/locations/{locationId}/print/{proxy+}` | JWT | print-jobs |
| DELETE | `/locations/{locationId}/print/{proxy+}` | JWT | print-jobs |
| POST | `/print/cloudprnt/{deviceId}` | NONE | print-device |
| GET | `/print/cloudprnt/{deviceId}` | NONE | print-device |
| DELETE | `/print/cloudprnt/{deviceId}` | NONE | print-device |
| POST | `/print/epson/{deviceId}` | NONE | print-device |
| GET | `/privacy/notice` | JWT | guest-privacy |
| PUT | `/privacy/notice` | JWT | guest-privacy |
| DELETE | `/privacy/notice` | JWT | guest-privacy |
| GET | `/privacy/consents` | JWT | guest-privacy |
| POST | `/privacy/consents/withdraw` | JWT | guest-privacy |
| GET | `/privacy/guests` | JWT | guest-privacy |
| POST | `/privacy/guests/erase` | JWT | guest-privacy |
| GET | `/m/w/{token}` | NONE | marketing-public |
| POST | `/m/w/{token}` | NONE | marketing-public |
| GET | `/tenant/site-builder` | JWT | site-builder |
| PUT | `/tenant/site-builder/draft` | JWT | site-builder |
| POST | `/tenant/site-builder/preview-links` | JWT | site-builder |
| POST | `/tenant/site-builder/publish` | JWT | site-builder |
| GET | `/tenant/site-builder/publish/{publishId}` | JWT | site-builder |
| GET | `/tenant/site-builder/versions` | JWT | site-builder |
| POST | `/tenant/site-builder/rollback` | JWT | site-builder |
| POST | `/public/site-builder/preview` | NONE | site-builder |
| POST | `/translate` | NONE | site-translate |
| GET | `/tenant/social-posts` | JWT | social-posting |
| POST | `/tenant/social-posts` | JWT | social-posting |
| POST | `/tenant/social-posts/drafts` | JWT | social-posting |
| GET | `/tenant/social-posts/{postId}` | JWT | social-posting |
| PUT | `/tenant/social-posts/{postId}` | JWT | social-posting |
| POST | `/tenant/social-posts/{postId}/schedule` | JWT | social-posting |
| POST | `/tenant/social-posts/{postId}/cancel` | JWT | social-posting |
| DELETE | `/tenant/social-posts/{postId}` | JWT | social-posting |
| GET | `/platform/support/reports` | JWT (operator) | support-reports |
| POST | `/platform/support/reports/{reportId}/handled` | JWT (operator) | support-reports |
| POST | `/tenant/support/reports` | JWT | support-reports |
| GET | `/locations/{locationId}/table-orders` | JWT | table-order |
| POST | `/locations/{locationId}/table-orders` | JWT | table-order |
| GET | `/locations/{locationId}/table-orders/{proxy+}` | JWT | table-order |
| POST | `/locations/{locationId}/table-orders/{proxy+}` | JWT | table-order |
| PATCH | `/locations/{locationId}/table-orders/{proxy+}` | JWT | table-order |
| GET | `/tenant/setup` | JWT | tenant-setup |
| PUT | `/tenant/setup/skips` | JWT | tenant-setup |
| GET | `/me/backdrops` | JWT | user-backdrop |
| POST | `/me/backdrops/upload` | JWT | user-backdrop |
| POST | `/me/backdrops/{id}/complete` | JWT | user-backdrop |
| PUT | `/me/backdrops/selected` | JWT | user-backdrop |
| DELETE | `/me/backdrops/{id}` | JWT | user-backdrop |
| GET | `/me/avatar` | JWT | user-backdrop |
| POST | `/me/avatar/upload` | JWT | user-backdrop |
| POST | `/me/avatar/complete` | JWT | user-backdrop |
| DELETE | `/me/avatar` | JWT | user-backdrop |
| GET | `/locations/{locationId}/waitlist` | JWT | waitlist |
| POST | `/locations/{locationId}/waitlist` | JWT | waitlist |
| POST | `/locations/{locationId}/waitlist/{entryId}/offer` | JWT | waitlist |
| POST | `/locations/{locationId}/waitlist/{entryId}/seat` | JWT | waitlist |
| POST | `/locations/{locationId}/waitlist/{entryId}/remove` | JWT | waitlist |
| PUT | `/locations/{locationId}/waitlist/settings` | JWT | waitlist |
| POST | `/public/locations/{locationId}/waitlist` | NONE | waitlist |
| GET | `/public/waitlist/{token}` | NONE | waitlist |
| POST | `/public/waitlist/{token}/accept` | NONE | waitlist |
| POST | `/public/waitlist/{token}/leave` | NONE | waitlist |
