# Workflows and Business Rules

## Tenant lifecycle

Admin creates an Auth login then writes user and tenant profiles. New tenant profile is marked active and requires a password change. Admin can edit status/details and reset password. Deletion is unreliable: client calls a callable absent from checked-in Functions source, then continues Firestore cleanup on failure.

No guest application-to-tenant approval lifecycle was found. There is no recorded review state for an application.

## Billing and payments

Admin selects a month/due date and generates one rent bill per eligible active tenant using room rate. Existing same-month bill is skipped; tenants moving in after month-end and tenants without valid rate/room are skipped. New bills start pending, no proof, and late fee zero. Tenant uploads a GCash proof image URL; admin verifies or rejects it. Admin can record cash/manual payment, amount, late fee, metadata, and optional receipt image. There is no partial-payment balance ledger in the observed model; manual payment marks the bill paid.

Bill status derives from paid status, proof-submitted state, and due date. Late fee is stored and displayed but not automatically accrued by the monthly generator. Any stated PHP 50/week policy is not encoded as a scheduled calculation in the inspected code.

Receipt UI refers to an “Official Receipt” and a transaction assigns a sequence at first open via `counters/receipt`. Checked-in rules do not permit access to that counter. Review receipt legal wording and numbering controls with the organization before operational use.

## Maintenance

Tenant reports a category/description and optional photo; classifier suggests a category locally. QR scan validates assigned room. The service stores pending status, tenant and room data, optional AI suggestion/photo URL, and timestamp. Admin can create internal work orders, assign a staff directory record, update progress/resolve, or delete. Staff themselves have no observed login/action workflow.

## Announcements

Admin writes title/message and audience (`public`, `tenants`, `guests`) with timestamp. Tenant stream excludes `guests`; public room portal filters public/guests. Rules require sign-in for reads, which prevents anonymous users from reading public/guest notices. Image attachment is not implemented in the observed service/UI.

## Tenant support / Ask AI

`AskAiService` is local deterministic keyword matching, not a remote generative model. It uses tenant and bill data passed by the screen, local English/Filipino FAQ rules, and issue category matching. Unknown questions route users to the front desk. Review hard-coded policy language against approved current dorm policy before presenting it as authoritative.

## Room and staff operations

Admins manage room records and can display QR links. Room-number changes propagate to tenant display data. Staff records are used as directory/assignment data; no separate staff account creation is visible.
