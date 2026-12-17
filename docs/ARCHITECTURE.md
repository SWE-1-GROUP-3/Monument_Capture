# Monument Capture: Architecture and Design

Group 3 · CS-GY 6063 Software Engineering I, Section 12 · Final release `v1.0-final`

This document describes the design as it is in the final code (the same content as section 5 of the final report). File names are
given so each part can be checked against the repository.

## 1. Goals and constraints

- **Fair play without trusting the browser.** A web browser can't prove where
  a player is, so the server decides everything it can (distance, timing,
  roles, holds) and a moderator's photo review establishes presence.
- **Exactly one holder per monument**, even when moderators approve at the
  same instant.
- **Small team, one shared backend.** Five people had to build on one database
  and ship a live build each sprint.
- **Runs anywhere for a demo.** A grader or teammate must be able to run the
  whole game with no accounts or keys (local demo mode).

## 2. System overview

```
 Browser (Expo web app, React Native + TypeScript)
   │  screens: mobile/app/*.tsx
   │  game actions: mobile/src/backend/game.ts, reports.ts
   │
   ├── EXPO_PUBLIC_BACKEND=local ──► mobile/src/demo/  (rules + seed + browser storage)
   │
   └── EXPO_PUBLIC_BACKEND=supabase
         │  supabase-js with the publishable key
         ▼
   Supabase (hosted)
     ├── Auth: email + password accounts
     ├── Postgres 16 + PostGIS
     │     tables are read-only to the browser (grants + row-level security)
     │     every write is a SECURITY DEFINER function called with rpc()
     └── Storage: private "capture-photos" bucket (JPEG, 5 MiB, no overwrite)

 GitHub Actions: CI on every PR (app tests + database tests);
                 deploy to GitHub Pages on every push to main
```

| Layer | Technology | Where |
|---|---|---|
| Client | Expo 58, React Native 0.88 for web, Expo Router, TypeScript | `mobile/app/`, `mobile/src/` |
| Map | Leaflet / react-leaflet (web), react-native-maps (native) | `mobile/src/components/map/` |
| Backend | Supabase: Postgres + PostGIS, Auth, Storage | `supabase/migrations/` |
| Tests | Vitest + Testing Library; pgTAP; shell concurrency scripts | `mobile/src/**/*.test.ts(x)`, `supabase/tests/`, `supabase/local/` |
| Delivery | GitHub Actions, GitHub Pages | `.github/workflows/` |

## 3. Client design

**Screens** (`mobile/app/`, Expo Router):

| Route | Screen | Who |
|---|---|---|
| `/` (`index.tsx`) | Game home: map, monument sheets, history, records, queue | everyone signed in |
| `/login` | Sign in and sign up (local mode: tap a demo account) | signed out |
| `/capture` | Location check, photo, submit; restores an unfinished draft | players |
| `/monuments/[monumentId]` | Monument details: holder, countdown, pending count | everyone |
| `/review/[id]` | Approve or reject one capture | moderators |
| `/manage-monument/[id]` | Create, edit, deactivate a monument; end a hold early | moderators |

Moderator screens are wrapped in `RequireUser role="moderator"`
(`mobile/src/components/RequireUser.tsx`). This is a convenience only: the
server checks the role again on every call.

**One gateway for game actions.** Screens never call Supabase directly.
`mobile/src/backend/game.ts` exposes one function per action (start, cancel,
submit, decide, save monument, set active, release hold). In Supabase mode each
is one `rpc()` call; in local mode it runs the same rules in
`mobile/src/demo/rules.ts`. Every function returns `{ ok: true, ... }` or
`{ ok: false, message }`, and server refusal codes are turned into plain
messages in one place, so every screen handles errors the same way.

**One state store.** `mobile/src/demo/store.ts` holds the game state the
screens read with `useDemoState()`. In Supabase mode it is filled from the
server by `get_game_state()` (`mobile/src/backend/mapSync.ts`,
`serverMap.ts`) and re-read after every action; the client never computes a
hold or a status itself.

**Capture drafts.** An unfinished photo is kept in browser storage, keyed by
player and capture, so a refresh or navigation doesn't lose it
(`mobile/src/demo/storage*.ts`, `captureDraft` tests). Submission takes a fresh
GPS fix (`mobile/src/location/`), and the app refuses fixes more than 2 minutes
old before the server checks again.

## 4. Data model

All in `supabase/migrations/20261117230100_core_schema.sql` plus later
migrations.

