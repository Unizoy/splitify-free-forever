# Round 4, package R4: robustness without the emulator

- Date: 2026-11-28 · Branch: `feat/r4-robustness` · Base: `origin/feat/simple-add-expense` @ 4fe9acc
- Decisions S-460..S-479 · Migration 0031 (additive, applied on DEV) · Emulator unavailable (Windows out of window
  handles): device scenarios written, not run (S-463)
- Three parts in parallel in one worktree: sync/security/device (parent), server (pgTAP, attack suite, advisors,
  deno), money + inputs (property and fuzz tests)

## Summary

- **17 real bugs found and fixed, each with a test that failed first** (table below): 4 in sync and the bell
  (phones could keep a losing edit for good, rows of late-committing transactions were skipped by pulls and by the
  bell, uploads of a lost group retried forever), 3 security/privacy on the phone (the debug log quoted whole rows,
  a share could copy Splitify's own private files, Android backup carried the database and the session), 2 more on
  the server (co-members could overwrite attachment files, a batch id could replay other people's pushes) and 8 in
  inputs (deep links with broken escapes crashed the app, text cut inside emoji/Hindi letters, a notes limit the
  server then refused, CSV round trip, the Splitwise footer, a quadratic receipt regex); one receipt gap is left
  open on purpose (#18).
- **Sync stress suite:** a modelled server + 2-3 phones on real SQLite files, fuzzed with every fault, app kills,
  clock skew and nudge storms; all invariants hold after 40 seeds x 300 steps.
- **Server:** migration 0031 (additive, on DEV); 33 pgTAP files / 1,221 assertions green incl. 43 new attack cases
  and 20 seq-horizon cases; advisors: nothing new; deno 56/56.
- **Money and inputs:** 82 new property/fuzz tests (every split kind, 50 members, 31 currencies incl. 0/3
  decimals, int64 edges, Indian grouping, 20k-link deep-link fuzz, CSV/receipt/code fuzz, backup JSON round trip,
  long emoji/RTL text at 320 dp x 2.0).
- **Device scenarios** for round 5 written (not run: the emulator can't start).

## Bugs found and fixed

| # | Where | Bug (how it was found) | Fix | Decision |
| --- | --- | --- | --- | --- |
| 1 | `lib/data/sync/sync_engine.dart` | An edit that lost (superseded) or whose answer was lost (duplicate) kept the phone's version "not synced yet" for good when the pull had already skipped the server copy (retried Sync issue, edit made mid-sync, phone clock set back) - fuzz + R4-SYNC-01/02/07 | Pull that group again from the result's `seq - 1` | S-460 |
| 2 | `lib/data/sync/pull_applier.dart` | Losing a group left its photo/attachment uploads retrying, then listed in Sync & storage for good | Drop them with the group | S-461 |
| 3 | 0031 `bump_seq` / `pull_changes` | Rows of a transaction that commits after a higher seq was pulled were never pulled (one global sequence) - analysis, R4-SYNC-03 model, 311 | Per-transaction shared advisory lock + `sync_seq_limit()` | S-467 |
| 4 | `lib/data/repositories/notifications_repository.dart` | The bell had the same race (reads `seq > cursor` from the table) | Re-read the last 15 minutes by created/read time | S-464 |
| 5 | 0031 storage policy | A co-member could overwrite another member's photo/PDF (the original was lost) - 310 | Owner-only overwrite | S-468 |
| 6 | 0031 `flush_push_batches` | A known batch id let anyone replay a batch's held-back pushes to others; a split batch summed twice - 310 | Only this call's own payments | S-469 |
| 7 | `lib/core/logging/logger.dart` | "Export debug log" quoted whole rows (SQLite errors print every parameter) - R4-PRIV-01/02 | Scrub statement/parameters and quoted source | S-477 |
| 8 | `android/.../MainActivity.kt` | A share with a `file://` (or own-provider) URI copied Splitify's private files into the editor - review | Only other apps' `content://` URIs | S-478 |
| 9 | `AndroidManifest.xml` | Android backup / phone-to-phone copy carried the database, the session and lock keys - review | `allowBackup=false` + extraction rules | S-479 |
| 10 | `group_notes_screen.dart` | The notes limit counted graphemes, the server code points (refused at sync) | Count runes | S-472 |
| 11 | `lib/core/utils/text_clip.dart` + 7 callers | `substring` cut emoji, flags, ZWJ families, Hindi signs into a broken character (import, items, receipts, attachments) | `clipText` cuts between whole characters | S-473 |
| 12 | `friend_routes.dart` | The friend key was decoded twice: `/friends/%25ZZ` crashed | Use the decoded parameter | S-474 |
| 13 | `lib/app/router.dart`, `app.dart` | Links with broken %-escapes threw inside go_router (any such link crashed the app) - 20k-link fuzz | `SafeRouteParser`, `_query`/`_decodes` | S-474 |
| 14 | `invite_code.dart`, `profile_rules.dart` | QR/pasted text with broken escapes threw (join, friend code, UPI QR) | `InviteCode.queryOf` | S-474 |
| 15 | `csv_export.dart`, `import_csv.dart` | `'=x` exported and imported came back as `=x` | Guard `'*[=+-@]`, strip exactly one | S-475 |
| 16 | `splitwise_csv_parser.dart` | An expense named "Total balance" was read as the footer | The footer needs an empty Cost | S-475 |
| 17 | `receipt_text_parser.dart` | The percentage regex was quadratic: a 100,000-digit row took 123 s | Lookbehind before the digits, same matches | S-476 |
| 18 | `receipt_text_parser.dart` (open, on purpose) | 3-decimal amounts (KWD "1.250") are not read from receipts: a dot can also be a thousands separator | Left as it is | S-476 |

## Sync engine stress (item 1)

A modelled server (`test/data/sync/sim/sim_server.dart`) follows `apply_mutations` / `pull_changes` (0009, 0026,
0029, 0031): mutation_log dedupe, membership, LWW with the `now()` clamp, superseded versions kept, activity rows,
one global seq, transactions whose rows stay invisible until they commit (another transaction touching the same
row commits the first, like a row-lock wait), and the 0031 horizon (switchable). Each phone
(`sim_phone.dart`) is the REAL `SyncEngine`, `LocalWriter` and repositories on its own SQLite FILE, with a clock
that can be wrong by any amount and a door with faults: connection drop before the server, answer lost after the
commit, duplicate delivery, shuffled and partial acks, a 401, hangs (app killed: the call never returns, the
database is closed and reopened), refusals, latency (other phones interleave). `sim_world.dart` checks, after
everything settles: outbox empty and idle; every phone holds exactly the server's rows of its groups (seq included)
and all are synced; expense parts match their expenses; each group's balances fingerprint equals the server's;
rule 3 (per-group nets add up to the overall, and so do the people); rule 4 (one block per currency, each nets to
0, currencies = the records'); every queued mutation applied exactly once and in queue order; the superseded
snackbar count equals the superseded answers; at most one push in flight per phone.

Scenarios R4-SYNC-01..13 + the fuzz R4-SYNC-14 (6 seeds x 120 steps in the suite; 30 x 200 and 40 x 300 run once,
all green). Disabling the S-460 fix makes 6 of 12 fuzz seeds and R4-SYNC-01/02/07 fail (the fuzz has teeth).

## Money (item 2) and inputs (item 4)

82 new tests in 9 files (catalog TC-R4-M/MI/T/L/C/I/B/W): rounding order incl. ties, every split kind in groups up
to 50, the adjust formula, int64 edges never wrap, `convert` equals an exact BigInt oracle for 31 currencies
(JPY/KRW/VND 0 decimals, KWD/BHD/OMR/JOD/TND 3), trailing zeros in saved rates, converted parts within one unit,
cross-rate round trip, simplify keeps every net (50 members, max amounts), balances never mix currencies, overall =
per group = per person (ad-hoc groups too), batch settle per currency; Indian grouping vs intl `en_IN`, display
text parses back for all 160 currencies, a 20k keypad fuzz with an exact oracle, pasted/unicode-digit inputs;
deep links (20k random links never throw, stay in the app, signed out never reaches a signed-in page); invite and
friend codes from every pasted/scanned form; receipt parser noise and 100,000-character rows; Splitwise CSV fuzz,
export -> import round trip in 7 currencies, 20,000 rows x 10 people; backup JSON -> UTF-8 -> decode keeps every
row and text exactly (there is no backup import); expense rows, cover cards, payer chips and friend rows with
ZWJ/flags/Arabic/Hebrew/Hindi/zalgo/500-character text at 320 dp and 2.0 without overflow.

## Server (item 3)

- pgTAP on DEV, each file in `BEGIN ... ROLLBACK`: 001 32/32, 010 52/52, 011 7/7, 020 17/17, 021 15/15, 022 11/11,
  023 24/24, 024 29/29, 030 22/22, 031 20/20, 040 35/35, 041 29/29, 050 44/44, 060_file_paths 12/12,
  060_history_comments 42/42, 090 12/12, 110 17/17, 130 80/80, 140 22/22, 150 52/52, 151 49/49, 180 13/13,
  190 288/288, 191 10/10, 230 14/14, 250 27/27, 260 60/60, 270 10/10, 280 47/47, 290 32/32, 300 34/34,
  **310 43/43 (new attack suite), 311 20/20 (new)** = 33 files, 1,221 assertions, 0 failures (010 ran before 0031,
  which does not touch the money functions).
- New attack cases (310) for everything since D-032: ad-hoc links (spoofed user_id, origin left/deleted, adder
  self/left, double link, direct-key squat, TYPE_LOCKED), friend codes (own code not a wrong try, null/10k/look-alike
  codes, rate counter, no other groups leak), attachments (foreign thumb path, `..` path, empty file, co-member
  overwrite, left member upload), whiteboard/reminders (left member, archived, foreign member id), batch push replay
  + refused payment, monthly summary skips left/deleted groups.
- Advisors (security + performance) before and after 0031: nothing new; what is left and why is in S-470
  (21 intended security-definer RPC warnings, 5 server-only tables without policies, 7 FKs to static tables,
  7 unused indexes on dev; leaked-password protection is an owner dashboard setting).
- Edge functions: `deno fmt --check`, `deno lint`, `deno test` 56/56 (on an LF copy: Windows checkouts are CRLF).

## Security and privacy review of the client (item 5)

| Check | Result |
| --- | --- |
| Secrets in the repo | Full history (519 commits, all branches) scanned with the commit-guard patterns plus Supabase access tokens, GitHub tokens, AWS keys, E2E passwords: 4 hits, all false positives (the placeholder in `secrets/env.example.json`, a PEM header in `fcm.ts`/`fcm_test.ts` code that builds a key at runtime, `build.gradle.kts` reading passwords from `key.properties`). No banned file was ever tracked. `R4-SEC-01` keeps checking every tracked file |
| Personal data in logs / crash reports | Crash reports already carry only the error type + stack (S-436). **Found:** the debug log ("Export debug log") quoted whole rows whenever a SQLite error was logged (`SqliteException` prints the statement and every parameter) → scrubbed (S-477). Other log calls checked: ids, codes and counts only |
| Deep links | Router reviewed (any `splitify://<page>` opens a page, never an action; joining and adding a friend still need a tap; the app lock gate sits above the router; debug sign-in only in debug builds, `R4-SEC-06`); broken escapes fuzzed by the inputs part (crash fixed) |
| Share target | **Found:** an ACTION_SEND with a `file://` URI (or Splitify's own provider) made Splitify copy its OWN private files (database, saved session, cached receipts) into the editor → only other apps' `content://` URIs (S-478) |
| App lock / FLAG_SECURE | FLAG_SECURE while the lock screen shows, recents preview hidden on Android 13+, cover in the background, Back swallowed while locked (unchanged; device test `app_lock_test` via `run_lock_e2e.ps1`) |
| Backups | **Found:** `allowBackup` defaulted to true: the database, the Supabase session (shared preferences) and Keystore-bound app-lock values went to Google backup / phone-to-phone copy → off (S-479) |
| Attachments | Local copies in app-private documents/cache only (`R4-SEC-05`); the file provider shares `cache/pdf/` only and is not exported; PDF names can't leave that folder; server side: co-members can no longer overwrite a member's file (S-468) |

## Device scenarios for round 5 (item 6)

| Scenario | Test | State |
| --- | --- | --- |
| Airplane mode on/off, offline adds, sync markers | `offline_airplane_test.dart` via `tool/e2e/airplane.ps1` | exists |
| Kill during sync / app restart | `offline_airplane_test.dart` stages (`E2E-KILL`), `background_sync_test.dart` | exists |
| Two phones / two users, conflicts, history | `sync_offline_test.dart`, `groups_test.dart`, `balances_week_test.dart` (multi-user harness) | exists |
| Clock a day behind, refused + retried edit, commit-order race on the real server, lost answer | `integration_test/r4_robustness_test.dart` (R4-DEV-01..04) | **new** |
| Backup off, file:// share ignored, gallery share works | `tool/e2e/r4_device.ps1` (R4-DEV-05/06; then runs the test above) | **new** |
| Push | `notifications_test.dart` | exists |
| Home-screen widget | `extras_import_widget_test.dart` | exists |
| App lock with the real lock screen | `app_lock_test.dart` via `tool/e2e/run_lock_e2e.ps1` | exists |
| Share to Splitify | `d034_a_test.dart` | exists |
| UPI | `friends_upi_test.dart`, `minimal_pay_upi_test.dart` (fake UPI app) | exists |

## Gates

| Gate | Result | Evidence |
| --- | --- | --- |
| Format | PASS | `dart format --output=none --set-exit-if-changed lib test integration_test tool`: 772 files, 0 changed |
| Analyze | PASS | `flutter analyze --no-fatal-infos`: 0 errors, 0 warnings (2,595 infos, style lints as before) |
| Guards | PASS | `dart run tool/guards.dart`: OK |
| Flutter tests | PASS | full suite in 4 chunks, `--concurrency=1 --coverage`, excluding device/needs-owner/quarantine: c1 core/data/domain/app/a11y/perf/tool/security 1,288 · c2 ui + features a–f 1,401 · c3 features g–z 916 · c4 goldens 1,239 = **4,844 passed, 0 failed** (round 3 ended at 4,718) |
| Coverage | PASS | chunks merged per line: overall 95.0 %, money 100 %, sync 99.5 %, domain 98.6 %, presentation 95.1 %, data 94.4 %, application 92.6 %, core 92.1 % (all floors met) |
| Sync fuzz (long) | PASS | `R4_FUZZ_SEEDS=30 R4_FUZZ_STEPS=200` (2:55) and `=40 / =300` (6:24) once each; the suite runs 6 x 120 |
| pgTAP (DEV) | PASS | 33 files, 1,221 assertions, 0 failures (incl. new 310 = 43, 311 = 20) |
| Advisors (DEV) | PASS | security + performance: nothing new after 0031 (S-470) |
| Edge functions | PASS | deno fmt / lint / test 56/56 |
| Debug APK | PASS | `flutter build apk --debug --target-platform android-x64` with `.qa` builds (Kotlin and manifest changed: S-478/S-479); Gradle daemons stopped afterwards |
| Device | SKIPPED | the emulator cannot start (Windows out of window handles); scenarios prepared (table above) |

## Owner actions

- Apply migration **0031** to production with this release (S-467/S-468/S-469); 0029/0030 as before (S-439).
- Android backup is off (S-479): someone moving to a new phone signs in again; everything synced comes back.
- Optional: turn on leaked-password protection in the Supabase dashboard (advisor, S-470).

## Learnings

See `planning/LEARNINGS.md` ([R4] lines).
