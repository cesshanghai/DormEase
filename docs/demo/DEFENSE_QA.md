# DormEase Defense Q&A

Each item has a concise oral answer and a longer follow-up. Keep the distinction between implemented code and runtime evidence clear.

## System Design

### 1. Why did you use Flutter?
**Short:** “Flutter lets us build the Admin web experience and Tenant mobile experience with one Dart codebase.”
**Follow-up:** “We keep separate entrypoints for Admin and Tenant while reusing shared models and services. The platform builds still need successful runtime verification in the target environment.”

### 2. Why Firebase?
**Short:** “Firebase provides authentication, a document database, and callable backend functions that fit the app’s workflows.”
**Follow-up:** “Authentication identifies users, Firestore stores app data, and Functions perform privileged operations. Local emulators are the intended safe integration test environment.”

### 3. Why Firestore?
**Short:** “The app’s records are naturally document-oriented, such as tenants, rooms, bills, and applications.”
**Follow-up:** “Firestore transactions support coordinated read/write checks for critical assignment and lifecycle operations. The transaction behavior must be tested against emulators before claiming runtime verification.”

### 4. Why Cloud Functions?
**Short:** “Critical changes need trusted validation that a client should not control.”
**Follow-up:** “Callable functions can check identity and Admin authorization, validate current records, and write related updates transactionally where supported.”

### 5. Why separate Admin and Tenant experiences?
**Short:** “Their tasks and permissions differ.”
**Follow-up:** “The Admin entrypoint exposes management workflows; the Tenant entrypoint shows resident-facing screens. Shared backend authorization remains necessary because hiding a screen alone is not security.”

### 6. How is the system structured?
**Short:** “Flutter screens use shared models and services, with Firebase services behind them and Cloud Functions for protected operations.”
**Follow-up:** “The Admin and Tenant apps have separate entrypoints. Firestore rules and callable authorization are part of the security boundary.”

## Security

### 7. Why are protected writes handled server-side?
**Short:** “A modified client must not be able to skip room, lifecycle, or financial validation.”
**Follow-up:** “The function checks authorization and current backend state. Rules also limit direct client writes to protected data. Emulator Rules verification remains part of the outstanding runtime evidence.”

### 8. How does Firebase Authentication work here?
**Short:** “It authenticates the user and supplies a UID used to associate the user with an application profile.”
**Follow-up:** “The app checks the profile role and tenant access state. A successful password reset by itself does not grant Tenant authorization.”

### 9. How are tenant permissions enforced?
**Short:** “The app checks the tenant profile and access state, while Firestore rules and backend functions enforce data permissions.”
**Follow-up:** “Moved-Out tenants are blocked by the tenant access checks. The full live rules behavior should not be claimed until emulator execution is available.”

### 10. What prevents tenants from modifying protected financial data?
**Short:** “Protected financial fields are validated through server-authoritative operations and Firestore rules.”
**Follow-up:** “Tenants can perform only the intended payment-related actions, such as submitting proof; they should not set their own authoritative fee or paid status. Rules integration tests are not runtime-verified in the current demo environment.”

### 11. What happens if an unauthorized user invokes a protected action?
**Short:** “The backend should reject the request after checking authentication and Admin role.”
**Follow-up:** “Unit tests cover authorization helpers. The callable behavior itself still needs emulator verification; we should describe that distinction accurately.”

## Data Integrity and Lifecycle

### 12. How is room capacity enforced?
**Short:** “A bed label must belong to the room’s current capacity, and capacity cannot be reduced in a way that invalidates reserved beds.”
**Follow-up:** “The validation checks actual bed identifiers rather than only counting tenants, which helps catch a reservation on a higher-numbered bed.”

### 13. How are bed reservations managed?
**Short:** “Active, Pending, and Temporary Away tenants reserve their assigned bed.”
**Follow-up:** “The assignment path checks both tenant assignments and persisted reservation records. A Guest Application alone is not a reservation.”

### 14. How does the system prevent conflicting assignments?
**Short:** “The protected write path checks the room, bed, reservation ownership, and current assignment state before committing.”
**Follow-up:** “Transactions and room assignment versioning are intended to make conflicting concurrent writes fail safely. This needs emulator concurrency testing before we claim runtime proof.”

