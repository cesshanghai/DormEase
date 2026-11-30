# Release Candidate Validation — 2026-11-24

Executed locally from the assembled candidate; no Firebase service was contacted.

| Check | Result | Evidence |
|---|---|---|
| `npm.cmd --prefix release-candidate/live-admin-rc-2026-11-24/functions run test:unit` | PASS | 45 tests passed, 0 failed. Includes authorization, billing/date policy, payment allocation, receipt sequence, room/bed integrity, lifecycle and onboarding unit cases. |
| `node --check release-candidate/live-admin-rc-2026-11-24/functions/index.js` | PASS | No syntax errors. |
| `node --check functions/emulator.integration.test.js` | PASS | Workspace-only integration test source syntax check; test was not executed or copied into the candidate. |
| Candidate config/lock/source contract check | PASS | Functions and Rules paths, Host-only config, output path, project alias, Node 22 lock dependencies, required modules, and source Rules copy matched. |
| Build/deploy script scope and confirmation gates | PASS | Build uses Admin entry point and Live confirmation; deploy scripts are component-only, target `dormease-1e968`, require typed confirmation, and Hosting checks the artifact first. |
| Candidate package exclusion scan | PASS | Archive allowlist excludes `.dart_tool`, `node_modules`, emulator integration test fixture source, QA exports/config, debug logs, and credential files. |
| `git diff --check` | PASS | Existing generated platform files emitted line-ending normalization warnings only. |
| Flutter build / Dart tests / analysis | BLOCKED / NOT RUN | Five Dart processes were already confirmed active in the immediately prior mission; ownership inspection was denied. No competing Dart/Flutter process was started. |
| Firestore Rules emulator integration | NOT RUN | No emulator was started. Run only with the isolated validation config and `demo-dormease-rc-validation`. |
| Live access / deployment | NOT RUN | Prohibited for this mission. |

No test report asserts a successful Admin Web build. The RC `index.html` does not exist yet.
