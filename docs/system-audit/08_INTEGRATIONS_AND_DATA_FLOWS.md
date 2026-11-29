# Integrations and Data Flows

## Firebase

Flutter initializes Firebase through `DefaultFirebaseOptions.currentPlatform`. Firebase Auth handles identity. Firestore stores app records and exposes streams; checked-in `firestore.rules` define authorization. Callable Functions provide tenant password reset. Project IDs/configuration values are intentionally omitted from this report.

## Image uploads

Tenant proof and maintenance photos, plus admin manual-payment receipt images, use `CloudinaryService.uploadImage`. Source sends multipart image bytes to Cloudinary's unsigned image-upload endpoint and stores the returned secure URL in Firestore. The account, preset restrictions, retention, size/MIME enforcement, and deletion are unverified. Do not treat client-side configuration as a secret boundary.

## Address lookup

`PsgcService` calls the PSGC public API for province/city/barangay choices and caches results in memory. This is an external dependency; runtime availability, data freshness, and privacy characteristics were not tested.

## PDF / printing

`pdf` and `printing` are present for receipt generation/printing. Receipt numbering involves Firestore counter writes, which are likely denied by the checked-in rules. Browser-specific PNG download helper exists under `lib/admin/`.

## Web hosting and platform config

`firebase.json` configures Functions source, Firestore rules, and Hosting output under `build/web`, and points Android registration metadata to the app Firebase configuration file. This indicates intended Firebase Hosting usage but does not prove any deployment. Android manifest includes internet and camera permissions. No external SQL endpoint is configured in the inspected Flutter services.

## Cross-component integration

Tenant and admin UI use the same `Db` service and Firebase collections; role-specific access is enforced by Firestore rules. The admin UI and tenant UI are co-located Flutter components, not separate backend clients with independently verified contracts. Cross-application synchronization is through Firestore snapshots and writes.
