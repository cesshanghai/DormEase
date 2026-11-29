# DormEase Demonstration Script

**Audience:** school project reviewers

**Suggested duration:** 12–15 minutes
**Environment:** synthetic data in local Firebase emulators only. If emulators are unavailable, use screenshots and a source/test walkthrough and label them as such.

## A. Opening

> DormEase helps dorm administrators and tenants manage the everyday work of room occupancy, tenant records, billing, maintenance requests, and announcements. It provides an Admin experience for managing the dorm and a Tenant experience for residents. The goal is to make routine work clearer and keep important records together. **A simpler, smarter way to run a dormitory.**

## B. Admin Dashboard

### Step 1 — Show the overview

- **SCREEN OR FEATURE:** Admin Dashboard
- **EXACT ACTION:** Sign in with the synthetic Admin account and pause on the dashboard. Point out room occupancy, available rooms, collection figures, open maintenance tickets, and recent activity where present.
- **EXPECTED RESULT:** The page summarizes current records available to the Admin. Occupancy counts include protected tenant assignments and persisted reservations; unpaid collection figures use outstanding balances.
- **WHAT TO SAY:** “This gives the administrator a quick view of occupancy, money still due, and requests that need attention. These figures come from the current records; they are not forecasts.”
- **WHY THIS FEATURE MATTERS:** It helps the Admin choose the next task without opening every module.

## C. Room and Bed Management

### Step 2 — Explain rooms and capacity

- **SCREEN OR FEATURE:** Rooms
- **EXACT ACTION:** Open Rooms. Select one available room and show its capacity, occupied/reserved count, and available beds. Then show the maintenance room and its status.
- **EXPECTED RESULT:** Room availability is presented alongside occupancy. A maintenance room is not offered as a destination for a new tenant assignment.
- **WHAT TO SAY:** “DormEase tracks room capacity and bed labels. Assignment operations validate the room and bed again on the protected backend path, rather than relying only on what this screen displayed earlier.”
- **WHY THIS FEATURE MATTERS:** It reduces conflicting assignments when more than one person is managing rooms.

### Step 3 — Demonstrate a safe room action

- **SCREEN OR FEATURE:** Rooms
- **EXACT ACTION:** Open the room action menu and show the available edit/status actions. If using a disposable emulator room, demonstrate a small capacity or status edit only when no assigned bed would be invalidated.
- **EXPECTED RESULT:** The UI allows supported room management, while integrity checks reject unsafe changes. Do not delete a room with assignments.
- **WHAT TO SAY:** “Capacity changes and room deletion are guarded so an existing tenant or reservation is not silently orphaned.”
- **WHY THIS FEATURE MATTERS:** Room changes must not make tenant records inconsistent.

## D. Guest Application and Tenant Onboarding

### Step 4 — Submit a synthetic guest application

- **SCREEN OR FEATURE:** Public Guest Application form
- **EXACT ACTION:** In the Admin Web browser, open `/#/portal/apply` on the local app origin. Enter clearly synthetic details and submit.
- **EXPECTED RESULT:** A new application appears for Admin review. Submission alone does not reserve a bed or create a tenant account.
- **WHAT TO SAY:** “The same self-service form can be opened at reception on a tablet or shared as a QR destination. It records an application; a bed is not reserved until actual move-in is confirmed.”
- **WHY THIS FEATURE MATTERS:** It gives online and walk-in applicants one consistent intake path.

### Step 5 — Review, then confirm actual move-in

- **SCREEN OR FEATURE:** Admin → Guest Applications
- **EXACT ACTION:** Open the synthetic application, review its details, choose an available room/bed and actual move-in date, then use **Confirm actual move-in** only for this synthetic scenario.
- **EXPECTED RESULT:** The protected conversion provisions the tenant and assignment; the application shows its move-in/onboarding state. The tenant is not created merely by reviewing the application.
- **WHAT TO SAY:** “Review and move-in are separate decisions. Confirmation is the point where the system provisions the tenant and assigns a bed.”
- **WHY THIS FEATURE MATTERS:** It prevents an application from being mistaken for an approved occupancy.

