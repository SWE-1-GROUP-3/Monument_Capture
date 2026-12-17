# Monument Capture

A web game where players claim real-world monuments by travelling to them.
A player starts a capture at a monument, photographs it, and a moderator
approves or rejects it. An approved capture locks the monument to that player
for a fixed time; holding monuments is the win condition.

**Play it:** https://swe-1-group-3.github.io/Monument_Capture/
(redeployed automatically on every push to `main`; see "Deployment" below).

**Final release:** [`v1.0-final`](https://github.com/SWE-1-GROUP-3/Monument_Capture/releases/tag/v1.0-final)

**Final presentation:** [Google Slides](https://docs.google.com/presentation/d/1U3VgNsuSc7IVi3zkIOUuW7P7bvJRr3IRwxlux2o7qtA/edit?usp=sharing)

## Project information

| Item | Details |
|---|---|
| Group | Group 3 |
| Course | Software Engineering I |
| Section | I2 |
| Project | Monument Capture |

### Team members

| Member | Primary contribution area |
|---|---|
| Aayush Prranav | Database foundation, photo storage, moderation and integration |
| Bill Feng | Server-backed map and capture-submission recovery |
| Wei-Li Lin | Authentication, account flows and player history |
| Jason Parmar | Capture flow, deployment, reports and leaderboard |
| Yuming Lin | Monument management, holds and competing-capture rules |

Contributors should read [CONTRIBUTING.md](CONTRIBUTING.md) before making a
change; it documents ownership, branches, pull requests and database migrations.

## Layout

| Path | What it is |
|---|---|
| `mobile/` | The app: Expo + React Native + TypeScript, built for the web. (Named `mobile/` for historical reasons.) |
| `supabase/` | The database: migrations, tests, scripts. See [supabase/README.md](supabase/README.md). |
| `backend/` | The original Spring Boot skeleton (health endpoint only). Not used by the Supabase build. |

## Architecture and design

| Component | Responsibility |
|---|---|
| Expo/React Native Web client (`mobile/`) | Login, map, capture, photo, moderation, reports and player-history interfaces |
| Supabase Auth | Player identity and sessions; new accounts start with the player role |
| Supabase Storage | Private evidence-photo storage with type, size and ownership rules |
| PostgreSQL/PostGIS (`supabase/migrations/`) | Monuments, captures, reviews, distance calculations, holds, reports and server time |
| PostgreSQL RPC functions | The only application write path; validates identity, role, location and game state on the server |
| GitHub Actions | Runs type checking and application/database tests, then deploys the web build to GitHub Pages |

The browser calls Supabase Auth, read queries and narrowly scoped RPC functions.
RPC functions apply the game rules transactionally in PostgreSQL; the client
then refreshes server-derived map, queue, history and report views. The original
Spring Boot health-check skeleton remains in `backend/` for project history but
is not part of the final deployed runtime.

Key design decisions:

- **The browser can read, never write.** Tables are read-only to the client
  (grants + row-level security). Every change will go through a Postgres
  function called with `rpc()`, so the client can never assert a distance,
  a status or a lock.
- **The server computes.** Capture distance comes from PostGIS on the server;
  identity comes from `auth.uid()`, never from a client-supplied id.
- **Hold status is derived, not stored.** A monument is held while an approved
  review's `locked_until` is in the future, by the database clock.
- **One holder per monument is a database rule** (an exclusion constraint), so
  two moderators approving at the same instant still produce exactly one holder.
- **Location cannot be verified on the web.** The position is client-asserted;
  the server check stops casual tampering, and presence is established by the
  moderator's photo review (and, later, the server-issued challenge).

## Final product backlog and traceability

`Done` means the implementation and automated tests are in the final repository.
Items whose hosted-database deployment still needs confirmation are identified
separately rather than being represented as fully deployed.

| Story / capability | Owner | Final status | Traceability |
|---|---|---|---|
| Database schema, seed monuments, row-level security and one-holder constraint | Aayush | Done | [foundation commit](https://github.com/SWE-1-GROUP-3/Monument_Capture/commit/39d555b) |
| US-01: real sign-up, login and automatic player profile | Wei-Li | Done | [PR #8](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/8) |
| US-02: map reads monuments, holds and server time | Bill | Done | [PR #9](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/9) |
| US-05: start/cancel capture with distance and accuracy checks | Jason | Done | [PR #10](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/10) |
| US-06/US-09: evidence-photo upload and capture submission | Aayush, Bill | Done | [PR #11](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/11), [PR #15](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/15) |
| US-14: moderator queue with approve/reject rules | Aayush, Yuming | Done | [PR #11](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/11), [PR #13](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/13) |
| Monument management, availability, hold details and early release | Yuming | Done | [PR #12](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/12) |
| Competing-capture rejection and pending counts | Yuming | Done | [PR #13](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/13) |
| Capture recovery with fresh-GPS validation | Bill, Yuming | Done | [PR #15](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/15), [PR #17](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/17) |
| US-20 approved-visit report and hold-time leaderboard | Jason | Code/tests done; hosted migrations need confirmation | [PR #14](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/14) |
| Player history filters and rejection reasons | Wei-Li | Done | [PR #16](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/16) |
| Server-issued location challenge / strong anti-spoofing | Unassigned | Not done; deferred | Documented limitation below |
| Native App Store / Play Store release | Unassigned | Not done; web release only | Final deployment targets GitHub Pages |

## Sprint 5 reports

- **Approved-visit report (US-20):** moderators can filter by monument and a
  submission-date range interpreted in `America/New_York`. Every approved
  capture counts, including repeat visits, and monuments with no matching
  visits remain visible with a zero count.
- **Cumulative hold-time leaderboard:** every signed-in user can view the top
  10 players ranked by total approved hold time. Active holds accrue through
  the database clock, ended-early holds stop at release, and the interface has
  an explicit refresh action.

The code and tests are in the final repository. The hosted status of the two
corresponding migrations is recorded as pending in
[`supabase/README.md`](supabase/README.md); confirm and record their application
before treating these two features as production-ready.

## Reproducible setup

Needs Node.js 22.13+ (22.x), 24.3+ or 26+.

### Local demo from a clean clone

The shortest reproducible path uses the bundled browser data and does not need
Supabase, a database, secrets or an `.env` file:

```bash
git clone https://github.com/SWE-1-GROUP-3/Monument_Capture.git
cd Monument_Capture/mobile
npm ci
npm run web
```

Open the address Expo prints (usually http://localhost:8081). Browser location
and camera need `localhost` or HTTPS. The local demo is automatically selected
when `EXPO_PUBLIC_BACKEND` is unset.

All demo accounts use password **`demo123`**:

| Account | Role |
|---|---|
| `alex@demo.test`, `sam@demo.test`, `priya@demo.test`, `demo@example.com` | Player |
| `mod@demo.test` | Moderator |

The bundled seed contains users, monuments, active and expired holds, capture
history and a moderator queue. Profile → Demo tools → Reset demo data restores
the initial state.

### Run against the hosted Supabase project

```bash
cd mobile
cp .env.example .env     # already points at the MN Capture project
npm ci
npm run web
```

On PowerShell, use `Copy-Item .env.example .env` instead of `cp`.

### Backend switch (`mobile/.env`)

| Variable | Values | Effect |
|---|---|---|
| `EXPO_PUBLIC_BACKEND` | `supabase` / `local` | `supabase`: real accounts. `local`: the original all-in-browser demo with demo accounts (password `demo123`). |
| `EXPO_PUBLIC_SUPABASE_URL`, `EXPO_PUBLIC_SUPABASE_PUBLISHABLE_KEY` | from the Supabase dashboard | Public by design. **Never** put the secret key or database password in the app. |
| `EXPO_PUBLIC_DEV_TOOLS` | `true` / `false` | Demo tools (fake location, fast-forward clock, reset) in Supabase mode. Always on in local mode. Keep `false` for public deploys. |

Changing `.env` needs a restart of `npm run web`.

### Accounts (Supabase mode)

- **Sign up** on the login screen ("New here? Create an account"). Email
  confirmation is off for the course, so the account works immediately.
- Every new account is a **player**. To make someone a moderator, run
  [supabase/scripts/make_moderator.sql](supabase/scripts/make_moderator.sql) in
  the Supabase SQL Editor with their email; they see the change at next login.

### Testing without being at a monument

Location can't be verified on the web anyway, so faking it for testing weakens
nothing. Options: Chrome DevTools → ⋮ → More tools → **Sensors** → Location
(no app code involved); `EXPO_PUBLIC_DEV_TOOLS=true` for the in-app tools; or
the five campus test monuments around 40.694177, -73.986456 (labelled "(test)").

## Deployment

`.github/workflows/deploy-pages.yml` runs on every push to `main`: typecheck,
tests, then a web build in Supabase mode with demo tools **off**, published to
GitHub Pages over HTTPS (browsers only allow location and camera on HTTPS).
`EXPO_BASE_URL` puts the build under the repo's subpath; it is unset locally.

The workflow contains only the project URL and publishable key, which are
public by design. Never add the secret key or the database password to it.

### Vercel (alternative host)

`mobile/vercel.json` holds the build settings (build `npx expo export -p web`,
output `dist`, every unknown path served by `index.html`). In Vercel: import
the repo, set **Root Directory** to `mobile`, and add these environment
variables: `EXPO_PUBLIC_BACKEND=supabase`, `EXPO_PUBLIC_SUPABASE_URL`,
`EXPO_PUBLIC_SUPABASE_PUBLISHABLE_KEY`, `EXPO_PUBLIC_DEV_TOOLS=false`.
Vercel serves from the root, so `EXPO_BASE_URL` stays unset there.

## AI-use disclosure

The team used generative AI tools, including ChatGPT/OpenAI Codex, to audit the
final repository against the assignment rubric and to assist with drafting and
organizing this README. Team members reviewed, corrected and approved the
resulting documentation and remain responsible for the submitted work. No
private credentials or production secrets were intentionally provided to the
AI tools or committed to this repository.

## Checks

```bash
cd mobile
npm run typecheck
npm test                       # Vitest

cd ..
supabase/local/run_local.sh    # database tests on a local Postgres (see supabase/README.md)
```

## Capture submission and recovery (US-05 / US-06 / US-09)

The photo step is an unfinished draft, not a submitted claim or a monument hold.
Selected JPEG photos are saved in the browser cache under the signed-in player's
ID and capture ID. Returning to Capture or refreshing restores the photo. If
browser storage is full/blocked the screen warns you to keep the page open.
Native file URIs and browser caches are device-local; clearing site data removes
local photos. The server still owns the capture's status.

- Select a JPEG no larger than **5 MiB (5,242,880 bytes)**. Other formats are
  rejected before image conversion. Storage's private bucket also limits MIME
  type and size; browsers cannot overwrite an uploaded evidence photo.
- There is **no initial-photo deadline**. Unfinished work may be resumed later,
  but submitting it requires a new GPS fix and a currently active, unheld
  monument. Existing one-hour approved holds and moderation rules are unchanged.
- Submit uploads once, then requests fresh GPS (`maximumAge: 0` on Web).
  Permission denial, timeout, stale fixes and server refusals keep the photo.
  Retry checks the server capture and Storage before repeating operations.
- Once upload was attempted, the photo cannot be replaced until the outcome is
  known (Storage evidence is immutable). Cancel the capture to start over.
- Simulation is honored only in `EXPO_PUBLIC_BACKEND=local`; Supabase capture
  checks always request device GPS, even if demo controls are visible.

### Deployment coordination

`20261202000000_capture_submission_recovery.sql` was applied to the hosted
project on 2026-12-01, together with this frontend release. It adds the GPS arguments to `submit_capture`;
older one-argument callers receive `gps_required`, so open clients must reload.
It retains existing thresholds: `max_accuracy_m`, each monument's radius, and
`in_progress_ttl` (default 10 minutes), now used as the maximum **GPS fix age**,
not an initial-photo deadline. The frontend additionally rejects fixes more
than 2 minutes older than its current location request (Chrome's Sensors
override stamps a fix when it is set, so retype a coordinate before capturing). Future GPS timestamps are refused; device
clocks must be correct. Timestamp/position remain client-asserted on the Web.

### Manual verification (use a disposable/test environment for writes)

1. Run the app with the documented commands above and log in as a player.
2. Select an available monument, check location, and start/resume Capture.
3. Select a JPEG under 5 MiB. Navigate back to the map, return to Capture, and
   refresh: the same photo should remain. It should still work after 10 minutes.
4. Deny GPS, report poor accuracy or move outside the radius, then submit:
   an error should appear and the photo remain. Retry with current in-range GPS.
5. Disconnect during upload/submission, reconnect, and retry. There should be
   only one pending capture and one immutable photo object. Rapid double-clicks
   must not create duplicates.
6. Sign out and use a different account: the first player's selected photo must
   not appear. Return to the first account to resume.
7. PNG/HEIC and images over 5 MiB must be refused. Approval/rejection remains
   the existing moderator workflow.

For an offline UI-only check, launch with `EXPO_PUBLIC_BACKEND=local npm run web`;
use demo accounts and simulated positions. This does not verify hosted RPCs.
Database tests (`supabase/local/run_local.sh`) are destructive and must only run
against a disposable local PostgreSQL/PostGIS/pgTAP database, never hosted Supabase.
