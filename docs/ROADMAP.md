# DormEase — Roadmap

**Update the status column as you go.** This file should always reflect where the project actually is — don't let it go stale.

## Phase Status

| Phase | Status | Notes |
|---|---|---|
| Client validation, proposal | ✅ Done | |
| Wireframes + ERD | ✅ Done | See `database/schema.sql` |
| Hi-fi UI design (all screens) | ✅ Done | ~35 screens across Admin + Resident sides |
| Tech stack decided | ✅ Done | Laravel + Inertia.js + React + MySQL |
| **Convert schema.sql into Laravel migrations** | ✅ **Next** | See step-by-step below — do NOT run schema.sql directly |
| Sprint 1: Auth & Accounts | ⬜ Upcoming | Login, roles, First-Login flow, password reset |
| Sprint 2: Rooms & Residents | ⬜ Upcoming | CRUD for both, bed-space tracking |
| Sprint 3: Payments | ⬜ Upcoming | GCash + Cash flows, verify/reject |
| Sprint 4: Maintenance + AI | ⬜ Upcoming | Kanban, rule-based category matching, QR flow |
| Sprint 5: Staff + Announcements | ⬜ Upcoming | Staff module, announcements, notifications |
| Integration & testing | ⬜ Upcoming | Test on real phone browsers, not just desktop |
| Documentation | ⬜ Upcoming | SRS, user manuals, diagrams |
| Deployment | ⬜ Upcoming | Host on Render or Railway |
| Final polish + defense prep | ⬜ Upcoming | Rehearse, prep the rule-based AI explanation |

## Right Now: Converting schema.sql into Laravel Migrations

Laravel doesn't run raw `.sql` files as part of normal workflow — instead, each table becomes a **migration file** (PHP code that describes the table), which Laravel then runs for you. This keeps your database structure version-controlled alongside your code, and is the standard, expected approach when using Laravel.

**Step-by-step:**

1. Make sure your `.env` file has your database credentials set (`DB_DATABASE=dormease`, `DB_USERNAME`, `DB_PASSWORD`) and that a MySQL database named `dormease` exists (create it in phpMyAdmin/MySQL Workbench, or via `mysql -u root -p -e "CREATE DATABASE dormease;"`).

2. Generate a migration file for each table, in this order (order matters because of foreign keys):
   ```bash
   php artisan make:migration create_users_table
   php artisan make:migration create_rooms_table
   php artisan make:migration create_resident_profiles_table
   php artisan make:migration create_payments_table
   php artisan make:migration create_maintenance_requests_table
   php artisan make:migration create_announcements_table
   ```

3. Open each generated file (in `database/migrations/`) and fill in the `up()` method using `database/schema.sql` in this repo as your field-by-field reference (column names, types, nullable, defaults, foreign keys).

4. Once all 6 migrations are written, run:
   ```bash
   php artisan migrate
   ```
   This creates all the actual tables in your MySQL database in one go.

5. If you make a mistake and need to start over during development:
   ```bash
   php artisan migrate:fresh
   ```
   This drops all tables and re-runs every migration from scratch — safe to use while developing, **never run this against real/graded data**.

Once migrations are done, move to Sprint 1 (Auth & Accounts) below.

## Suggested Timeline (adjust to your actual term dates)

| Week | Focus |
|---|---|
| 1 | Migrations done, Laravel project running locally |
| 2-3 | Sprint 1: Auth & Accounts |
| 4-5 | Sprint 2: Rooms & Residents |
| 6-7 | Sprint 3: Payments |
| 8-9 | Sprint 4: Maintenance + AI |
| 10 | Sprint 5: Staff + Announcements |
| 11 | Integration pass — connect all modules |
| 12 | QA/testing |
| 13 | Documentation + deployment |
| 14 | Final polish, rehearsal, defense |

## Scope Discipline

- **1 feature done well > 4 features done poorly.** Stick to the 5 core features + account management. Don't add scope mid-project.
- **Rule-based AI first.** Don't attempt a real ML model unless the 5 core features are already fully working and there's time left over.
- **Test on an actual phone browser early** — don't wait until the end to discover mobile layout bugs.
