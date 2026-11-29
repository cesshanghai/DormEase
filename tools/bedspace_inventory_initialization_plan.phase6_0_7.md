# Phase 6.0.7 — Bedspace Inventory Initialization Plan

## Scope and evidence

This is an offline plan based on current local source and the owner-provided
Phase 6.0.6 sanitized snapshot. No Firebase state was read or changed. Room
IDs, capacities, tenant/assignment records, Room 6/7 absence, and the missing
`bedspaces` collection are owner-reported evidence, not independently verified
Live state. Reconfirm them from a fresh authorized export before execution.

The current room capacity field is the number of **individual bedspaces**. The
target is 23 bunks / 46 bedspaces. It does not change the meaning of
`rooms.capacity`.

## Source behavior inspected

- `functions/bedspace_inventory.js` generates stable IDs as
  `{roomId}__bunk_{n}_{upper|lower}`. Legacy labels map A/B to Bunk 1
  Upper/Lower, C/D to Bunk 2, and so on. Odd capacities produce an unpaired
  final position; the approved target capacities are all even.
- Base bedspace fields are `roomId`, `roomNumber`, `bunkNumber`, `position`,
  and `legacyBedNumber`. `manageRoom` and `initializeRoomBedspaces` write
  `status: available`, `createdAt`, and `updatedAt` using server timestamps.
  They do not write tenant assignment or application claim fields on a base
  create.
- `manageRoom` create generates a Firestore room ID, creates the room and all
  bedspaces in one transaction, and sets `assignmentVersion: 0`. It requires a
  room number, capacity, monthly rate, and room status. The Admin dialog starts
  status at `available` but has no monthly-rate default.
- `manageRoom` update reads rooms, tenants, `roomBedAssignments`, and existing
  bedspaces transactionally. It validates protected bed labels, updates the
  room fields, increments `assignmentVersion`, updates each tenant's
  `roomNumber`, creates missing bedspaces, refreshes bedspace `roomNumber`, and
  can remove trailing spaces only when the planner considers them removable.
  The target changes here are increases or unchanged capacity; no removal is
  proposed.
- `initializeRoomBedspaces` requires an authenticated Admin (`requireAdmin`
  checks `users/{uid}.role` through `isAdminProfile`). Its transaction reads the
  room, tenant profiles, `roomBedAssignments`, and bedspaces. It calls the
  planner with `allowRemoval: false`, creates missing spaces, refreshes
  mismatched room-number metadata, and does not create or rewrite assignment
  documents. It never deletes bedspaces.
- The initializer previously incremented `assignmentVersion` even when its
  plan had no writes. This mission makes that increment conditional on actual
  create/update/remove plan entries. A rerun with no inventory changes now
  causes no room write and no activity event.
- `manageRoom` update also previously rewrote room/tenant metadata and
  incremented `assignmentVersion` on an identical resubmission. It now skips
  the room/version write, unchanged tenant room-number writes, and activity
  event when room fields, tenant room numbers, and inventory plan are all
  unchanged.
- Local `firestore.rules` grants Admin reads for `bedspaces` and denies client
  writes. Callable mutations use the Admin SDK and enforce Admin profile
  authorization. **Deployed Rules/Functions versions remain unknown.**
- Room status is operational/assignment status (`available` or `maintenance`),
  not vacancy. Effective bedspace state is derived from tenants, assignments,
  application claims, and persistent unavailability. Maintenance prevents new
  assignments. Pending application claims remain separate from active tenants.

### Application claim caveat

Approvals atomically claim an existing inventory document and update the
application. The inventory initializer itself does not query
`guestApplications`; it relies on the inventory claim fields plus tenant and
assignment reads. Before any future execution, the complete application
snapshot must be reconciled against bedspace records. Any approved/confirmed
application whose claim is missing or inconsistent blocks that room. The
initializer must not be used to turn such a missing claim into an available
bedspace.

## Exact target and existing-room plan

Bedspace base creates use `status: available` as the administrative
availability flag; this does **not** mean a tenant's occupied bed is vacant.
The app derives effective occupancy from tenant/assignment records. No
tenant/assignment fields are to be added or changed by initialization.

| Room | Exact room ID | Current `capacity` | Target `capacity` | Delta | Target bunks | Proposed path | Expected version | Gate |
|---|---|---:|---:|---:|---:|---|---|---|
| 1 | `LXk2194QpsHZHioGQTFZ` | 2 | 6 | +4 | 3 | `manageRoom` update; creates A–F inventory atomically | 4 → 5 | Reconfirm current data |
| 2 | `CCDvbpofRc1zWHmdirTe` | 3 | 6 | +3 | 3 | `manageRoom` update; creates A–F inventory atomically | 0 → 1 | Reconfirm current data |
| 3 | `VynMVzZ8iIggxQxF8kLW` | 6 | 8 | +2 | 4 | `manageRoom` update; creates A–H inventory atomically | 4 → 5 | Reconfirm current data and app claims |
| 4 | `RMpFDKzaKUiHAQ3oquZV` | 2 | 6 | +4 | 3 | `manageRoom` update only after discrepancy review | 2 → 3 if later approved | **HOLD — Room 4/A mismatch** |
| 5 | `5V046c4qKTM05ln1hsRe` | 6 | 6 | 0 | 3 | `initializeRoomBedspaces` once; creates A–F | 0 → 1 on creates; unchanged on no-op | Reconfirm inventory still absent |

