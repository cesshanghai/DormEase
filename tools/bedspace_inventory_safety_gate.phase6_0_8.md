# Phase 6.0.8 — Bedspace Inventory Safety Gate

Offline source review only. No Firebase access or writes are authorized by this
document. The Phase 6.0.6 snapshot is historical owner-provided evidence and
must not be used as the execution snapshot.

## Findings

### Room 4/A

The supplied snapshot has a reserving/active Tenant profile at Room 4/A but no
matching `roomBedAssignments` document. `initializeRoomBedspaces` reads tenant
profiles and assignment documents and passes both to the planner. The profile's
valid `roomId` and `bedNumber` protect label A from capacity-removal planning.
It creates the canonical `...__bunk_1_upper` record with base status
`available`, but does not create or change an assignment or Tenant record.

That base status is not the effective occupancy decision. The Flutter
`calculateRoomBedspaceOccupancy` derives A as `occupied` from the active Tenant
profile, and `approveGuestApplication` independently checks reserving Tenant
profiles and rejects a claim for A. Thus the known A profile is not silently
reassigned or offered to another applicant through the reviewed paths. The
missing assignment remains a reconciliation conflict and must be prominently
flagged; do not create the missing assignment automatically. Before execution,
confirm from a fresh complete snapshot that the Tenant still references Room
4/A and no duplicate/mismatched relationship exists. Hold Room 4 if that
evidence is incomplete or contradictory.

### Room 6/7 defaults

The Admin room form preselects operational status `available`, but the callable
requires `status` explicitly. The form has no monthly-rate default and requires
an entered rate. Existing observed rooms' rate of 1500 is not a source-code
default. Required room fields are `roomNumber`, `capacity` (individual
bedspaces), `monthlyRate`, `status`, `assignmentVersion`, and `createdAt`.
Creation sets `assignmentVersion: 0` and server `createdAt`; new bedspaces get
server `createdAt`/`updatedAt`. Owner must provide/confirm each new room's
monthly rate and operational status. Do not infer Room 6/7 rate from existing
records or select `available` without confirming the physical room is
operational.

### Initializer guarantees and limits

- Admin callable authorization is server-side through `requireAdmin` and the
  user profile role.
- One transaction reads the room, tenants in the room, roomBedAssignments,
  and bedspaces in the room. It creates missing deterministic records and
  updates only room-number metadata for existing records.
- Existing bedspace status, unavailability metadata, tenant/application
  references, assignments, tenant lifecycle, applications, and billing are
  not written by the initializer. It does not create rooms.
- `allowRemoval: false` means initialization itself cannot delete trailing
  spaces. Capacity increases are additive. No-op initialization does not bump
  `assignmentVersion` or emit an activity log; an actual create/metadata update
  bumps the version and logs once after the transaction.
- The separate `manageRoom` capacity-edit path previously allowed deletion of
  trailing available bedspace documents. It did not query all
  `guestApplications` for stale or otherwise inconsistent references. This is
  now guarded: capacity reductions are rejected pending a separately reviewed
  retirement workflow and complete dependency checks. No capacity reduction
  is part of the proposed 46-space plan.
- The initializer does not query `guestApplications`. Valid current claims are
  represented on bedspace documents, but stale/malformed application references
  cannot be ruled out from that transaction alone. A fresh complete application
  reconciliation is therefore a mandatory gate; any mismatch blocks the
  affected room.
- `roomBedAssignments` is the legacy Tenant assignment record. There is no
  separate reservation collection identified by the reviewed source; claims
  and reservations use `bedspaces` plus lifecycle fields on `guestApplications`.

## Fresh snapshot checklist (owner-operated, before any future authorization)

Export these collections without using this tool to access Firebase. Preserve
document IDs exactly, including case. Pseudonymize Tenant IDs consistently
across collections; retain actual room IDs because they form deterministic
bedspace IDs. Exclude all names, emails, phone numbers, addresses, credentials,
payment details/proofs, and raw confirmation tokens.

