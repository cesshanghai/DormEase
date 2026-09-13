# DormEase — Design System Reference

## Colors

| Role | Hex | Use |
|---|---|---|
| Primary gradient | `#9C2C4C` → `#3D1220` | Sidebar background, hero banners |
| Secondary accent | `#F2A6B8` | Pills, chips, subtle highlights |
| Primary CTA | `#E8547A` | Main action buttons |
| Background | `#FFFFFF` / `#FAFAFA` | Page backgrounds |
| Body text | `#2E2E30` | Default text |
| Borders | `#E8E8EA` | Dividers, input borders |
| Status: Paid/Resolved/Active | `#4CA771` (green) | Badges only |
| Status: Pending | `#E0A458` (amber) | Badges only |
| Status: Overdue/Delete | `#D65A5A` (red) | Badges only, destructive buttons |
| Status: Vacant/Inactive | `#9CA3AF` (gray) | Badges only |

## Layout Rules

- **Desktop screens** (Admin/Staff): fit MacBook Air viewport, 1440×900, no horizontal scroll
- **Mobile screens** (Resident/Guest): iPhone 16 Plus frame, 430×932
- Tables use **icon-only** action buttons (pencil=Edit, trash=Delete, eye=View, checkmark-circle=Verify, bell=Notify) with hover tooltips — no text-label buttons
- Sub-page screens (reached by tapping into something, e.g. Room Info, Announcement Detail) use a **back arrow + title** header, no logo
- Entry-point screens (Login, Dashboard, QR Landing) use the **full logo + notification bell + avatar** header — but only once a session exists; pre-login screens (QR Landing, Sign In to Continue) have no bell/avatar

## Terminology

- Rooms = room number only, never floor/wing/building-section
- Rent = always "per bed space"
- Tagline = always exactly "A simpler, smarter way to run a dormitory"
- AI feature = "rule-based" or "AI-Assisted" — never claim it's a trained ML model

## Things That Have Been Invented and Rejected (don't let them creep back in)

- Room type/tier labels ("Deluxe"), bed count labels, per-room amenities checkboxes
- Room/interior photos, stock images anywhere
- "Premises Status," Gate Access, Curfew Check, CCTV/live camera widgets
- Smart-lock/IoT language: "Verified Door," "Access Portal," "Authentication Required," "Instant Door Access"
- Resident presence/location tracking ("In Class," "In Dorm," roommate status)
- Shared-facility booking modules (e.g. laundry/study lounge booking)
- Payment reference numbers, "OCR verification," "Encrypted Vault," "InstaPay" sub-branding, "View Ledger & Invoices"
- "Verified" badges, official-sounding reference numbers on announcements, unexplained three-dot menus
- Bottom tab bar navigation on mobile
- Government ID fields for residents
- Detailed per-bed breakdown cards ("Bed A / Bed B" with icons) — one summary line is enough: "3 of 4 bed spaces occupied"

## Full Screen Inventory

### Admin/Staff (Desktop)
1. Admin Dashboard
2. Activity Log Panel
3. Rooms Management + Add/Edit Room Modal
4. Room Residents Quick View (popover)
5. Residents Management + Add/Edit Resident Modal
6. Resident Account Created screen
7. Delete Resident Confirmation
8. Staff Management (populated + empty state) + Add/Edit Staff Modal
9. Delete Staff Confirmation
10. Reset Password Confirmation + Success (shared: Resident & Staff)
11. Payments Page (5 example row states)
12. Record Manual Payment Modal
13. View Proof of Payment Modal
14. Verify Payment Confirmation
15. Send Reminder Modal
16. Reject Payment Confirmation
17. Maintenance Kanban Board
18. Log Work Order Modal
19. Maintenance Ticket Detail Modal
20. Announcements Page + New Announcement Modal
21. Generic Delete Confirmation Dialog
22. **Admin Forgot Password** — not yet designed

### Resident/Guest (Mobile)
1. Login Page
2. First-Login / Set Password
3. Forgot Password (in-person reset)
4. Resident Home Dashboard
5. Report an Issue (3 steps)
6. Upload Proof of Payment + Confirmation
7. Rent & Payment History
8. Notification Dropdown
9. Announcement Detail (Resident version)
10. QR Code Landing Page (4 buttons)
11. Room Info Screen
12. Sign In to Continue
13. Guest View — Announcements
14. Announcement Detail (Guest version)

**Total: ~35 screens/modals.** Only the Admin Forgot Password screen remains undesigned.