### Step 6 — Explain onboarding status

- **SCREEN OR FEATURE:** Tenant list / onboarding status
- **EXACT ACTION:** Find the synthetic tenant and point to the setup-email status. Show the retry action only if the status permits it; do not claim email delivery based only on the status.
- **EXPECTED RESULT:** Admin can distinguish pending password setup, completion, or a retryable initiation failure as represented by the current account state.
- **WHAT TO SAY:** “Password setup uses Firebase’s action-link flow. Local emulator output is not proof of hosted email delivery, so that part is not presented as production-verified.”
- **WHY THIS FEATURE MATTERS:** Tenants set their own password and an email initiation failure can be handled separately from move-in.

## E. Tenant Lifecycle

### Step 7 — Show status and assignment

- **SCREEN OR FEATURE:** Admin → Tenants
- **EXACT ACTION:** Open the synthetic tenant details and point to status, room, bed, and any move-in information shown.
- **EXPECTED RESULT:** The tenant’s status and current assignment are visible.
- **WHAT TO SAY:** “The lifecycle actions are explicit so a temporary absence is not confused with leaving the dorm permanently.”
- **WHY THIS FEATURE MATTERS:** Clear status reduces accidental release or reassignment of a tenant’s bed.

### Step 8 — Mark Temporary Away and return

- **SCREEN OR FEATURE:** Tenant lifecycle actions
- **EXACT ACTION:** Choose **Mark Temporary Away** and confirm. Show the unchanged room/bed and reserved occupancy. Then choose **Return to Active**.
- **EXPECTED RESULT:** Temporary Away retains the tenant’s reservation. Returning restores Active status while preserving the same valid assignment.
- **WHAT TO SAY:** “Temporary Away means the tenant expects to return; the bed remains theirs. It is not a move-out.”
- **WHY THIS FEATURE MATTERS:** Absence does not accidentally make an occupied bed available.

### Step 9 — Explain Official Move-Out

- **SCREEN OR FEATURE:** Tenant lifecycle actions
- **EXACT ACTION:** Show the **Process Move-Out** confirmation dialog. Do not complete it until the tenant’s billing and history have been demonstrated and only use disposable synthetic data.
- **EXPECTED RESULT:** The confirmation explains that official move-out releases the reservation while retaining tenant and payment history.
- **WHAT TO SAY:** “Move-Out is a separate, deliberate action. It releases the bed and preserves the tenant’s historical records.”
- **WHY THIS FEATURE MATTERS:** It protects history while making beds available at the correct business event.

## F. Payment and Late Fee Management

### Step 10 — Review a bill

- **SCREEN OR FEATURE:** Admin → Payments
- **EXACT ACTION:** Open a synthetic bill and point out original amount, due date, overdue duration, late fee, and outstanding balance. Show payment proof only if the configured test image service is known safe.
- **EXPECTED RESULT:** The Admin can distinguish the bill amount from the fee and the remaining amount due.
- **WHAT TO SAY:** “The fee is ₱50 for every completed overdue week. A partial week does not add another ₱50. Reopening the page does not accumulate another fee.”
- **WHY THIS FEATURE MATTERS:** A transparent breakdown makes balances easier to explain and verify.

### Step 11 — Demonstrate a synthetic settlement

- **SCREEN OR FEATURE:** Manual payment / verification
- **EXACT ACTION:** On a disposable synthetic bill, record a synthetic cash payment or verify a synthetic proof using the normal Admin action. Do not use real money or a real receipt workflow.
- **EXPECTED RESULT:** The bill is marked Paid through the existing full-payment workflow and the outstanding balance becomes zero.
- **WHAT TO SAY:** “This build’s payment workflow is full settlement; partial-payment support is not claimed. Receipt behavior is frozen and is not part of this demonstration.”
- **WHY THIS FEATURE MATTERS:** It shows how the Admin records and closes a billing obligation.

