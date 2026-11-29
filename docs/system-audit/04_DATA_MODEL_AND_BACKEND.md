# Data Model and Backend

## Firestore collections observed

| Collection | Purpose and key relationships | Access in checked-in rules |
|---|---|---|
| `users/{uid}` | Auth-linked profile, role, username/name, password-change flag | Owner/admin read; admin create/delete; owner may only update `mustChangePassword`; admin can update |
| `rooms/{id}` | Room number, capacity/rate/status; tenants reference room ID | Signed-in read; admin write |
| `tenants/{id}` | Resident profile and `userId`/room association | Owner/admin read; admin write |
| `staff/{id}` | Staff directory/assignment records; no separate staff login flow found | Admin read/write |
| `bills/{id}` | Monthly rent, status, proof, late fee, payment/receipt metadata | Tenant/admin reads; admin management; narrow tenant proof update |
| `maintenance/{id}` | Resident reports and admin work orders/status/assignment | Owner/admin read; tenant may create own pending report; admin updates/deletes |
| `announcements/{id}` | Title/message/audience/timestamp | Signed-in read; admin write |
| `counters/{id}` | Receipt sequence is expected by client | No matching rule is present in checked-in rules; default deny |

No relational database connection is used by the inspected Flutter services. `database/migration-examples/` contains PHP examples; production linkage is not established.

## Key relationships and invariants

- Tenant `userId` links a Firestore tenant record to Firebase Auth UID and `users/{uid}`.
- Tenant room assignment references a room document; changing a room number propagates the display number to tenants in a batch.
- A generated monthly bill uses deterministic ID `${tenantUid}_$monthKey`, avoids a second bill for the same tenant/month, and uses the room rate.
- Maintenance reports use tenant UID in `tenantId`; admin work orders can be logged separately.
- Proof image is uploaded to Cloudinary before the proof URL is written to the bill document.

## Data consistency concerns

- Auth creation precedes tenant/profile Firestore batch; failures between these actions may leave Auth-only accounts.
- Tenant deletion attempts a missing callable but continues deleting Firestore records after callable failure, potentially leaving an Auth account.
- Receipt counter transaction targets a collection with no checked-in rule.
- Profile and related tenant documents are separate records; no global transaction spans all related operations.
- Cloudinary image lifecycle/deletion is not implemented in inspected services, so replacing/deleting Firestore references may orphan uploaded assets.

## Privacy and retention questions

The project does not document retention/deletion periods for uploaded proofs, maintenance photos, or identity/contact fields. Define policies and implement corresponding backend deletion before relying on Firestore document deletion as complete erasure.
