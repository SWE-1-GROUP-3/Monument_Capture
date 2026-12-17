# Monument Capture: Final Product Backlog

Group 3 · CS-GY 6063 Software Engineering I, Section 12 · Final release `v1.0-final`

This is the same backlog as section 6 of the final report. Pull request numbers
link to GitHub; commit hashes are on `main`.

The backlog below lists all 20 user stories from the Sprint 1 requirements document, with the changes the team agreed in its review comments, plus stories added in later sprints. Done means merged to main, covered by automated tests, and live on the deployment. The Coordinator persona was served through the Moderator role in the final product.

## Changes from the requirements review

| Story | Review decision | Effect on the final backlog |
|---|---|---|
| US-03, US-04 | Merge US-03 and US-04 | One story: hold status, holder and remaining lock time. |
| US-07, US-08 | Moved to stretch | Photo challenge not built; moderator photo review and automatic flags establish presence instead. |
| US-12 | Stretch; not required on the player side but needed on the moderator side | Built anyway: moderators see each player's captures in the queue, and players got a history with status filters in Sprint 5. |
| US-13, US-14 | Combine | One review flow: queue, then approve (reason optional) or reject (reason required). |
| US-15, US-16 | Stretch: the MVP uses a fixed set of monuments with no moderator add or edit | MVP shipped with seeded monuments; add, edit and deactivate were built in Sprint 4 without challenge targets. |
| US-18 | Very similar to US-11; not required | Covered by US-11: refusals on a held monument and automatic rejections both show the reason. |
| US-20 | Proposed: replace the date range with a lifetime count of distinct monuments captured | The team kept the date-range report for moderators (Sprint 5) and added a hold-time leaderboard for players. |

## Backlog status

