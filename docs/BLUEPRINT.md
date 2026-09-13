# DormEase — Blueprint

## What This Is

DormEase is a **web-based** (not native app) dormitory management system for a **ladies' dormitory** in the Philippines, operating on a **bed spacer model** — residents rent an individual bed within a shared room, not a whole room.

Built for **IT ELEC01: Advanced Web Development** — this scope decision matters. Everything below is deliberately kept lean to fit a single-term timeline.

## The 5 Core Features

1. **Rooms & Beds** — live bed-space occupancy tracking per room
2. **Payments** — supports two methods:
   - **GCash**: resident uploads a screenshot as proof → admin verifies/rejects
   - **Cash**: admin records the payment directly (already confirmed in person, no proof required)
3. **Maintenance (AI-Assisted)** — resident reports an issue, a **rule-based (keyword-matching) classifier** suggests a category (Electrical/Plumbing/Furniture/Cleaning), resident can correct it
4. **QR Room Access** — each room has a QR code linking to a mobile-optimized landing page
5. **Announcements** — dorm-wide notice feed, admin-posted, visible to residents and guests

Plus: **Account Management** — Admin creates all Resident and Staff accounts (no self-registration). New accounts get an auto-generated permanent **username** + a **temporary password**; the temporary password must be changed on first login.

## User Roles

| Role | Access |
|---|---|
| **Administrator** | Full CRUD on everything — rooms, residents, staff, payments, maintenance, announcements |
| **Staff/Encoder** | Created by Admin. Can update room status, record/verify payments, process maintenance tickets. Cannot delete or manage accounts. |
| **Resident (Boarder)** | Created by Admin only. Sees only her own room/bed, payments, and maintenance reports. |
| **Guest** | No account. View-only access to public announcements and basic room info via QR scan. |

## Rules That Must Never Be Broken

These have been violated and corrected repeatedly during design — treat them as hard constraints:

- ❌ **No wing/floor/building-section labels.** Rooms are identified by room number only (e.g. "Room 204").
- ❌ **No room type/amenities checkboxes, no room photos.** Amenities are dorm-wide, not per-room, and out of scope.
- ❌ **No smart-lock / IoT / "Access Portal" language.** This is a web management system, not a hardware access-control system.
- ❌ **No presence/location tracking.** DormEase does not track where residents physically are.
- ❌ **No invented reference numbers, OCR claims, ledger/invoicing modules, "Verified" badges.** If it's not in the ERD, it doesn't exist.
- ❌ **No bottom tab bar on mobile.** Resident screens are task-based flows, not a tabbed app.
- ✅ **Always "per bed space"** when referring to rent amounts.
- ✅ **Tagline is always exactly:** *"A simpler, smarter way to run a dormitory."*

## Why Web-Only (Not a Native App)

The subject is Advanced Web Development, not mobile app development. A single responsive website works on both desktop (admin/staff) and mobile browsers (residents/guests) — including the QR-code flow, since scanning a code just opens a mobile web page. No app store, no install, no separate codebase to maintain.

## Technical Note: The "AI" in AI-Assisted

The maintenance category suggestion uses **rule-based classification** (keyword matching), not a trained machine learning model. This is a legitimate, historically established approach within Artificial Intelligence — often called a *symbolic* or *expert system*. It was chosen because it's achievable within the project timeline, requires no paid external API, and still delivers automated category suggestions that speed up admin triage.

If asked in defense: be upfront that it's rule-based, and explain it as a recognized AI paradigm (not machine learning) rather than downplaying or hiding it.
