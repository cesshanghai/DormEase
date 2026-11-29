# Offline bedspace inventory audit

This utility analyzes a sanitized JSON snapshot using existing pure helpers in
`functions/bedspace_inventory.js` and `functions/room_bed_integrity.js`. It has
no Firebase SDK dependency and performs no network or database operations.

## Run

From the DormEase-App root:

```powershell
node tools/bedspace_inventory_audit.js --input path\to\sanitized-snapshot.json
node tools/bedspace_inventory_audit.js --input path\to\sanitized-snapshot.json --json-out path\to\audit-report.json
node --test tools/bedspace_inventory_audit.test.js
```

The JSON report output is created only if the target path does not already
exist. The input is never modified. Do not use the actual Live database as a
tool input unless an owner separately obtains and sanitizes a read-only export.

## Snapshot format

Collections are arrays of flattened document records. `id` is the Firestore
document ID. `rooms`, `tenants`, and `roomBedAssignments` are required arrays;
`bedspaces`, `applicationClaims`, and `guestApplications` may be omitted or empty. `asOf` is optional,
but should be supplied as an ISO-8601 timestamp to evaluate claim expiration
deterministically.

`tools/bedspace_inventory_snapshot.template.json` is a blank schema template,
not a runnable snapshot. Populate it only from an owner-obtained sanitized
read-only snapshot; the auditor intentionally rejects the blank `rooms` array.
`evidenceMetadata` may record owner-reported collection completeness and absent
target rooms. Those fields preserve provenance; they do not independently
verify the Console evidence.
An omitted `bedspaces` property means inventory state is unknown and causes
candidate actions to be flagged. An explicit `"bedspaces": []` means the
supplied snapshot reports an inspected empty collection; include evidence
provenance in `evidenceMetadata` when applicable.

```json
{
  "asOf": "2026-11-26T00:00:00.000Z",
  "rooms": [{"id":"room-id","roomNumber":"Room 1","capacity":6,"status":"available"}],
  "tenants": [{"id":"tenant-safe-001","roomId":"room-id","bedNumber":"A","status":"active"}],
  "roomBedAssignments": [{"id":"room-id_a","roomId":"room-id","tenantId":"tenant-safe-001","bedNumber":"A"}],
  "applicationClaims": [],
  "guestApplications": [],
  "bedspaces": []
}
```

Only include sanitized fields. Do not include names, emails, phone numbers,
addresses, passwords, billing data, payment evidence, tokens, or credentials.
Use stable pseudonymous tenant/application IDs so the tool can reconcile
references. The report pseudonymizes tenant and application IDs again.

Supported application claim fields are `id`, `roomId`, `status`, and one
location representation: `bedspaceId`, `bunkNumber` plus `position`, or
`legacyBedNumber`. Claim status is required. `expiresAt` is an ISO-8601 string
when provided. Persisted bedspace records use the
source schema: `roomId`, `roomNumber`, `bunkNumber`, `position`,
`legacyBedNumber`, `status`, and optional claim/unavailability fields.

Alternatively, supply sanitized `guestApplications` records. The audit reuses
the source lifecycle states `approved_awaiting_confirmation` and
`confirmed_awaiting_move_in` to derive pending and reserved claims from
`assignedRoomId`, `assignedBedspaceId`, and the assigned bunk/position/legacy
label fields. `confirmationDeadlineAt` is used as the pending claim expiry.
Include `id` and `status` for every supplied application record. For the two
claiming states, include the assigned room and all available assigned bedspace
fields so the tool can cross-check their mapping. Do not provide confirmation
tokens or applicant contact details.
When multiple assigned-location fields are present, they must resolve to the
same canonical bedspace ID.

## Actions and interpretation

- `CREATE`: missing candidate has no conflict in the supplied snapshot.
- `PRESERVE`: existing canonical record remains unchanged.
- `FLAG`: review is required, including legacy assignment references to a
  missing inventory document or claims whose expiry cannot be evaluated.
- `BLOCK`: known malformed data or a conflicting claim/assignment prevents a
  safe plan.

Persistent `available` means the space is not administratively unavailable;
physical occupancy and tenant reservations are derived from tenant and
`roomBedAssignments` records. The report shows both the proposed persistent
status and derived occupancy. It is a review artifact, not authorization to
run the Admin `initializeRoomBedspaces` callable.

If a persisted bedspace has an application claim but neither `guestApplications`
nor `applicationClaims` was included, the report flags it because the claim
cannot be cross-checked against its application record.

The current callable creates every missing candidate for the selected room,
uses base status `available`, does not remove records, and increments
`assignmentVersion` on every invocation even when no bedspace changes are
needed. It has no per-document skip or dry-run parameter. Do not invoke it for
a room while any candidate is marked FLAG or BLOCK.

## Capacity and physical target layout

The current `rooms.capacity` contract is the count of individual sleeping
bedspaces, not bunk units. The planner maps each pair of legacy labels to one
bunk: A/B are Bunk 1 Upper/Lower, C/D are Bunk 2 Upper/Lower. An odd capacity
therefore leaves the final bunk with one represented position. The physical
target defaults are 3 bunks / 6 bedspaces in Rooms 1, 2, 4, 5, and 7, and 4
bunks / 8 bedspaces in Rooms 3 and 6 (23 bunks / 46 bedspaces total). The audit
reports this target separately and continues to generate candidates only from
the stored room capacity. It never changes room capacity or invents missing
room records.

Room `status` is the operational/assignment status (`available` or
`maintenance` in the current source). It is not the vacancy metric. Physical
occupancy, pending claims, reservations, unavailable bedspaces, and remaining
availability are reported separately from room status.

Tenant profile and `roomBedAssignments` links are reconciled in both
directions. Converted applications are cross-checked against their converted
tenant and assigned location when those fields are supplied. `FLAG` and
`BLOCK` remain review outcomes, never repair instructions.

The included `bedspace_inventory_audit.sample.json` is synthetic test data.
Its IDs and assignments do not represent DormEase Live records.