| ID | Story | Owner | Status | Pull requests | Key commits |
|---|---|---|---|---|---|
| US-01 | Log in with email; invalid login refused; features require login | Wei-Li Lin | Done | [#4](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/4), [#8](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/8) | `70ba0c2`, `ce2ed83` |
| US-02 | See monuments on a map | Bill Feng | Done | [#1](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/1), [#9](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/9) | `56f3e2e`, `d9c277b` |
| US-03 + US-04 | See hold status, holder and remaining lock time (merged) | Yuming Lin | Done | [#3](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/3), [#9](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/9) | `9911dab`, `d9c277b` |
| US-05 | Verify I am within the capture radius | Jason Parmar | Done | [#2](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/2), [#10](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/10), [#15](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/15), [#17](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/17) | `012c094`, `d04842c`, `57b203c`, `fd3bceb` |
| US-06 | Take and submit a photo of the monument | Aayush, Bill Feng | Done | [#11](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/11), [#15](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/15) | `f458df5`, `158d929`, `57b203c` |
| US-07 | Receive a challenge target after the photo | — | Not done (stretch) | — | — |
| US-08 | Submit a photo of the challenge target | — | Not done (stretch) | — | — |
| US-09 | Know my capture is waiting for review | Aayush, Bill Feng | Done | [#11](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/11), [#15](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/15) | `0732757`, `158d929`, `57b203c` |
| US-10 | See when my capture is approved | Aayush | Done | [#11](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/11) | `0732757`, `158d929` |
| US-11 | See when my capture is rejected and why | Aayush, Yuming Lin, Wei-Li Lin | Done | [#11](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/11), [#13](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/13), [#16](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/16) | `158d929`, `296f29f`, `897fe32` |
| US-12 | View my previous captures and statuses | Wei-Li Lin, Aayush | Done (was stretch) | [#11](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/11), [#16](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/16) | `1e48db7`, `158d929`, `897fe32` |
| US-13 + US-14 | Review pending captures; approve or reject with a recorded reason (combined) | Aayush, Yuming Lin | Done | [#11](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/11), [#13](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/13) | `14a4c1a`, `158d929`, `15d9c0a` |
| US-15 | Add a monument with coordinates and radius | Yuming Lin | Done without challenge targets (was stretch) | [#12](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/12) | `9ef3632` |
| US-16 | Edit a monument's details | Yuming Lin | Done without challenge targets (was stretch) | [#12](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/12) | `9ef3632` |
| US-17 | See the monuments I hold and when each lock ends | Aayush, Bill Feng | Done | [#9](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/9) | `1e48db7`, `d9c277b` |
| US-18 | Told why my capture was refused on a held monument | Jason Parmar, Yuming Lin | Done (merged into US-11) | [#10](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/10), [#13](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/13) | `d04842c`, `15d9c0a` |
| US-19 | A held monument becomes available when its lock expires | Aayush, Bill Feng | Done | [#9](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/9) | `39d555b`, `d9c277b` |
| US-20 | Verified visits per monument over a date range | Jason Parmar | Done | [#14](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/14) | `ee9c39a` |

## Stories added after Sprint 1

| Story | Owner | Sprint | Pull requests | Key commits |
|---|---|---|---|---|
| Moderators deactivate monuments and end a hold early with a reason | Yuming Lin | 4 | [#12](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/12) | `9ef3632` |
| Automatic moderator flags: impossible travel, repeated position, exact pin | Jason Parmar | 4 | [#10](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/10) | `d04842c` |
| Security: the browser writes no table; only moderators can moderate (Sprint 3 feedback) | Aayush, Wei-Li Lin | 4 | [#8](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/8), [#11](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/11) | `39d555b`, `ce2ed83` |
| Approving one capture rejects competing captures; inactive monuments cannot be approved | Yuming Lin | 5 | [#13](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/13) | `15d9c0a`, `296f29f` |
| "N captures pending" on each monument | Yuming Lin | 5 | [#13](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/13) | `d91b385` |
| Fresh GPS at submission; unfinished photo drafts survive a refresh | Bill Feng | 5 | [#15](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/15), [#17](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/17) | `57b203c`, `fd3bceb` |
| Top-10 hold-time leaderboard | Jason Parmar | 5 | [#14](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/14) | `ee9c39a` |
| Player history filters; system rejections labelled | Wei-Li Lin | 5 | [#16](https://github.com/SWE-1-GROUP-3/Monument_Capture/pull/16) | `897fe32` |

## Not done

- US-07 and US-08, the server-issued photo challenge (stretch).
- Challenge targets on monuments (part of US-15 and US-16), which depend on US-07 and US-08.
- Re-checking the hold at submission, a cap on pending captures per monument, and a rate limit on starting captures.
- Real-device camera and GPS testing, and native iOS and Android builds. The app ships for the web only.

## Where each story is tested

| Story | Tests |
|---|---|
| US-01 | `mobile/src/auth/*.test.ts(x)`, `03_signup.test.sql` |
| US-02, US-03 + US-04, US-17, US-19 | `MonumentMap*.test.tsx`, `MonumentDetailsScreen.test.tsx`, `monumentAvailability.test.ts`, `serverMap.test.ts`, `04_get_map.test.sql`, `11_pending_counts.test.sql` |
| US-05 | `proximity.test.ts`, `useCaptureEligibility.test.tsx`, `05_start_capture.test.sql` |
| US-06, US-09 | `cameraErrors.test.ts`, `captureDraft.test.ts`, `captureRecovery.test.ts`, `06_capture_photos.test.sql`, `12_capture_recovery.test.sql` |
| US-10, US-11, US-13 + US-14, US-18 | `rules.test.ts`, `game.test.ts`, `07_decide_capture.test.sql`, `10_competing_captures.test.sql`, `02_security.test.sql` |
| US-15, US-16, ending holds early | `08_manage_monuments.test.sql`, `09_release_hold.test.sql`, `releaseHold.test.ts` |
| US-20, leaderboard | `reports.test.ts`, `12_approved_visit_report.test.sql`, `13_hold_time_leaderboard.test.sql` |

Database tests are in `supabase/tests/database/`; app tests sit next to the code in `mobile/src/`.
