# DormEase — Roadmap

**Update the status column as you go.** This file should always reflect where the project actually is — don't let it go stale.

## Phase Status

| Phase | Status | Notes |
|---|---|---|
| Client validation, proposal | ✅ Done | |
| Wireframes + ERD | ✅ Done | See `database/schema.sql` |
| Hi-fi UI design (all screens) | ✅ Done | ~30 screens across Admin + Resident sides |
| **Database setup** | ⬜ **Next** | Run `database/schema.sql` against your chosen DB |
| Project repo & tech stack setup | ⬜ Upcoming | Fill in the stack table in `README.md` |
| Sprint 1: Auth & Accounts | ⬜ Upcoming | Login, roles, First-Login flow, password reset |
| Sprint 2: Rooms & Residents | ⬜ Upcoming | CRUD for both, bed-space tracking |
| Sprint 3: Payments | ⬜ Upcoming | GCash + Cash flows, verify/reject |
| Sprint 4: Maintenance + AI | ⬜ Upcoming | Kanban, rule-based category matching, QR flow |
| Sprint 5: Staff + Announcements | ⬜ Upcoming | Staff module, announcements, notifications |
| Integration & testing | ⬜ Upcoming | Test on real phone browsers, not just desktop |
| Documentation | ⬜ Upcoming | SRS, user manuals, diagrams |
| Deployment | ⬜ Upcoming | Host the site (see hosting suggestions below) |
| Final polish + defense prep | ⬜ Upcoming | Rehearse, prep the rule-based AI explanation |

## Suggested Timeline (adjust to your actual term dates)

| Week | Focus |
|---|---|
| 1 | Database setup, repo/stack finalized |
| 2-3 | Sprint 1: Auth & Accounts |
| 4-5 | Sprint 2: Rooms & Residents |
| 6-7 | Sprint 3: Payments |
| 8-9 | Sprint 4: Maintenance + AI |
| 10 | Sprint 5: Staff + Announcements |
| 11 | Integration pass — connect all modules |
| 12 | QA/testing |
| 13 | Documentation + deployment |
| 14 | Final polish, rehearsal, defense |

## Suggested Tech Stack (fill in `README.md` once decided)

| Layer | Suggestion | Why |
|---|---|---|
| Frontend | Bootstrap or Tailwind + vanilla JS (or React if the team knows it) | Fast responsive UI, matches the design system already built |
| Backend | Node.js + Express, or PHP (Laravel) | Pick whichever the team already knows best |
| Database | MySQL | Matches `schema.sql`, relational data fits well |
| Auth | Simple session/JWT auth | Don't build auth from scratch if avoidable |
| Hosting | Render, Railway, or InfinityFree (free tiers) | Easy for a school project |
| QR Codes | `qrcode` npm package (or equivalent) | Just generates an image linking to a room URL |

## Scope Discipline

- **1 feature done well > 4 features done poorly.** Stick to the 5 core features + account management. Don't add scope mid-project.
- **Rule-based AI first.** Don't attempt a real ML model unless the 5 core features are already fully working and there's time left over.
- **Test on an actual phone browser early** — don't wait until the end to discover mobile layout bugs.
