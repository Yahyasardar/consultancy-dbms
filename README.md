# Study Abroad & Education Consultancy Management System

CS 341 Database Systems · IBA Karachi · Fall 2026
Abdullah Siraj Khan (31684) · Muhammad Yahya (29352)

An OLTP database (PostgreSQL) that tracks the full admission lifecycle of an
international student, with a web app on top for counselors, processing
officers, administrators and students. All business rules (BR1–BR8 from
Milestone 1) are enforced **inside the database** by constraints and
triggers, so they hold no matter which client writes the data.

## Project layout

| Path | What it contains |
|---|---|
| `sql/01_schema.sql` | The 10 tables, primary/foreign keys, CHECK and UNIQUE constraints, indexes |
| `sql/02_functions_triggers.sql` | Triggers and functions enforcing BR2–BR8, login helpers (bcrypt via pgcrypto) |
| `sql/03_views.sql` | Reporting views: application overview, expiring documents, pending conditions, upcoming deadlines, counselor conversion, stage durations, finance |
| `sql/04_seed.sql` | Demo data: 6 staff, 7 universities, 12 programs, 18 intakes, 14 students, ~50 documents, 16 applications at every stage |
| `sql/05_queries.sql` | 15 sample queries, one per use case (joins, aggregates, subqueries, window functions) |
| `sql/06_rule_tests.sql` | 36 automated tests that try to break each business rule (run inside a rolled-back transaction) |
| `sql/07_procedures.sql` | 12 stored procedures for the admission workflow (`sp_create_application`, `sp_change_status`, `sp_record_deposit`, ...) |
| `sql/07_procedure_tests.sql` | 34 tests for the stored procedures |
| `sql/database_full.sql` | Everything (schema, triggers, views, procedures, demo data) in one script for `psql -f` or pgAdmin. Generated: edit the numbered files, then run `npm run db:bundle` (`db:setup` also regenerates it) |
| `src/`, `views/`, `public/` | Node.js + Express + EJS web app (raw SQL with `pg`, no ORM) |
| `scripts/setup-db.js` | Creates the database, loads files 01–04 and 07, and runs both test files |

## How the business rules are enforced

| Rule | Where |
|---|---|
| **BR1** Profile first | `NOT NULL` on name, email, phone, qualification; CHECKs on score ranges per test type |
| **BR2** One application per intake | `UNIQUE (student_id, intake_id)` + friendly trigger message; closed intakes reject new applications |
| **BR3** Fixed status order | `fn_is_valid_transition()` lists every allowed move; the update trigger rejects anything else (no skipping, terminal states are final) |
| **BR4** Handoff | Only the owning counselor (or admin) can hand a Draft over, and must assign an active processing officer. After handoff only the assigned officer or an admin can change the status |
| **BR5** Document checks | Submission needs every required document attached and verified; Submitted / Visa Filed are blocked if any attached document is expired; expired documents cannot be verified; `v_expiring_documents` flags documents expiring within 30 days |
| **BR6** Offer conditions | Conditions can only be added/resolved while the application is a Conditional Offer, with a deadline that has not passed; all must be Met or Waived before Unconditional Offer |
| **BR7** Finances | Deposits only from Unconditional Offer onward, only by an admin, never dated in the future; commission only at Enrolled (set to Pending automatically for partner universities) |
| **BR8** History | An AFTER trigger writes every status change (who, when, optional remark) to `application_status_history`, which is append-only |

## Running it

Requirements: PostgreSQL (tested on 18) and Node.js 18+.

1. Copy `.env.example` to `.env` and set `PGPASSWORD` to your local `postgres` password.
2. Install packages and build the database (this also runs the rule tests):
   ```
   npm install
   npm run db:setup
   ```
   Expected output ends with `73 passed, 0 failed`. Re-running `db:setup` resets everything to the demo data.
3. Start the app and open http://localhost:3000
   ```
   npm start
   ```

## Demo accounts (password `password123`)

Anyone can change their own password by clicking their name in the top bar.

| Role | Email |
|---|---|
| Admin | admin@consultancy.test |
| Counselor | bilal@consultancy.test, hira@consultancy.test |
| Processing officer | usman@consultancy.test, zainab@consultancy.test |
| Student | e.g. hamza.sheikh@mail.test, danish.m@mail.test (choose **Student** on the sign-in page) |

## Things worth showing in a demo

- **BR5:** as Usman, open application #13 (Danish) and click **Submitted**. It is blocked because the bank statement expired.
- **BR6:** as Usman, open #4 (Hamza, Toronto) and try **Unconditional Offer**. It is blocked by 2 pending conditions; mark them Met and try again.
- **BR4:** as Bilal, open #8 (Usman Khalid's draft) and hand it over without choosing an officer, then with one.
- **BR7:** as admin, try recording a deposit on a Submitted application.
- **BR8:** every application page shows its full status history; Reports shows average days per stage computed from it.
- **Student view:** sign in as hamza.sheikh@mail.test to see three applications, the pipeline, conditions and expiry warnings.
