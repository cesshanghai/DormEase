# DormEase — Checklist

Check things off as you complete them. This is the file to open when you ask "wait, what's left?"

## ✅ Design Phase

- [x] Proposal document finalized
- [x] ERD finalized (see `database/schema.sql`)
- [x] Admin Dashboard
- [x] Rooms Management + Add/Edit Room + Room Residents Quick View
- [x] Residents Management + Add/Edit Resident + Delete confirmation
- [x] Resident Account Created screen (shows generated username + temp password)
- [x] Staff Management + Add/Edit Staff + Delete confirmation
- [x] Reset Password confirmation + success screens
- [x] Payments Page (all 5 row states) + all 5 related modals
- [x] Maintenance Kanban + Log Work Order + Ticket Detail
- [x] Announcements Page + New Announcement modal
- [x] Generic Delete Confirmation dialog
- [x] Activity Log panel
- [ ] **Admin Forgot Password screen** (email-based reset)
- [x] Resident Login, First-Login/Set Password, Forgot Password (in-person)
- [x] Resident Home Dashboard
- [x] Report an Issue (3 steps)
- [x] Upload Proof of Payment + confirmation
- [x] Rent & Payment History screen
- [x] Notification dropdown
- [x] Announcement Detail (Resident + Guest versions)
- [x] QR Landing Page (4 buttons: Room Info, Report Issue, Rent Status, Announcements)
- [x] Room Info screen
- [x] Sign In to Continue screen
- [x] Guest View — Announcements

## ⬜ Pre-Development

- [ ] Finish the last remaining screen (Admin Forgot Password)
- [ ] Do one final consistency pass across all screens (colors, spacing)
- [ ] Finalize tech stack (fill in `README.md` table)
- [ ] Create GitHub repo, invite all group members
- [ ] Assign modules to each member (match to their Position/Role from the proposal)

## ⬜ Database

- [ ] Run `database/schema.sql` against a real MySQL instance
- [ ] Seed with sample/test data for development
- [ ] Confirm all foreign key relationships work as expected

## ⬜ Development — Sprint 1 (Auth & Accounts)

- [ ] Login page (username + password)
- [ ] Session/auth handling, role-based redirect
- [ ] First-Login forced password change flow
- [ ] Add Resident → auto-generate username + temp password → display on Account Created screen
- [ ] Add Staff → same pattern
- [ ] Reset Password (admin-triggered, for both Resident and Staff)
- [ ] Admin Forgot Password (email-based)

## ⬜ Development — Sprint 2 (Rooms & Residents)

- [ ] Rooms CRUD (Room Number, Bed Spaces, Rate per bed space, Status)
- [ ] Residents CRUD, linked to Room + Bed Number
- [ ] Room Residents Quick View (avatar stack + popover)
- [ ] Staff CRUD

## ⬜ Development — Sprint 3 (Payments)

- [ ] GCash flow: resident uploads proof → Pending → admin Verify/Reject
- [ ] Cash flow: admin Record Manual Payment → instantly Paid
- [ ] Overdue status logic (auto-flip based on due date)
- [ ] Rent & Payment History (resident-facing, view-only)

## ⬜ Development — Sprint 4 (Maintenance + AI)

- [ ] Report an Issue flow (photo upload → category confirm → submit)
- [ ] Rule-based keyword classifier for category suggestion
- [ ] Kanban board (New / In Progress / Resolved)
- [ ] Log Work Order (admin-initiated tickets)
- [ ] QR code generation per room + QR Landing Page

## ⬜ Development — Sprint 5 (Announcements + Notifications)

- [ ] Announcements CRUD
- [ ] Guest View (public, read-only)
- [ ] Notification triggers (payment verified, maintenance updated, new announcement)

## ⬜ Testing & Launch

- [ ] Functional testing on desktop (Admin/Staff flows)
- [ ] Functional testing on actual phone browsers (Resident/Guest flows)
- [ ] Cross-check every screen against `docs/DESIGN_SYSTEM.md` rules one more time
- [ ] Deploy to hosting
- [ ] Prepare documentation (SRS, manuals)
- [ ] Rehearse defense, especially the rule-based AI explanation
