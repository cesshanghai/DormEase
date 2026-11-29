# DormEase Presentation Talk Track

Use this as a guide rather than reading every line verbatim. Replace “I” with “we” if presenting as a team.

## Full Presentation Version

### Opening

“Good day. Our project is DormEase, a dormitory management application for administrators and tenants. It focuses on everyday work that can become difficult to track across separate records: room occupancy, tenant status, bills, maintenance reports, and announcements. Our goal is to make those workflows easier to understand and manage. Our tagline is: **A simpler, smarter way to run a dormitory.**”

### Problem statement

“A dorm administrator needs to know which beds are occupied, which tenant applications need review, what bills remain due, and which maintenance concerns need attention. Tenants also need a clear way to see relevant information. DormEase brings those workflows into role-specific applications and keeps important records connected.”

### System overview

“There are two main roles. The Administrator manages rooms, applications, tenants, payments, maintenance requests, and announcements. The Tenant signs in to the resident application to view relevant home, billing, history, announcement, and profile information. Firebase Authentication handles identity, Firestore stores application records, and protected backend operations handle sensitive changes.”

### Dashboard → Rooms

“I’ll start with the Admin overview. The dashboard summarizes current occupancy and operational information. From here, I’ll open Rooms to show how capacity and bed availability are represented. An application by itself does not reserve a bed, and new assignments are checked against current room and reservation state.”

### Rooms → Guest application and onboarding

“Next is the application workflow. A guest can submit through the application form, including on a reception tablet. Admin reviews the application, then separately confirms actual move-in and selects the room and bed. Provisioning and password setup are handled as distinct steps so an email retry does not mean creating another tenant.”

### Onboarding → Lifecycle

“After provisioning, Admin can see tenant status and onboarding state. The lifecycle actions distinguish temporary absence from permanently leaving. Temporary Away keeps the tenant’s bed reserved. Return restores Active status on the existing assignment. Official Move-Out is a separate confirmed action that releases the bed and preserves historical records.”

### Lifecycle → Payments

“The Payments screen explains the original bill, due date, late fee, payment received, and outstanding balance. The rule is fifty pesos for each completed overdue week; an incomplete week adds no additional weekly fee. The current workflow demonstrates full settlement and does not claim partial-payment support.”

### Payments → Maintenance

“DormEase also supports tenant maintenance reports and an Admin review workflow. The category suggestion is a deterministic keyword-based classifier. It is not a machine-learning feature.”

### Maintenance → Announcements

“For dorm-wide communication, Admin can publish announcements for the intended audience, and tenants can view them. Image upload depends on external Cloudinary configuration, so I’ll only demonstrate it if a verified test configuration is available.”

### Admin → Tenant application

“Now I’ll switch to the Tenant experience. The tenant signs in through Firebase Authentication and the application checks the tenant profile and access state. I’ll show the resident’s billing information, history, announcements, and profile. Moved-out access is restricted by the existing gate.”

### Closing

“DormEase connects room management, tenant lifecycle, billing, maintenance, and communication in one focused workflow. Our source has passed Dart analysis and the Node unit tests passed, but local emulator startup and full app runtime verification remain limitations. We are presenting those boundaries honestly. Thank you.”

## Short Version (About 3 Minutes)

“DormEase is a dormitory management app for Administrators and Tenants. It aims to make room occupancy, tenant applications, lifecycle, billing, maintenance, and announcements easier to manage. **A simpler, smarter way to run a dormitory.**

“The Admin Dashboard summarizes current records. In Rooms, we can see capacity and occupancy, while assignment checks protect bed availability. A guest submits an application first; only Admin confirmation of actual move-in provisions a tenant and assignment. Password setup is a separate Firebase onboarding step.

“Tenant lifecycle actions distinguish temporary absence from move-out. Temporary Away retains the bed, Return restores Active status, and official Move-Out releases the reservation while preserving history.

“Payments show the bill amount, due date, fee, and balance. DormEase calculates ₱50 per completed overdue week; partial weeks do not add a fee. The current workflow is full-payment only. Tenants can also view resident information and announcements, and report maintenance issues. The category suggestion uses keyword rules, not machine learning.

“Dart analysis and Node unit tests passed in the recorded verification. Emulator-backed workflows and hosted email have not been fully runtime-verified, so that remains a known limitation. DormEase brings these daily tasks into a clearer, role-based workflow.”
