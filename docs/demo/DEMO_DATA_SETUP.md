# DormEase Demo Data Setup

Use synthetic records only. Never create demo records in production or use real tenant contact details. The isolated QA stack uses project `demo-dormease-qa`, configured by `firebase.qa.json` on Auth `9199`, Firestore `8180`, and Functions `5101`. The app emulator switch is opt-in, so always use the explicit launch scripts below. The older `emulators` and `test:emulator` scripts still target the shared `demo-dormease` project and must not be used for this QA dataset.

## Small Synthetic Dataset

| Record | Suggested synthetic example | Why it helps | Setup path and status |
|---|---|---|---|
| Available room | Room `DEMO-101`, 2 beds | Shows empty capacity and assigning a bed | Admin Rooms UI if local emulators are running; not pre-seeded automatically |
| Occupied room | `DEMO-102`, synthetic tenant on Bed A | Shows occupancy and reservation | Create through the Admin tenant flow on emulators |
| Maintenance room | `DEMO-103`, status Maintenance | Shows the status and assignment restriction | Admin Rooms UI, only with emulator data |
| Pending application | `Alex Sample`, `alex.sample@example.test` | Demonstrates intake before move-in | Public `/#/portal/apply` form; submission alone does not reserve a bed |
| Active tenant | `Taylor Demo`, `taylor.demo@example.test` | Primary Tenant login and billing demo | Confirm synthetic move-in or create through Admin on emulators |
| Temporary Away tenant | `Jordan Example`, `jordan.example@example.test` | Shows retained assignment and return | Mark an emulator tenant Temporary Away in Admin |
| Current bill | Synthetic monthly bill, status due | Shows bill amount and due date | Create using existing Admin Payments workflow on emulators |
| Overdue bill | Due date at least 7 Manila calendar days before emulator date | Shows one completed-week ₱50 fee | Use a disposable emulator bill; confirm displayed overdue period and amount |
| Announcement | “Demo: water interruption at 3 PM” | Shows audience selection and tenant visibility | Create a text announcement in Admin; image only with safe test Cloudinary credentials |
| Maintenance request | “The sink faucet is leaking in Demo Room 102.” | Shows report and keyword category suggestion | Submit from synthetic Tenant or use an existing synthetic emulator ticket |

Use `.example.test` email addresses. These are documentation examples, not real deliverable mailboxes. Use a throwaway password only for the local synthetic Admin/tenant accounts.

## Preparation Checklist

### Before attempting interactive setup

- [ ] Confirm you are using the local emulator workflow, never the configured production Firebase project.
- [ ] Start only the isolated QA services from the app root using `npm.cmd --prefix functions run emulators:qa`, after confirming `firebase.qa.json` is present and the QA ports are not already occupied. This command explicitly selects `demo-dormease-qa` and does not include an import or reset flag. A newly started emulator without `--import` does not restore a prior QA dataset; if existing data must be preserved, use the verified export path explicitly or do not start a replacement emulator. Do not attempt an external download during presentation setup if startup is blocked.
- [ ] In a separate terminal, create the synthetic Admin with `npm.cmd --prefix functions run emulator:admin -- demo-admin@example.test <throwaway-password>`.
- [ ] Run Admin Web with `npm.cmd --prefix functions run qa:admin:web`.
- [ ] Run Tenant Android with `npm.cmd --prefix functions run qa:tenant:android`.
- [ ] These app launch wrappers explicitly select `demo-dormease-qa` and ports Auth `9199`, Firestore `8180`, Functions `5101`; the Android wrapper uses host `10.0.2.2`, while the Web wrapper uses `127.0.0.1`.
- [ ] Confirm the emulator-mode banner and local endpoints before any write. Without the emulator defines, the app initializes its configured hosted project.
- [ ] Prepare synthetic tenant, room, bill, announcement, and request records through existing UI flows only after emulators are confirmed active.
- [ ] Do not edit Firestore directly to force a lifecycle state or bypass authorization.
- [ ] Use image upload only if a test Cloudinary account/configuration is already known and safe. Otherwise present text-only announcements and omit proof/image upload.
- [ ] Capture screenshots of the intended screens before the presentation, clearly label them as prepared screenshots if live runtime is unavailable.

## Preparation Capability and Limits

- **Existing preparation capability:** The project includes an emulator Admin seeder script and Admin/Tenant UI workflows. These are intended for local emulators; this guide does not assert that emulator startup currently succeeds.
- **Manual setup:** Room, tenant, application, bill, announcement, and maintenance records can be prepared through their existing screens when the local stack is running.
- **Emulator-only:** Any account or record used for demonstrations must remain in local emulators. Keep emulator routing enabled for both apps.
- **Not currently verified:** This environment has not demonstrated emulator startup in the readiness evidence. Hosted password-reset email, external Cloudinary upload, and full interactive application behavior remain unverified. Do not claim those functions are ready based only on setup instructions.
- **No automatic seed dataset:** Do not assume this sample table is loaded automatically. Create only the few synthetic records needed for the scenario.
