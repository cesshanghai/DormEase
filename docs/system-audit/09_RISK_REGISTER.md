# Risk Register

| Priority | Finding | Evidence / impact | Suggested response |
|---|---|---|---|
| Critical | Tenant Auth deletion callable missing | Client calls `deleteTenantAccount`; Functions source exports only reset callable. Client proceeds with Firestore deletion when callable fails, leaving a sign-in account without app profile. | Implement and deploy idempotent admin callable; do not delete profile if Auth deletion fails; add integration tests. |
| High | Receipt sequence write denied by rules | Client writes `counters/receipt`; no counter match in rules, so default deny blocks official receipt sequence. | Allocate server-side or add strictly constrained callable/rule; test least privilege. |
| High | Public room/announcement routes require auth under rules | QR/public pages need room/announcement reads but rules require signed-in user. Guest view may show unavailable content. | Decide intended audience and expose only safe fields through callable/public projection or narrowly scoped rules. |
| High | Hard-coded rule answers make consequential claims | Local bilingual FAQ includes eviction, deposit forfeiture, and property-retention statements. | Obtain policy/legal owner review, version responses, and provide clear escalation path. |
| Medium | Uploaded images are externally hosted unsigned | Abuse, retention, ownership, URL integrity and deletion controls are not established by source alone. | Restrict preset, enforce limits/types, monitor, define retention, and remove assets on record deletion. |
| Medium | Tenant creation can orphan Auth accounts | Auth user is created before Firestore batch. A batch failure can leave a login with no tenant profile. | Add compensating deletion or backend transaction/saga and reconciliation tool. |
| Medium | Billing lacks automated penalty/partial payment logic | Generated late fee is zero; manual fee is entered; model does not represent remaining balance. | Confirm approved policy and add tested ledger/scheduled calculation only if required. |
| Medium | Staff is a directory, not an authorized role | Staff assignment records exist but no sign-in portal/permission scope found. | Clarify whether staff need app access; otherwise label records as contacts, not users. |
| Medium | Project docs disagree with active implementation | README describes Laravel/MySQL; active app uses Firebase. | Update README to accurately describe this project, deployment and supported entry points. |
| Low | Admin notification read state is ephemeral | Read flags live only in shell state; reset on app restart. | Persist only if durable notifications are a requirement. |

This register is based on checked-in source, not a penetration test or live deployment review.
