# Reservation payments: card-on-file via SetupIntent

## Why cards only (and why Swish/Klarna are orders-only)

A reservation charges **0 kr at booking** but may charge a fee later
(late cancel / no-show) with **no customer present**. That is a
merchant-initiated, off-session charge, and only cards support it:

- **Swish** is a push payment - the customer approves each transfer in the
  app at that moment. There is no "save Swish for later" and no
  merchant-initiated pull. A no-show cannot approve their own fee.
- **Klarna** underwrites credit per purchase at a known amount. An
  open-ended "maybe X kr in two weeks" charge can be declined by Klarna's
  risk engine exactly when needed, and disputes on "a purchase I never
  made" skew against the merchant.
- **Cards** authenticate once up front (3DS via SetupIntent) and can then
  be charged off-session with the liability story intact - the model every
  hotel/restaurant no-show system uses.

Orders (pay-now, known amount) take card + Swish + Klarna via Checkout.
Reservations take **card only**, via a Checkout Session in `mode: "setup"`.

## Flow, mapped to the reservation table's status enum

```
1. Customer books
   create-pending-reservation:
     PutItem  status = "pending"
     Create Checkout Session:
       mode                 = "setup"          (0 kr - collects a card, charges nothing)
       currency             = "sek"
       payment_method_types = ["card"]
       metadata             = { locationId, date, reservationId }  (also on setup_intent)
     303 redirect to Stripe

2. Card saved (3DS happens here, while the customer is present)
   webhook: setup_intent.succeeded
     UpdateItem (condition: status = "pending"):
       status                -> "reserved"
       stripeCustomerId      = setup_intent.customer
       stripePaymentMethodId = setup_intent.payment_method
     -> DynamoDB stream fires the existing pending->reserved SMS filter
     -> stripe-webhook schedules no-show-check (existing EventBridge
        Scheduler pattern)

   webhook: setup_intent.setup_failed
     -> reservation stays "pending"; expire it the same way an unpaid
        pending reservation expires today (ttl / cleanup)

3a. Cancelled in time
    cancel-reservation: status -> "cancelled_no_charge". Nothing charged.

3b. Late cancel / no-show (no-show-check fires, or staff action)
    Create off-session PaymentIntent:
      amount         = fee (ore)
      currency       = "sek"
      customer       = stripeCustomerId
      payment_method = stripePaymentMethodId
      off_session    = true
      confirm        = true
      metadata       = { locationId, date, reservationId }

    webhook: payment_intent.succeeded
      status -> "no_show_charged" / "cancelled_charged"
      (condition-guarded; stream filter reserved->terminal sends the SMS)

    webhook: payment_intent.payment_failed
      status -> "no_show_charge_failed" / "cancelled_charge_failed"
      + PutItem into payment_delinquency with a Stripe payment link for
        manual settlement (existing pattern; a paid link later moves
        *_charge_failed -> *_charged - that transition deliberately does
        not re-trigger the SMS filters)
```

## Staff phone booking: card link by SMS

A guest who books by phone with staff saves the card through a short
link in an SMS, the same flow the AI phone agent uses. 0 kr is charged.

```
1. Staff book (admin, source "phone", guarantee "sms")
   create-pending-reservation POST /locations/{l}/reservations/manual (JWT):
     card needed only when the location policy covers the party and the
     booking starts at least 47 min ahead (the 32 min hold plus a 15 min buffer);
     otherwise reserved at once (201 guaranteeSkipped "too_soon" for the
     lead rule)
     checks before any Stripe call: guest's own Nordic mobile number,
     NOTIFICATION_FUNCTION_NAME set (else 503 sms_unavailable),
     request_guard SMS counters per location and staff user (else 429
       sms_limit)
     Checkout Session (mode "setup") + short link, PutItem status "pending"
       with guaranteeLink {url, page, by "booqy", sends 1, textedAt}
     invoke notification:live RequestResponse,
       kind reservations.guarantee-link -> {"status": "sent"}
     failed (error, timeout, dropped): booking expired at once (history
       link_failed, tables free), Checkout Session expired (best effort),
       502 sms_failed

2. Card saved: the existing confirm path (webhook, manage-page return or
   expiry job) makes it "reserved"; the confirmation always goes by SMS
   (Nordic numbers) for bookings that carry guaranteeLink, even with
   tenant SMS off

3. Resend: POST /locations/{l}/reservations/{r}/guarantee-link (JWT)
     same link, same number, at most 3 SMS in total, only while at least
     3 min of the hold remain; a conditional counter is claimed first
     (409 changed_retry on a double click)

4. Card never added: the hold ends at +32 min and the reminders sweep
   expires it silently (tables freed)
```

