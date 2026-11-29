# DormEase Demo Fallback Plan

Stay within the local synthetic-data setup. Never switch to production Firebase as an emergency workaround.

## 1. Flutter application fails to launch

1. Stop repeated builds or environment repair during the presentation.
2. Use prepared screenshots captured from a safe test environment and identify them as screenshots, not a live run.
3. Walk through the relevant source screen and its service call, then show unit-test evidence where available.
4. State which platform build or runtime path did not run successfully.

## 2. Firebase Emulator fails

1. Do not launch without the emulator defines and do not point the app at its normal configured Firebase project.
2. Demonstrate static screens with prepared screenshots, then use the code walkthrough for protected writes, rules, and test cases.
3. Explain that emulator integration is blocked by the local environment and that callable/Firestore runtime behavior is not being claimed as verified.

## 3. Admin app works but Tenant app does not

1. Complete the Admin portion that is working.
2. Show prepared Tenant screenshots, then walk through the Tenant entrypoint, access gate, Home, History, Announcements, and Profile source.
3. Explain that the Tenant interactive session could not be demonstrated live. Do not use an Admin account to imply Tenant access.

## 4. Internet connection is unavailable

1. If local emulators and apps are already running, continue only if they remain healthy; do not assume every dependency is offline-capable.
2. Otherwise use screenshots, local source, and already-available test output.
3. Do not attempt hosted email, Cloudinary upload, or live Firebase access without connectivity and safe test configuration.
4. Prepare screenshots of Dashboard, Rooms, Guest Application, lifecycle actions, Payments, Maintenance, Announcements, and Tenant screens in advance. Label their capture date and environment.

## 5. Authentication fails

1. Confirm which app and synthetic role are being used and whether emulator routing is enabled.
2. Check that the Auth emulator and synthetic account are available. Do not bypass profile, role, or lifecycle gates by directly editing documents.
3. If local password action output is unavailable, skip the login demonstration and show the onboarding status/source flow.
4. State that authentication was not demonstrated rather than claiming a successful login.

## 6. A feature unexpectedly fails

1. Pause, describe the observed behavior neutrally, and avoid repeatedly clicking a write action that may duplicate an operation.
2. Return to the last known working screen or continue to the next demonstration section.
3. Use a prepared screenshot, a source walkthrough, or relevant unit-test output as supporting evidence, clearly labeled by evidence type.
4. Do not modify production data or configuration to force a result.

## Evidence fallback order

1. **Screenshot fallback:** prepared, synthetic, accurately labeled images of the actual UI.
2. **Code walkthrough:** point to the implementation and explain the validation path without implying it was executed live.
3. **Static architecture explanation:** describe the Admin/Tenant entrypoints, Firebase services, callable operations, and rules as implemented.
4. **Test evidence:** show actual unit-test output; identify pure helper tests separately from emulator integration tests.
5. **Disclosure:** state what failed and what remains unverified in one sentence, then continue confidently with verified material.