All five rooms are reported `available`, `monthlyRate: 1500`. Preserve those
values in updates unless an owner separately approves a change. Their
`assignmentVersion` values are evidence only; they do not establish occupancy.

### Existing-room deterministic candidate IDs

These are exact source-generated IDs using the latest owner-confirmed room IDs.
The reported bedspaces collection is empty, so these are proposed creates,
not existing records. Confirm from a fresh snapshot before execution.

| Room | Proposed candidate bedspace IDs (legacy label shown as position) |
|---|---|
| 1 | `LXk2194QpsHZHioGQTFZ__bunk_1_upper` (A), `LXk2194QpsHZHioGQTFZ__bunk_1_lower` (B), `LXk2194QpsHZHioGQTFZ__bunk_2_upper` (C), `LXk2194QpsHZHioGQTFZ__bunk_2_lower` (D), `LXk2194QpsHZHioGQTFZ__bunk_3_upper` (E), `LXk2194QpsHZHioGQTFZ__bunk_3_lower` (F) |
| 2 | `CCDvbpofRc1zWHmdirTe__bunk_1_upper` (A), `CCDvbpofRc1zWHmdirTe__bunk_1_lower` (B), `CCDvbpofRc1zWHmdirTe__bunk_2_upper` (C), `CCDvbpofRc1zWHmdirTe__bunk_2_lower` (D), `CCDvbpofRc1zWHmdirTe__bunk_3_upper` (E), `CCDvbpofRc1zWHmdirTe__bunk_3_lower` (F) |
| 3 | `VynMVzZ8iIggxQxF8kLW__bunk_1_upper` (A), `VynMVzZ8iIggxQxF8kLW__bunk_1_lower` (B), `VynMVzZ8iIggxQxF8kLW__bunk_2_upper` (C), `VynMVzZ8iIggxQxF8kLW__bunk_2_lower` (D), `VynMVzZ8iIggxQxF8kLW__bunk_3_upper` (E), `VynMVzZ8iIggxQxF8kLW__bunk_3_lower` (F), `VynMVzZ8iIggxQxF8kLW__bunk_4_upper` (G), `VynMVzZ8iIggxQxF8kLW__bunk_4_lower` (H) |
| 4 | `RMpFDKzaKUiHAQ3oquZV__bunk_1_upper` (A), `RMpFDKzaKUiHAQ3oquZV__bunk_1_lower` (B), `RMpFDKzaKUiHAQ3oquZV__bunk_2_upper` (C), `RMpFDKzaKUiHAQ3oquZV__bunk_2_lower` (D), `RMpFDKzaKUiHAQ3oquZV__bunk_3_upper` (E), `RMpFDKzaKUiHAQ3oquZV__bunk_3_lower` (F) — **held** |
| 5 | `5V046c4qKTM05ln1hsRe__bunk_1_upper` (A), `5V046c4qKTM05ln1hsRe__bunk_1_lower` (B), `5V046c4qKTM05ln1hsRe__bunk_2_upper` (C), `5V046c4qKTM05ln1hsRe__bunk_2_lower` (D), `5V046c4qKTM05ln1hsRe__bunk_3_upper` (E), `5V046c4qKTM05ln1hsRe__bunk_3_lower` (F) |

For Rooms 1–3, room updates also write the unchanged room number to tenant
profiles returned by the room query. Assignment documents are not rewritten.
Room 4's update would similarly touch tenant `roomNumber` fields, so it remains
on hold until its assignment discrepancy is deliberately reconciled.

## Room 4/A protected discrepancy

Owner evidence reports an active Room 4/A tenant but no
`roomBedAssignments/{roomId}_a` document. Do not create that assignment as a
side effect of inventory initialization. The room update transaction can
create base inventory for A while leaving the assignment discrepancy intact;
therefore this plan holds **all Room 4 capacity/inventory operations** until an
owner-approved review establishes the intended tenant/assignment relationship.
No tenant status, room, bed, or assignment change is proposed here.

## Room 6 and Room 7 creation plan

The existing Admin `manageRoom` create transaction generates each room ID
using Firestore's automatic document ID, then creates the room and its
bedspaces in the same transaction. The room IDs therefore cannot be stated in
advance, and exact bedspace document IDs depend on those generated IDs. Do not
substitute room numbers or invent IDs.

Proposed source-shaped room records (values marked owner input are not
established by a backend default):

```text
rooms/{Firestore-generated-id}:
  roomNumber: "Room 6" | "Room 7"
  capacity: 8 | 6                       # individual bedspaces
  monthlyRate: OWNER INPUT              # existing rooms show 1500; not a code default
  status: OWNER CONFIRMED INPUT         # Admin UI preselects available; no server default
  assignmentVersion: 0
  createdAt: server timestamp
```