"Boka utan kort" (guarantee "waived") books reserved without a card and
records history `guarantee_waived` by the staff user. The link URL is a
bearer link: it lives only on the item (and the LINK#<code> row), never in
staff views, history or logs.

## Party grows past the card threshold: card link by SMS

A RESERVED booking that staff grow past minPartySize without a card keeps
its table and status (never pending: a pending hold would expire and free
the table). mark-arrived opens a Stripe Checkout page (mode setup, metadata
purpose card_needed) and texts the short /k/ link through notification:live
(RequestResponse). IAM: mark-arrived's role gets lambda:InvokeFunction on
the notification live alias ARN only (security/iam/mark-arrived,
send-card-link-sms); its env gets NOTIFICATION_FUNCTION_NAME and
SHORT_LINK_BASE. It also reads (GetItem on the finance table,
finance-sms-month-read) whether the month's SMS allowance is used up, so
staff see "Har fått besked" only when an SMS could be sent.
setup_intent.succeeded (stripe-webhook, reservation table
only) attaches the card to the reserved booking. Application:
docs/RESERVATIONS.md "Changing the party".

## Guest self-change

Four public routes on create-pending-reservation (X-Manage-Token):
GET/POST .../reservations/{r}/change, POST .../change/{holdId}/confirm,
DELETE .../change/{holdId}. The POST has the booking throttle (like holds)
and the sites' WAF bot check (every /api/* write). No IAM change: the
function already has the slot occupancy, reservation and Stripe access.
Application: docs/RESERVATIONS.md "Guest self-change".

## Reservation item: attributes this adds

| Attribute | Type |
|---|---|
| stripeCustomerId | String (`cus_...`, set on setup_intent.succeeded) |
| stripePaymentMethodId | String (`pm_...`, same moment) |
| setupIntentId | String (`seti_...`, set at session creation) |
| feeAmount | Number (ore - snapshot the fee at booking time, not at charge time) |
| guaranteeLink | Map (phone bookings: url, page, by, sends, textedAt) |

PII/retention note: these ids are references into Stripe, not card data -
PCI stays Stripe's problem. They ride the existing reservation `ttl`.

## Webhook events (payments/stripe/variables.tf: reservation_events)

Target set once the handler implements this flow:

    setup_intent.succeeded          confirm booking, save card refs
    setup_intent.setup_failed       card never saved - reservation stays pending
    payment_intent.succeeded        fee charged - terminal *_charged
    payment_intent.payment_failed   fee failed  - terminal *_charge_failed + delinquency
    charge.dispute.closed           lost dispute on a gift card or ticket purchase: void it

The variable still carries the CURRENT handler's events - switch it and
the handler in the same release, not separately: subscribing to events the
handler 500s on makes Stripe retry until the endpoint is flagged.

## Edge cases the handler must own

- **`authentication_required` declines**: an off-session charge can be
  declined pending 3DS. Treat as payment_failed -> delinquency path; the
  payment link is where the customer authenticates.
- **Idempotency**: every transition is a conditional UpdateItem on the
  expected prior status - duplicate webhook deliveries and out-of-order
  events become no-ops.
- **Charge exactly once**: no-show-check must create the PaymentIntent
  with an idempotency key (e.g. `noshow-<reservationId>`) so a retried
  scheduler invocation can't double-charge.
- **Fee disclosure**: the fee amount and cutoff time shown at booking are
  what make the charge defensible in a dispute - snapshot both on the
  reservation item.