## G. Maintenance

### Step 12 — Submit and review a maintenance request

- **SCREEN OR FEATURE:** Tenant issue report → Admin Maintenance
- **EXACT ACTION:** If the Tenant session is ready, submit a synthetic request such as “The sink faucet is leaking.” Then open Admin Maintenance and locate it. Otherwise, show an existing synthetic ticket.
- **EXPECTED RESULT:** The request appears in the Admin workflow. The category suggestion is deterministic keyword matching and may be reviewed/changed; it is not machine learning.
- **WHAT TO SAY:** “Tenants can report dorm issues, and staff can review and update the request. The category suggestion is a simple keyword classifier, not AI.”
- **WHY THIS FEATURE MATTERS:** Requests become visible in one place for follow-up.

## H. Announcements

### Step 13 — Post and view a text announcement

- **SCREEN OR FEATURE:** Admin Announcements → Tenant Announcements
- **EXACT ACTION:** Create a short synthetic text announcement with the intended audience, save it, then open the Tenant Announcements view.
- **EXPECTED RESULT:** The announcement is shown to the matching audience. Image upload can be shown only when a verified test Cloudinary configuration is available.
- **WHAT TO SAY:** “Admins can publish announcements for tenants. Image hosting is an external integration and has not been runtime-verified for this demo.”
- **WHY THIS FEATURE MATTERS:** It gives residents a shared place to see dorm updates.

## I. Tenant Application

### Step 14 — Sign in as a synthetic tenant

- **SCREEN OR FEATURE:** Tenant Android app
- **EXACT ACTION:** Sign in using the synthetic tenant and the Firebase Auth Emulator password setup flow, with emulator routing enabled.
- **EXPECTED RESULT:** A valid tenant account opens the Tenant app and passes the tenant profile/lifecycle gate. An Admin account should not be used as a tenant.
- **WHAT TO SAY:** “Authentication identifies the account, and the app checks the matching tenant profile and access state before showing tenant screens.”
- **WHY THIS FEATURE MATTERS:** The two roles receive the experience and access appropriate to them.

### Step 15 — Show Home and billing history

- **SCREEN OR FEATURE:** Tenant Home and History
- **EXACT ACTION:** Show current balance/fee/due date if a synthetic open bill exists, then open History and show billing/payment history.
- **EXPECTED RESULT:** The tenant sees the balance and the fee explanation; paid records remain available in history.
- **WHAT TO SAY:** “The same bill is explained from the tenant’s side. A paid bill shows the verified payment state rather than a remaining balance.”
- **WHY THIS FEATURE MATTERS:** Tenants can understand what needs attention without relying on an Admin-only view.

### Step 16 — Show announcements and profile

- **SCREEN OR FEATURE:** Tenant Announcements and Profile
- **EXACT ACTION:** Open announcements, then profile. Mention the assigned room/bed only if shown by the current profile screen.
- **EXPECTED RESULT:** The tenant can read announcements and view their available profile information.
- **WHAT TO SAY:** “The Tenant app brings resident-facing information into a separate, role-appropriate experience.”
- **WHY THIS FEATURE MATTERS:** Residents can access useful dorm information without Admin controls.

## J. Closing

### Step 17 — Summarize

- **SCREEN OR FEATURE:** Admin Dashboard / closing
- **EXACT ACTION:** Return to the Dashboard and summarize the scenario from application to occupancy, lifecycle, billing, maintenance, and communication.
- **EXPECTED RESULT:** The audience has seen the intended connected workflow, or the corresponding prepared screenshots/source evidence if runtime services were unavailable.
- **WHAT TO SAY:** “DormEase connects daily dorm tasks while keeping occupancy and tenant history understandable. We verified the code with analysis and unit tests, but emulator-backed workflows and hosted email still need a working runtime environment for live demonstration.”
- **WHY THIS FEATURE MATTERS:** The closing communicates value without overstating verification.
