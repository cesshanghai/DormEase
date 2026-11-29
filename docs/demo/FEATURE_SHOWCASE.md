# DormEase Feature Showcase

Verification labels are separate evidence categories. “Implemented” describes the source feature; it does not mean runtime-verified. The current evidence records Dart analysis passed and 23 Node unit tests passed. Emulator startup was blocked, Flutter Web build stalled, and Android build was not attempted. No feature below is labeled emulator-tested or runtime-verified on that evidence.

| Feature | Demonstration | User Benefit | Technical Significance | Verification Status |
|---|---|---|---|---|
| Dashboard | Show occupancy, collection and activity summaries | Quick operational overview | Aggregates room, bill and request records | Implemented; Static-analysis verified; Runtime not verified |
| Room and bed management | Show capacity, occupancy, availability and status | Clear assignment choices | Uses room/bed labels and reservation-aware checks | Implemented; Unit-tested (integrity helpers); Runtime not verified |
| Reservation integrity | Explain blocked occupied/reserved beds | Reduces double assignment | Protected write paths validate state transactionally | Implemented; Unit-tested (helpers); Emulator-tested: no; Runtime not verified |
| Guest applications | Submit and review an application, then confirm move-in | Shared intake and review flow | Application submission is distinct from conversion | Implemented; Static-analysis verified; Emulator-tested: no |
| Tenant activation | Use the Admin lifecycle action | Makes tenant status explicit | Callable lifecycle operation validates allowed transitions | Implemented; Unit-tested (lifecycle helpers); Runtime not verified |
| Tenant lifecycle | Show status actions and retained history | Safer occupancy administration | Separates tenant status from preserved records | Implemented; Unit-tested (lifecycle helpers); Runtime not verified |
| Temporary Away | Mark away and show bed remains assigned | Tenant can return to the same bed | Reservation remains protected during absence | Implemented; Unit-tested (lifecycle helpers); Runtime not verified |
| Return | Return Temporary Away tenant to Active | Restores normal tenant status | Checks existing assignment/reservation rather than duplicating it | Implemented; Unit-tested (lifecycle helpers); Runtime not verified |
| Official Move-Out | Show confirmation and release behavior | Clearly ends occupancy while preserving history | Releases owned reservation and records lifecycle state | Implemented; Unit-tested (lifecycle helpers); Runtime not verified |
| Tenant onboarding | Show account/setup status and retry action | Clearer first sign-in process | Provisioning and email initiation are separate retryable concerns | Implemented; Unit-tested (onboarding helpers); hosted email not verified |
| Email/password setup | Explain Firebase action-link process | Tenant chooses a password securely | Uses Firebase Auth rather than sharing a temporary password | Implemented; Unit-tested (helper coverage); hosted action flow not verified |
| Payments | Show bill, proof review, or synthetic cash settlement | Central billing administration | Existing bill/payment status workflow remains in place | Implemented; Static-analysis verified; Runtime not verified |
| Late fee calculation | Show a synthetic overdue bill | Predictable overdue amount | Deterministic ₱50 per completed overdue week | Implemented; Unit-tested (`billing.test.js`); Emulator-tested: no |
| Outstanding balance | Compare bill amount, fee, and paid/outstanding state | Makes amount due understandable | Derived from bill amount, deterministic fee, and paid status | Implemented; Unit-tested (billing helper); Runtime not verified |
| Maintenance | Submit/report and review a request | Central place to follow dorm issues | Keyword category suggestion is deterministic, not machine learning | Implemented; Static-analysis verified; Runtime not verified |
| Announcements | Publish text and view as tenant | Shared communication channel | Audience-aware records; image storage uses Cloudinary integration | Implemented; image upload/runtime not verified |
| Tenant application experience | Sign in, see Home, History, Announcements and Profile | Resident-facing view of relevant information | Separate entrypoint and tenant profile/access checks | Implemented; Static-analysis verified; Runtime not verified |
| Firebase security and callable operations | Walk through protected function/rules design | Restricts privileged changes | Server validates authorization and critical writes | Implemented; Unit-tested (authorization helpers); emulator Rules/callables not verified |

**Status definitions:**

- **Implemented:** relevant source implementation exists.
- **Unit-tested:** a local unit test exercises the helper or logic; this does not prove Firebase transaction behavior.
- **Emulator-tested:** an integration test actually ran against local Firebase emulators. Not established by the current evidence.
- **Static-analysis verified:** Dart analysis passed for the project at the recorded readiness pass.
- **Runtime verified:** the user-facing workflow was executed successfully in a running app. Not established by the current evidence.
- **Not verified:** the relevant behavior lacks runtime or environment evidence, even if source code exists.
