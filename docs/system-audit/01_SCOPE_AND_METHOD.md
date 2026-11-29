# Scope and Method

## Authorized boundary

The inspection began with the working directory confirmed as `C:\Dev\DORM_EASE\DormEase-App`; `pubspec.yaml` exists there. Inspection and documentation are confined to that project. `DormEase-Web`, sibling projects, and parent-directory contents were not accessed. The attachment path was not read because it is outside the authorized project boundary; the user-provided in-message requirements governed the work.

The project root does not contain an `admin/` directory. Administrator functionality found under `lib/admin/` is Flutter application source. A separate Admin Web application is therefore **not verified** by evidence in this workspace. No comparison to another project is made.

## Method

- Mapped tracked-looking project files with `rg --files`, excluding generated/dependency directories.
- Read relevant Flutter entry points, core auth/data/model/service code, tenant/admin modules, Firestore rules, Functions source, Firebase configuration metadata, Android manifests/build declarations, and dependency manifests.
- Followed calls from screens to services and services to Firebase rules/Functions where source was available.
- Treated comments, README architecture, and configured URLs as claims rather than proof of deployed behavior.
- Avoided printing credentials or configuration secrets. Firebase and Cloudinary configuration values are not reproduced here.

## Verification limits

This is static source review. It does not establish deployed Firestore rules or Functions, remote database contents, actual service account permissions, successful uploads, current Gradle/build behavior, or emulator behavior. No Flutter commands or automated tests were run. External API implementation details are documented only where visible in source and marked unverified operationally.

## Evidence labels

- **Observed:** directly present in checked-in source/configuration.
- **Inferred:** follows from source interaction, such as a client request denied by checked-in rules.
- **Unverified:** depends on deployed configuration, credentials, or external services unavailable in the authorized workspace.