### 15. What is the difference between Temporary Away and Move-Out?
**Short:** “Temporary Away retains the tenant’s bed; Official Move-Out releases it.”
**Follow-up:** “Move-Out is an explicit Admin action, records the lifecycle event, and preserves tenant/payment history. Temporary absence is not treated as departure.”

### 16. Why retain historical records after move-out?
**Short:** “It preserves useful billing and tenant history and avoids erasing the record of prior occupancy.”
**Follow-up:** “The reservation is released while the historical tenant and payment records remain available according to the application’s access controls.”

## Billing

### 17. How are late fees calculated?
**Short:** “The rule is ₱50 per completed overdue week.”
**Follow-up:** “The calculation uses completed overdue days in Manila calendar time. Six days adds no weekly fee; seven days adds ₱50; fourteen days adds ₱100.”

### 18. Why charge ₱50 per completed week?
**Short:** “That is the approved project business rule.”
**Follow-up:** “The fee is deterministic from the due date and overdue period, so refreshing the page does not add another fee.”

### 19. How are duplicate fees prevented?
**Short:** “The fee is recalculated as a deterministic value, not incremented on every view.”
**Follow-up:** “The backend helper returns the fee for the current completed weeks, and updates persist that value. Unit tests cover repeated calculation; emulator transaction behavior is still unverified.”

### 20. How is outstanding balance calculated?
**Short:** “For unpaid bills, it is the original amount plus the late fee; a paid bill has zero outstanding.”
**Follow-up:** “The current implementation treats a bill as paid or unpaid and reports its verified amount accordingly.”

### 21. Does DormEase support partial payments?
**Short:** “No, the current workflow is full-payment only.”
**Follow-up:** “We do not present a partial-payment ledger or claim that a payment reduces the balance in installments. That would need an approved future design.”

## Onboarding

### 22. How does tenant onboarding work?
**Short:** “Admin provisions a tenant and initiates Firebase password setup using an action link.”
**Follow-up:** “Admin creation and Guest Application conversion use protected provisioning logic. Onboarding status is separate from move-in so a message retry does not repeat room assignment.”

### 23. Why avoid temporary passwords?
**Short:** “The tenant should set their own password through Firebase’s secure action flow.”
**Follow-up:** “This avoids handing a reusable credential to an administrator. Hosted action links and email templates still require environment-specific verification.”

### 24. What happens if onboarding email initiation fails?
**Short:** “The tenant/move-in record is not silently undone; Admin can retry the onboarding operation where the status allows it.”
**Follow-up:** “Retry is intended to be separate from provisioning so it does not create another account, tenant, or reservation. Hosted email behavior is not fully runtime-verified here.”

### 25. Can onboarding be retried?
**Short:** “The Admin UI includes a retry action for retryable onboarding states.”
**Follow-up:** “The retry should reinitiate password setup for the existing account. We should demonstrate that only against emulators and synthetic users.”

## Limitations and Future Work

### 26. What is not fully runtime-verified?
**Short:** “Local emulator integration, hosted password email, external image upload, and complete Flutter app runtime workflows are not verified by the available evidence.”
**Follow-up:** “Dart analysis passed and 23 Node unit tests passed. Emulator startup was blocked, the Web build stalled, and Android build was not attempted.”

### 27. Why has the system not been deployed?
**Short:** “This work is prepared for a controlled demonstration; deployment and production operations were intentionally out of scope.”
**Follow-up:** “A deployment requires environment configuration and stakeholder approval. We did not use live tenant data, send real email, or deploy Firebase resources.”

### 28. What testing has been completed?
**Short:** “Dart analysis passed, 23 Node unit tests passed, and the diff check passed in the recorded readiness pass.”
**Follow-up:** “The Web build stalled, Android was not attempted, and emulator-backed transaction/rules tests remain unverified. Unit tests do not prove those runtime paths.”

### 29. What would you improve next?
**Short:** “First, establish a repeatable local emulator run and verify the main workflows end to end.”
**Follow-up:** “After runtime evidence, a future iteration could evaluate partial payments, richer reporting, or onboarding delivery monitoring based on stakeholder priorities.”

### 30. Is maintenance classification AI?
**Short:** “No. It is a deterministic keyword-based category suggestion.”
**Follow-up:** “The app checks words associated with categories such as Plumbing or Electrical. It is intentionally described as a simple classifier, not a machine-learning model.”