| Collection | Minimum fields to retain | Completeness and conflict checks | Exclude |
|---|---|---|---|
| `rooms` | Document ID, `roomNumber`, `capacity`, `status`, `assignmentVersion`, `monthlyRate` | Export every document; compare count and room numbers; preserve exact IDs; flag invalid/duplicate numbers, invalid capacity, and capacity/target differences | Unneeded room metadata or personal data |
| `bedspaces` | Document ID, `roomId`, `roomNumber`, `bunkNumber`, `position`, `legacyBedNumber`, `status`, `tenantId`, `applicationId`, `unavailableReason`, claim timestamps/expiry if present | Export every document; if truly absent, record owner-confirmed absence as evidence metadata, not an assumed empty result; validate ID/location/status and duplicate logical positions | Actor PII or unrelated fields |
| `roomBedAssignments` | Document ID, `roomId`, pseudonymous `tenantId`, `bedNumber`, `applicationId` if present, `assignedAt` | Export every document; check both directions against Tenant profiles; detect duplicate tenant/bed, wrong room, orphan IDs, invalid labels, and labels beyond room capacity | Applicant/Tenant PII |
| `tenants` | Document ID/pseudonymous ID, `roomId`, `roomNumber`, `bedNumber`, `status`, `applicationId` if present | Export every document needed to establish completeness; check every reserving tenant against exactly one assignment and valid room/label; include records without assignments so Room 4/A-like gaps are visible | Names, username/email, contact, address, emergency details, billing fields |
| `guestApplications` | Document ID, `status`, `conversionState`, `convertedTenantId` pseudonym, `assignedRoomId`, `assignedBedspaceId`, `assignedBedNumber`, `assignedBunkNumber`, `assignedPosition`, `reservationStatus`, `confirmationDeadlineAt`, `claimExpiresAt`, `convertedAt` if present | Export every document, including pending, approved, expired, rejected, and converted states; reconcile active claims to bedspace claim fields and converted Tenant/assignment; flag assigned IDs missing from inventory, stale/expired unreleased claims, and mismatches | Applicant fields, email/contact/address, raw confirmation token/link |

Completeness must be shown by an owner-recorded collection document count and
confirmation that the export reached the final document in each collection.
Do not represent an inaccessible, omitted, or uninspected collection as `[]`.
For a confirmed absent collection, record how and when absence was observed.
Include a local capture time and project ID in evidence metadata, but no
credentials or tokens.

## Mandatory execution checklist

- [ ] Fresh snapshot captured immediately before execution; no intervening
      assignments/claims.
- [ ] All five collections above are complete, sanitized, and cross-checked.
- [ ] Room 4/A is resolved by owner review or explicitly held from initialization;
      never synthesize its assignment.
- [ ] All guest application claims, converted applications, and expiry states
      reconcile with bedspace and Tenant records.
- [ ] Room 6 monthly rate and operational status explicitly confirmed.
- [ ] Room 7 monthly rate and operational status explicitly confirmed.
- [ ] Exact room IDs and target capacities reviewed: 6, 6, 8, 6, 6, 8, 6.
- [ ] Exact deterministic bedspace candidates and existing record actions
      reviewed from the fresh snapshot.
- [ ] Occupied, reserved, pending-claim, unavailable, and referenced spaces are
      preserved; unresolved conflicts block their room.
- [ ] No-op idempotency and additive capacity behavior are covered by local
      tests; reductions remain blocked.
- [ ] A fresh owner-controlled backup/export is stored securely.
- [ ] Recovery procedure and verification steps are approved before execution.
- [ ] Exact execution scope and target project/environment are confirmed.
- [ ] Separate explicit owner authorization is obtained for the actual write
      operation. This phase does not provide it.

### Optional improvements (not gates for this review)

- Add a future Admin retirement workflow for capacity decreases, with explicit
  dependency review and audit history.
- Add an Admin-visible reconciliation warning for tenant-profile/assignment
  mismatches such as Room 4/A.
- Add a read-only server preview endpoint only in a separately authorized
  design phase; it is not needed for this offline safety review.

## Decision

The initializer is **CONDITIONAL**: its create/sync transaction is safe for
additive initialization when input records are consistent, but it cannot itself
prove application collection completeness. Capacity decreases through the room
management path are now blocked. Proceed to a separate fresh-snapshot collection
phase; do not initialize until all mandatory gates pass and separate execution
authorization is given.
