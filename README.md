# DormEase

A web-based smart dormitory management system for a ladies' dormitory in the Philippines, built for **IT ELEC01: Advanced Web Development**.

> A simpler, smarter way to run a dormitory.

---

## 📖 Start Here

New to this repo, or coming back after a break? Read in this order:

1. [`docs/BLUEPRINT.md`](docs/BLUEPRINT.md) — what DormEase is, the 5 core features, and key rules
2. [`docs/ROADMAP.md`](docs/ROADMAP.md) — where we are, what's next, sprint by sprint
3. [`docs/CHECKLIST.md`](docs/CHECKLIST.md) — the living to-do list, check things off as you go
4. [`docs/DESIGN_SYSTEM.md`](docs/DESIGN_SYSTEM.md) — colors, terminology rules, and the full screen inventory
5. [`database/schema.sql`](database/schema.sql) — the database structure reference (convert to Laravel migrations, see below)

**Rule of thumb: update these files as you go instead of creating new documents.** That's the whole point of this repo — one place, always current, no more "which version is the latest" confusion.

---

## 🧱 Tech Stack

| Layer | Choice | Notes |
|---|---|---|
| Frontend | React (via Inertia.js) | No separate API needed — Inertia connects Laravel routes directly to React pages |
| Backend | Laravel | Handles routing, controllers, auth, and business logic |
| Database | MySQL | Laravel's built-in Eloquent ORM + migrations make this straightforward |
| Hosting | *(fill in once decided — Render or Railway both support Laravel + MySQL)* | |

**Why this combo:** Laravel + Inertia.js + React means ONE project, not two. You get Laravel's routing/controllers/auth on the backend, and React for the actual pages — no separate API layer, no CORS setup, no juggling two servers during development.

### Getting Started (run these once, in order)

```bash
# 1. Create a new Laravel project
composer create-project laravel/laravel dormease
cd dormease

# 2. Install Laravel Breeze with the React + Inertia starter kit
# (this sets up auth scaffolding AND wires up React + Inertia for you)
composer require laravel/breeze --dev
php artisan breeze:install react

# 3. Install JS dependencies
npm install

# 4. Set up your .env file with database credentials
cp .env.example .env
php artisan key:generate
# then edit .env: DB_DATABASE, DB_USERNAME, DB_PASSWORD

# 5. Recreate the schema as Laravel migrations (see note below)
#    Use database/schema.sql as your field-by-field reference

# 6. Run the dev servers (two terminals)
php artisan serve       # backend, http://localhost:8000
npm run dev              # Vite dev server for React/assets
```

**Important note on the database:** `database/schema.sql` in this repo describes the final structure, but in Laravel you should recreate these tables as **migrations** (`php artisan make:migration create_rooms_table`, etc.) rather than running the raw SQL file directly. This is the standard Laravel way, keeps your schema version-controlled alongside your code, and is very likely part of how you'll be graded — use `schema.sql` as your reference for field names/types while writing each migration.

---

## 👥 Group

| Name | Role | Module(s) owned |
|---|---|---|
|Dominguez | Project Leader | |
|Eugenio | Lead Programmer | |
|Peralta | Programmer (Back-End) | |
|Eugenio | Programmer (Front-End) | |
|Dominguez  | UI/UX Designer | |
|Bulwag | System Analyst / Documentation Head | |
|Alaba | Quality Assurance / Tester | |

---

## 📁 Repo Structure

```
dormease-repo/
├── README.md              ← you are here
├── docs/
│   ├── BLUEPRINT.md        ← project overview, features, rules
│   ├── ROADMAP.md          ← sprint plan, current phase
│   ├── CHECKLIST.md        ← living to-do list
│   └── DESIGN_SYSTEM.md    ← colors, screen inventory, terminology
└── database/
    └── schema.sql          ← schema reference (convert to Laravel migrations)
```

As development starts, your actual Laravel project (`app/`, `routes/`, `resources/js/`, `database/migrations/`, etc.) can live alongside these `docs/` and `database/` folders in the same repo, or you can put this repo's contents inside your Laravel project root — whichever your group finds easier to manage.