| Table | Key columns | Notes |
|---|---|---|
| `profiles` | `id` (= auth user), `display_name`, `role` (`player` / `moderator`) | Created by a trigger on sign-up; always `player`. |
| `monuments` | `name`, `latitude`, `longitude`, `location` (PostGIS, generated), `capture_radius_m` (10 to 500, default 100), `active`, `is_test` | Deactivated, never deleted, so history stays intact. Seeded with 15 NYC monuments and 5 campus test monuments. |
| `captures` | `monument_id`, `player_id`, `status` (`in_progress` / `pending` / `approved` / `rejected`), reported position and accuracy, server-computed `distance_m`, `flags`, `photo_path`, `submitted_at` | Partial unique indexes: one unfinished capture per player, one pending capture per player per monument. |
| `capture_reviews` | `capture_id` (unique), `decision`, `reason`, `moderator_id` or `decided_by_system`, `locked_until`, `released_at/by/reason` | An approval carries `locked_until`; a rejection needs a reason (3+ characters). |
| `game_settings` | lock duration (60 min), max GPS accuracy (50 m), GPS fix age (10 min), flag thresholds | One row; testers shorten the lock with one `update`. |

Entity-relationship diagram (GitHub renders it; `||` one, `o|` zero or one, `o{` zero or many):

```mermaid
erDiagram
    AUTH_USERS ||--|| PROFILES : "has"
    PROFILES ||--o{ CAPTURES : "submits"
    MONUMENTS ||--o{ CAPTURES : "captured at"
    CAPTURES ||--o| CAPTURE_REVIEWS : "decided by"
    PROFILES |o--o{ CAPTURE_REVIEWS : "reviews (null if system)"
    PROFILES |o--o{ CAPTURE_REVIEWS : "ends hold early"

    AUTH_USERS {
        uuid id PK
        text email
    }
    PROFILES {
        uuid id PK "FK to auth.users"
        text display_name
        app_role role "player or moderator"
        timestamptz created_at
    }
    MONUMENTS {
        uuid id PK
        text slug UK
        text name
        text neighborhood
        text description
        float latitude
        float longitude
        geography location "generated"
        int capture_radius_m "10 to 500"
        bool active
        bool is_test
    }
    CAPTURES {
        uuid id PK
        uuid monument_id FK
        uuid player_id FK
        capture_status status
        float reported_latitude
        float reported_longitude
        float reported_accuracy_m
        float distance_m "server computed"
        text_array flags
        text photo_path
        timestamptz started_at
        timestamptz submitted_at
    }
    CAPTURE_REVIEWS {
        uuid id PK
        uuid capture_id FK "unique"
        uuid monument_id FK
        uuid moderator_id FK "nullable"
        bool decided_by_system
        review_decision decision
        text reason
        timestamptz reviewed_at
        timestamptz locked_until
        timestamptz released_at
        uuid released_by FK
        text release_reason
    }
    GAME_SETTINGS {
        interval lock_duration
        float max_accuracy_m
        interval in_progress_ttl
        float impossible_travel_kmh
        float impossible_travel_min_m
        float exact_pin_m
    }
```

**Hold status is derived, never stored.** A monument is held while an approved
review's `locked_until` is in the future by the database clock. Nothing has to
"expire" a hold.

**One holder is a database rule.** The exclusion constraint
`one_holder_at_a_time` on `capture_reviews` forbids two approved reviews of the
same monument with overlapping lock periods. No code path can break it.

## 5. Server functions (the API)

Every write is a `public` function, `security definer`, `search_path = ''`,
executable by `authenticated` only. Identity always comes from `auth.uid()`.

| Function | What it does | Migration |
|---|---|---|
| `get_game_state()`, `get_map()` | Monuments, current holders, countdowns by the server clock, pending counts, the caller's own captures, the moderator queue | `..._get_map.sql`, `..._pending_counts.sql` |
| `start_capture(monument, lat, lng, accuracy)` | Checks active, unheld, accuracy and distance (PostGIS); records moderator flags (impossible travel, repeated position, exact pin) | `..._start_capture.sql` |
| `cancel_capture(id)` | Cancels the caller's unfinished capture | `..._start_capture.sql` |
| `submit_capture(id, lat, lng, accuracy, fix_time)` | Requires the uploaded photo and a fresh, accurate, in-range fix on an active, unheld monument; idempotent on retry | `..._capture_submission_recovery.sql` |
| `decide_capture(id, decision, reason)` | Moderator only. Approve starts the hold and rejects every other pending capture of that monument as a system decision, in one transaction; refused on inactive monuments; rejection needs a reason | `..._decide_capture.sql`, `..._competing_captures.sql` |
| `save_monument(...)`, `set_monument_active(id, active)` | Moderator only. Create, edit, deactivate with validation | `..._manage_monuments.sql` |
| `release_hold(monument, reason)` | Moderator only. Ends the current hold now; the approval stays in history | `..._release_hold.sql` |
| `get_approved_visit_report(monument, from, to)` | Moderator only. Approved visits per monument for a New York date range, zeros included | `..._approved_visit_report.sql` |
| `get_hold_time_leaderboard()` | Top 10 players by total approved hold time | `..._hold_time_leaderboard.sql` |

