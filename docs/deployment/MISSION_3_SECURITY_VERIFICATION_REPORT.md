# Mission 3 — Security Regression Verification

## 1. Review Result

The Mission 2 changes reviewed here are consistent with their intended security design at source level. The Admin role is protected from client profile updates, QR room details are returned through a narrow public callable, anonymous announcement reads are audience-limited, and receipt allocation is delegated to an Admin-authorized transaction. Runtime security behavior remains unverified because the local Firebase emulators are unavailable.

One small input-validation defect was corrected: a room identifier containing `/` could reach Firestore document-path construction. `getPublicRoomDetails` now rejects that identifier as `invalid-argument`.

## 2. Security Scenarios

| Scenario | Expected | Actual | Status |
|---|---|---|---|
| Normal user changes own role | Denied | `users.role` is protected by Firestore Rules | Static verified; emulator blocked |
| Normal user changes another user's role | Denied | Client role changes are denied by Rules | Static verified; emulator blocked |
| Unauthorized role grant | Denied | Admin privilege is checked from the user profile in callable authorization; client writes cannot change `role` | Static verified; emulator blocked |
| Permitted profile update | Allowed for permitted fields | Rules retain allowed profile updates outside protected fields | Static verified; emulator blocked |
| Legitimate Admin operation | Allowed through authorized callable | Callable authorization requires a signed-in Admin profile; existing Admin client uses callables for protected operations | Static verified; emulator blocked |
| Anonymous QR room request | Sanitized room summary only | Callable response allowlist is `roomNumber`, `capacity`, and `status`; anonymous direct room reads remain denied | Static verified; emulator blocked |
| QR response contains personal, financial, or internal data | Must not contain such data | Response projection omits tenant and internal fields; regression test asserts the exact response keys using sentinel data | Test added; emulator blocked |
| Invalid QR room identifier | Safe client error | Empty or slash-containing IDs are rejected as `invalid-argument`; missing room is `not-found` | Static verified; test added; emulator blocked |
| Anonymous public/guest announcements | Allowed | Rules permit only public and guest audiences to unauthenticated readers | Static verified; emulator blocked |
| Anonymous tenant/admin announcements | Denied | Audience conditions exclude tenant/admin; test covers an admin-audience document | Static verified; test added; emulator blocked |
| Admin receipt allocation | Allowed | Callable checks Admin authorization and allocates in a Firestore transaction | Static verified; emulator blocked |
| Non-Admin or unauthenticated receipt allocation | Denied | Callable authorization rejects missing/non-Admin callers | Static verified; emulator blocked |
| Concurrent receipt allocation | Unique numbers | Shared counter is read and incremented transactionally; test covers concurrent requests | Test added; emulator blocked |
| Receipt allocation preserves payment data | Existing receipt workflow and bill values preserved | Callable updates receipt number fields; regression assertion checks tenant, amount, late fee, and status | Test added; emulator blocked |

## 3. Verification Results

- **Unit tested:** Node unit suite passed, 23/23 tests.
- **Static verified:** `node --check functions/index.js` and `node --check functions/emulator.integration.test.js` passed.
- **Static verified:** `git diff --check` passed for the relevant Mission 2/3 paths.
- **Blocked:** Dart formatting and analysis. The `dart.exe` command was not on PATH; invoking the configured `dart` launcher produced no output within the bounded 10-second attempt and was stopped. No SDK files were changed.
- **Emulator verified:** None. No Mission 3 emulator scenarios were run.
- **Not verified:** Callable authorization, Firestore Rules behavior, receipt transaction concurrency, and sanitized callable responses at runtime.

### Emulator availability

The workspace has Firebase Emulator configuration, but local emulator artifacts were absent from the checked in-workspace locations and Auth, Firestore, and Functions ports (`9099`, `8080`, and `5001`) were not listening. Per instructions, emulator startup and downloads were not attempted.

## 4. Defects Found

- **Fixed:** Slash-containing room IDs were not explicitly rejected before constructing a Firestore document path in the public room callable. The callable now returns a structured `invalid-argument` error, and the integration test covers slash IDs, empty IDs, and missing rooms.
- No other confirmed defect was established during this focused source review. Integration behaviors remain unverified rather than assumed correct.

## 5. Files Modified

Mission 3 changes:

- `functions/index.js` — reject malformed slash-containing room identifiers in the public room callable.
- `functions/emulator.integration.test.js` — add focused regression assertions for QR identifier/data sanitization, admin-only announcement audience behavior, and receipt data preservation.
- `docs/deployment/MISSION_3_SECURITY_VERIFICATION_REPORT.md` — this report.

`functions/index.js` and `functions/emulator.integration.test.js` already contained Mission 2 work before this mission. The changes above are the focused Mission 3 additions; other pre-existing working-tree changes were preserved.

## 6. Deployment Readiness

The fixes are **not yet sufficiently runtime-verified** for deployment approval. Source review, unit tests, syntax checks, and diff checks support the design, but the new Firestore Rules and callable integration scenarios have not run against local emulators. The intended Development/Staging Firebase project is also still unidentified.

## 7. Remaining Blockers

1. Resolve and confirm the intended Development/Staging Firebase project ID and ensure it is distinct from Production.
2. Make the existing local emulator binaries available, then run the focused integration and Rules tests without connecting to a hosted project.
3. Complete Dart formatting and analysis when the local Dart launcher responds reliably.
4. Firebase Console Authentication configuration and hosted behavior remain outside this local verification.

## 8. Next Mission

Run the focused Mission 3 emulator security suite against locally available Auth, Firestore, and Functions emulators after the owner confirms the Development/Staging project identity. Do not deploy as part of that verification.

**Safety:** No Firebase deployment, hosted Firebase operation, live data access, account operation, or emulator download occurred during this mission.