Room 6 then receives `{newRoom6Id}__bunk_1_upper` (A),
`{newRoom6Id}__bunk_1_lower` (B), through bunk 4 Upper/Lower (G/H).
Room 7 receives `{newRoom7Id}__bunk_1_upper` (A),
`{newRoom7Id}__bunk_1_lower` (B), through bunk 3 Upper/Lower (E/F).
Each bedspace includes the source fields above, `status: available`, and
server `createdAt`/`updatedAt`. The exact IDs become known only after the room
creation transaction returns its generated ID.

## Action totals and safety classification

Assuming the latest owner evidence remains accurate and no records changed:

- Five existing rooms: current capacity 19; target capacity 32; net increase 13.
- Rooms 6/7: reported absent; target capacity 14.
- Full physical target: 7 rooms, 23 bunks, 46 bedspaces; target minus current
  recorded capacity is 27.
- Candidate base documents: 32 for existing rooms plus 14 for Rooms 6/7 = 46.
  Room 4's six candidates are **held**, not approved for creation. Room IDs
  and its 14 new-room-derived IDs are subject to fresh evidence and generated
  IDs.
- No bedspace record is proposed for deletion. No tenant, assignment,
  application, billing, or account record is proposed for update.
- Current candidate base status is `available`; effective occupied/reserved
  state is derived separately. Room 1 A is active and B pending/reserved;
  Room 3 A/B active; Room 4 A/B active according to supplied snapshot.

## Admin configurability recommendation

Use **preconfigured defaults plus safe Admin configurability**. Show Admin a
bunk count with the room-specific starting defaults (3 except Rooms 3/6 at 4)
and calculate `capacity = 2 × bunkCount`. Preserve the existing stored field as
individual bedspaces so legacy label and inventory consumers remain valid.
Do not persist a second independently editable capacity field. If odd-space
rooms are later permitted, make the unpaired Upper/Lower consequence explicit.

Before applying a change, the backend must validate the requested capacity
against tenant profiles, `roomBedAssignments`, bedspace documents, and
application claims. Increase adds only missing deterministic IDs. Decrease
must be rejected when any removed space is occupied, reserved, unavailable,
claimed, or referenced; prefer an explicit retirement/unavailable model over
deletion. Record the actor, old/new capacity, and changed IDs through existing
admin activity support. The existing current planner permits deletion of
trailing available records during a capacity reduction; no reduction is part
of this plan, and that behavior needs a separately reviewed retirement policy
before future use.

## Required execution sequence (future, separately authorized)

1. Obtain a fresh, sanitized, owner-controlled export of all rooms, tenants,
   assignments, applications, and bedspaces. Confirm exact room IDs and no
   new claims/assignments since this snapshot.
2. Resolve Room 4/A through a separately reviewed data-integrity decision;
   do not let initialization invent an assignment.
3. Confirm Room 6/7 monthly rates and operational status. Confirm whether
   existing rates of 1500 are intended for these rooms.
4. Ensure the reviewed local Functions and Rules changes are the versions
   actually approved/deployed for the target workflow. No deployment status is
   established in this plan.
5. Use `manageRoom` transactions to increase Rooms 1, 2, and 3 to target
   capacities. Keep Room 4 held until Step 2 is resolved. Each operation
   atomically updates room capacity and creates only missing bedspaces.
6. Initialize Room 5 once at capacity 6. The corrected initializer does not
   increment `assignmentVersion` on a no-op rerun.
7. Create Rooms 6 and 7 using the Admin room workflow after owner inputs are
   confirmed. Their room docs and bedspaces are created atomically.
8. After each transaction, capture generated IDs and verify candidate count,
   deterministic locations, no duplicate records, tenant/assignment links,
   application claims, and effective occupancy. Do not infer success from UI
   toast alone.
9. Repeat the offline audit against a new sanitized export. Require zero
   unexplained `FLAG`/`BLOCK` conflicts before considering completion.

All callable execution in the current hybrid architecture may use the Admin
SDK against Live Firestore even when Functions run on the laptop. Future
execution therefore requires explicit authorization and verified environment
targeting; this plan has not invoked any callable.

## Recovery / rollback

- Before future execution, owner exports the affected rooms, bedspaces,
  tenants, assignments, and guest applications and records current
  `assignmentVersion` values.
- Prefer forward correction over deleting newly created records. If a capacity
  increase was wrong, do not lower capacity until a fresh dependency check
  proves every trailing space is unoccupied, unclaimed, available, and
  unreferenced. Preserve records and mark unavailable/retired if deletion
  cannot be ruled out safely.
- A room created by this plan must not be deleted if any tenant, assignment,
  application, or non-available bedspace refers to it. Restore only from the
  reviewed export through a separately approved recovery operation.
- Re-run the offline audit and verify room capacities, all deterministic IDs,
  unchanged tenant/assignment records, and occupancy before declaring
  recovery complete.

## Authorization gates and blockers

This plan is not execution authorization. A separate owner approval is still
required for any Live room capacity write, creation of Rooms 6/7, bedspace
initialization, or assignment repair. The Room 4/A discrepancy, Room 6/7 rate
and status inputs, and a fresh complete application/bedspace snapshot must be
resolved before their corresponding operations.