Functions that change a monument's hold lock the monument row first, so an
approval, a submission and a release on the same monument queue up instead of
interleaving.

## 6. Security

- **Read-only tables.** The browser role has `select` only, filtered by
  row-level security (`..._security.sql`): players see their own captures,
  moderators see all. `..._no_auto_expose.sql` stops new tables being exposed
  by default.
- **Roles on the server.** `private.is_moderator()` is checked inside every
  moderator function, which returns `not_a_moderator` otherwise. New accounts
  are always players; only someone with database access can promote one
  (`supabase/scripts/make_moderator.sql`). This fixed the Sprint 3 feedback
  "moderator role bypass".
- **Photos.** Private bucket, signed short-lived URLs, upload only to the
  caller's own unfinished capture path, no update or delete policy, so
  evidence can't be swapped.
- **Secrets.** Only the project URL and publishable key are in the repo
  (`mobile/.env.example`, the deploy workflow). They are public by design.
- **Location limits.** A browser position can be faked. The server check stops
  casual tampering; flags and the moderator's photo review are the real check.

## 7. Key flows

**Capture to hold**

1. Player opens a monument and checks location; the app calls `start_capture`.
   The server computes distance and creates an `in_progress` capture.
2. Player takes or picks a JPEG (≤ 5 MiB). The draft is saved locally.
3. Submit: upload to Storage once, take a fresh GPS fix, call `submit_capture`.
   The server re-checks everything and sets the capture to `pending`.
4. Moderator opens the queue (oldest first) and approves: in one transaction
   the review is written with `locked_until = now() + lock_duration`, and every
   other pending capture of that monument is rejected by the system with a
   reason. The exclusion constraint guarantees one holder.
5. Every client re-reads `get_game_state()`: the map shows the holder and
   countdown; the losing players see "Rejected by system" and why.

**Ending a hold early.** A moderator calls `release_hold` with a reason; the
lock ends now and the monument is free again; the player sees the reason.

## 8. Testing strategy

- **Database (pgTAP, 14 files, 286 tests):** constraints, RLS and grants,
  every function's happy path and refusals, role checks. Three concurrency
  scripts fire many sessions at once: 12 simultaneous approvals give exactly 1
  holder and 11 automatic rejections; 12 simultaneous submission retries give
  exactly 1 pending capture.
- **App (Vitest, 29 files, 254 tests):** rules, proximity, map data, auth,
  capture recovery and photo validation, reports, key components.
- **CI:** `.github/workflows/ci.yml` runs both on every PR. The team rule
  (CONTRIBUTING.md) is that a PR merges only with green CI and one approval. The deploy workflow runs the app tests again
  before publishing.
- **Manual:** the full loop on the live site with Chrome's location override.
  Real-device camera and GPS were not fully tested (see the backlog).

## 9. History of the design

| Sprint | Architecture |
|---|---|
| 1–2 | Planned Spring Boot API on AWS with a React Native client. `backend/` is that skeleton (health endpoint and test). |
| 3 | Browser-only prototype: all rules in the client with one-tap demo accounts. Feedback: moderator role bypass, missing scrum reports. |
| 4 | Moved to Supabase so five people could build on one database with auth and storage included. Rules moved into Postgres functions, RLS, real sign-up. The browser prototype became **local demo mode**. |
| 5 | Competing captures, pending counts, fresh-GPS submission and draft recovery, reports and leaderboard, history filters. |

Decisions kept from the sprints:

- **Logic in the database, not the client:** a modified client can't fake a
  distance, a role or a hold. Trade-off: more SQL, covered by pgTAP.
- **Reject competing captures instead of queueing them,** so players aren't
  left waiting an unknown time.
- **System decisions are reviews with no moderator** (`decided_by_system`), not
  a fake account; constraints ensure the system only ever rejects.
- **Ending a hold early keeps the approval** in history instead of overturning it.
- **GPS fixes up to 2 minutes old are accepted by the app** because real and
  emulated devices stamp fixes slightly early; the server limit is 10 minutes.
