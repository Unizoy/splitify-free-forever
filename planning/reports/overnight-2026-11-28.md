# Overnight summary, 27–28 November 2026 (D-032 → release 0.3.0)

For the owner. This covers what was built since D-032 (single-screen add expense), the test numbers, what only you
can do, and what is still not perfect. Everything is on branch `feat/simple-add-expense`, not on `main`. The
release steps are in [docs/RELEASE-0.3.0.md](../../docs/RELEASE-0.3.0.md). Screenshots per feature:
`splitify-artifacts\screenshots\INDEX.md`.

## What was built, by round

| When | Round | What you get |
| --- | --- | --- |
| 27 Nov | **D-032** single-screen add expense | Add / edit expense is one screen, like Splitwise: phone keyboard only, one "Paid by and split" sheet, chips above the keyboard, inline errors. Your two bugs are fixed: the amount wasn't saved or shown without a description, and the keyboard showed with the number pad on top of it. |
| 27 Nov | **D-033** minimal flows (3 packages) | Single screens or sheets, Splitwise-style, for: record payment / loan, settle up, payment page, default split, group form and settings, invite / join, add friend, profile, Splitwise import, Account settings list, Activity, notification settings. The + button opens the editor at once, and "With you and" picks the group. |
| 27–28 Nov | **D-034 wave 1** (packages D, A, B, C) | Splitwise Pro free. **D:** download my data (zip), search payments and comments, trends in Insights, totals by month. **A:** two-person one-tap answers, split by items, receipt scan on the phone, restore from the expense page, share to Splitify, category trend. **B:** settle everything with a friend, restore from the payment page, share a reminder, friend codes (migration 0025), settled items folded. **C:** who owes whom on the group page, settled history, Groups filter, trip dates + settle-up reminders, group notes (0026), search from a group. |
| 28 Nov 01:30–06:20 | **Round 1** final integration QA | Every gate and every device test on the merged branch. 8 leftovers + 5 defects fixed, for example: one "deleted" page look, payments dated "Yesterday" before 05:30, a crash in the rate refresh at sign-in, bell rows for deleted records (0027), tab bar at 320 dp, batch settle all-or-nothing. Universal APK 45.8 → 39.2 MB. Preview APK built. |
| 06:20–10:35 | **Round 2** wave 2 | **W2-X:** several friends without a group (hidden ad-hoc groups, 0028), pick people from contacts (names only, no permission), default payer + "Save as group default", Show in INR (saved rates only). **W2-Y:** up to 10 photos and PDFs per expense (0029, private bucket), monthly summary card + optional push, one push per batch settle-up (0030), crash reports with opt-out. |
| 10:35–15:55 | **Round 3** polish | **R3-A:** 30 screens × 7 phone sizes (320 dp to tablet) × 4 text sizes, one type scale (with a guard), a tablet column, contrast fixes, TalkBack reading order. **R3-B:** motion (180–300 ms, none with reduced motion), haptics through one helper, and speed: Groups home with 50 groups 8.5 s → 1.3 s, no stutter during sync, editor 158 → 99 ms, Insights 316 → 66 ms, cold start 597 → 445 ms, a memory leak fixed. |
| 15:55–18:20 | **Round 4** robustness (merged cd78d4e) | Server fix 0031 (on DEV): a pull could skip rows that committed late (S-467), a member could overwrite another member's attachment (S-468), and a push batch could be replayed (S-469). Client fixes: the bell re-reads late rows, a lost group drops its stuck uploads, a lost or duplicate edit pulls the group again, CSV keeps apostrophes, broken deep links don't crash, text is cut on whole characters, no Android backup, the debug log hides values. The device scenarios ran in round 5 (below). |
| 18:15–23:15 | **Round 5** release paperwork + final regression | This report, the release runbook, the changelog, README, privacy policy and the screenshot index; version **0.3.0+5000**; the device tests on a headless emulator (no reboot needed, see below); one real bug fixed (sign-out racing a token refresh, S-483); the preview APK. |

## Test numbers (from the reports)

| Point | Flutter tests | Server (pgTAP on DEV) | Other |
| --- | --- | --- | --- |
| D-033 minimal entry merged | 3,409 passed, coverage 95.6 % | — | device e2e minimal flows + Pay via UPI |
| D-034 WP-D / WP-A / WP-B / WP-C | 3,638 / 3,640 / 3,792 / 3,979 | 250 friend codes 27/27; 260 group extras 60/60 + regressions | receipt OCR on the device 8 of 8 |
| Round 1 final QA | **4,013 passed, 0 failed** (run twice), coverage 95.5 % (money 100 %) | 27 files, **1,035/1,035**; 270 10/10 | Edge Functions: 53 deno tests; **every device test passed** (about 35 files incl. airplane mode, background sync, app lock, UPI, perf) |
| Round 2 (W2-X + W2-Y merged) | 4,164 (W2-Y); merged tree 1,182 + 1,152 + 907 + 964 goldens (35 re-recorded on purpose), 0 failures | 280 attachments 47/47, 290 summary/batch 32/32, 300 ad-hoc 34/34, 190 attack 288/288 | deno 56; device e2e w2x + w2y passed |
| Round 3 (R3-A + R3-B merged) | **4,718 passed** (11 fixed and re-run green), coverage 95.0 % | — (no SQL) | 240 size-matrix goldens, 92 TalkBack-order, 83 contrast tests; profile perf numbers above |
| Round 4 | **4,844 passed**, coverage 95.0 % | **33 files, 1,221 checks** (new: 310 attack 43, 311 seq race 20); advisors: nothing new | client stress + property tests; deno 56 |
| Round 5 (final) | full suite: run by a separate agent in another worktree (see its report); targeted here: version + auth 15/15 | **33 files, 1,221 / 1,221**, 0 failures (re-run on DEV, each file in BEGIN/ROLLBACK) | deno fmt + lint clean, **56/56**; analyze 0 errors / 0 warnings; format + guards OK; device table below |

## Round 5: device tests on the headless emulator (28 Nov, 20:00–23:00)

No reboot. The emulator started without a window (`-no-window -gpu swiftshader_indirect`), but crashed
(exit 139) as soon as an app opened a GPU context, with software GPU and with `-gpu guest`. Flutter's CPU
renderer works, so device builds now take `SPLITIFY_SOFTWARE_RENDERING=1` (debug and profile only, S-481).
Every run used the side-by-side `com.unizoy.splitify.qa` with `--no-uninstall`. `pm list packages` was
checked after every file: your `com.unizoy.splitify` (0.2.0, code 4003) and Splitwise stayed installed the
whole time. Logs: `splitify-artifacts\phase-r5\`.

| Device test | Result |
| --- | --- |
| auth_profile, groups (2), simple_expense, w2y, auto_category, balances_week, currencies, expenses_offline_sync, extras_import_widget, history_comments, notifications, recurring_search, sync_offline, ui_review expenses / history / insights / phase10, scenarios/sync_storage_review | **PASS** (19 files) |
| app_smoke | **PASS** after a real app fix: signing out while a token refresh was in flight left you signed in (S-483, unit-tested) |
| R3-B motion capture (profile APK, all 6 steps) | **PASS**, frames only; the video re-recording was skipped |
| w2x (capture runner: several friends, contacts picker, default payer, Show in INR) | **PASS** after a test fix (it now scrolls the lazy Groups grid) |
| R4-DEV-05 Android backup off (`pkgFlags`, `bmgr backupnow` refused) | **PASS** |
| R4-DEV-06 share to Splitify (file:// and own-provider URIs ignored, gallery picture opens the editor) | **NOT CONCLUSIVE**: the installed `.qa` copy was a debug test build, which stays on the splash screen when started by an intent outside `flutter test`; the check needs an x64 `.qa` profile build of the real app. Covered by unit tests (S-478) |
| R4-DEV-01..04 (`r4_robustness_test`: clock a day behind, refused-then-retried edit, commit-order race, lost answers) | **FAIL, environment** (open). Run 1 failed in teardown (a debounced sync pulled into the closed test database; test fixed). Run 2: the second person's edit came back `superseded` instead of `applied`, because the cold-booted headless emulator's clock is **5 h 30 min behind** (phone epoch 1795886590 vs PC 1795906391, a UTC/IST mix-up at boot). The test stamps B's edits with the raw phone clock, while A's app corrects its clock from the server, so A always wins. Not an app bug, but the scenarios did not complete: re-run after fixing the emulator clock (or stamp B with server time) |
| d034_a (capture runner: two-person answers, split by items, on-device receipt OCR, restore) | **PASS** |
| d034_b (friend code link, batch settle offline → online, restore, batch UPI to the fake UPI app, share reminder) | **PASS** |
| d034_c (lines, trip dates, notes offline → e2e-b, trip-end nudge on DEV, filter restart, settled history, search) | **PASS** (the trip-end nudge was triggered on DEV with `private.send_settle_nudges`, as the runner asks) |
| minimal_entry | **FAIL → test fixed, not re-run** (lazy Groups grid; `showGroupCard`) |
| receipts_offline_upload | **FAIL → test fixed, not re-run** (fixed 1 s waits missed the sheets on the CPU renderer) |
| scenarios/groups_review | **FAIL → test fixed, not re-run** (the archived row is further down the lazy list) |
| d034_d (search, your data zip, month totals, trends, **real airplane mode**) | **PASS** |
| **Not run (time):** UPI (`friends_upi`, `minimal_pay_upi` with the fake UPI app), `offline_airplane` (airplane.ps1), minimal_groups, minimal_pay, minimal_entry_capture, background_sync (WorkManager), app_lock (run_lock_e2e), perf drives | **SKIPPED** (all passed in round 1 on the same flows; re-run them first next time) |

Test-only fixes from the device run (no app change): the Groups home lists unsettled groups first in a lazy grid,
so tests now scroll to a new, settled test group (`showGroupCard`); the receipt test waits for each sheet; the
groups review scrolls to the archived row; the suite runner never uninstalls and stops if your app goes missing
(S-482).

Skipped for the 23:30 deadline: the motion video re-recording, the two R3-B perf re-samples (group page first
rows, search), the screen walk at text size 2.0 on the device (R3-A's goldens cover 7 sizes × 4 text sizes).
`perf_test` / `perf_screens_test` use `flutter drive`, which would uninstall the app it ran, so they never run
while your app is installed.

Final screenshots: `splitify-artifacts\screenshots\final-0.3.0-*.png`, 51 device captures of 30 screens in light
and dark from tonight's w2x and d034 A–D runs (0.3.0 code, CPU renderer, text 1.0), listed at the top of
`screenshots\INDEX.md`. No new text-size 2.0 captures (see above).

Real bug found and fixed tonight: S-483 (sign-out vs. token refresh). Everything else that failed on the device
was a test that had drifted from rounds 2–3 (lazy Groups grid, slower frames) or the emulator's clock.

### Preview APK

`splitify-artifacts\apk\preview-0.3.0-qa-arm64.apk`: `com.unizoy.splitify.qa` (installs next to your app),
0.3.0, versionCode 5000, arm64-v8a, 25,098,726 B (23.94 MB), DEV server (the DEV host is in the APK, the prod
host is not), debug-key signed like every `.qa` build. SHA-256
`09e2436cb382b2ec4368684e6f7ff6150f292927bc500434cf72bdd3990b4eef`.

DEV advisors now: no ERROR. WARN only for the 21 sign-in-only RPCs (by design) and leaked-password protection.
INFO for 5 internal tables with RLS and no policy (intended).

## What only you can do (in order)

1. **Reboot the PC when convenient.** About 7,710 leaked `rundll32` processes (~11.5 GB) still use up Windows'
   window handles (error 0x486). Round 5 worked around it (headless emulator + the app's CPU renderer, S-481), but
   the emulator can't show a window and GPU drawing crashes it until a reboot.
2. **Merge and release** with [docs/RELEASE-0.3.0.md](../../docs/RELEASE-0.3.0.md) when the final regression is
   green. It covers:
   - the PR to `main`;
   - the version (already **0.3.0+5000** on the branch: every 0.3.0 APK updates every 0.2.0 APK, S-480);
   - **prod migrations 0025–0031** in number order (not `supabase db push`);
   - deploying `send-push`;
   - checking cron, storage, Email OTP length (6) and Crashlytics;
   - the APKs, checksums, the draft release and a real-phone check.
3. **Publish the Google consent screen** (home page = repo URL, privacy policy = `docs/PRIVACY.md`). Until then,
   only test users can use Google sign-in.
4. **Decide on a custom domain before you build.** Some Indian ISPs block `*.supabase.co`: ACT gave HTTP 451 on
   this PC. A Supabase custom domain needs Pro + an add-on (about $35 a month). The free workaround is Private DNS
   `dns.google` on each phone.
5. **Leaked-password protection** (advisor WARN): optional. We use no passwords, and Supabase offers it on Pro.
6. **Repo location.** Move the repo out of OneDrive (for example `C:\src\`): the stale `.git\index.lock` keeps
   coming back. The main checkout also has old uncommitted edits on `phase/20-release`; the runbook stashes them.
7. **Back up** `secrets\splitify-release.jks`, `release-key.properties`, `env.prod.json` and
   `google-services.json` outside OneDrive.
8. Later: Android developer verification (register the package + key before Google's India rollout). The Free plan
   pauses after 7 days idle and has 1 GB storage.

## Known limitations

- **Never tested on a real phone:**
  - **Push** for the new kinds (settle-up nudges, monthly summary, one push per batch) was checked on the server
    only, because test builds have no Firebase.
  - **Crash reports** have never run on a device.
  - The system **share sheet** (share to Splitify) and the **save dialog** (download my data) were stubbed in
    tests.

  The runbook's smoke test covers all of these.
- **Receipt scan** reads printed Latin-script bills only. The "₹" sign is often misread; the parser copes in the 8
  test bills. Handwritten or Hindi bills are not read.
- **Mixed versions:** friends still on 0.2.0 don't see attachments, notes or friend codes. They will probably see
  a hidden "several friends" group as a normal group. Ask everyone to update.
- **Storage only grows:** removed files are kept so they can be restored. At about 0.75 MB a photo, the free 1 GB
  holds about 1,300 photos.
- **The APK is bigger:** arm64 is about 25 MB (0.2.0: 17.8 MB), mostly the on-device receipt reader. The universal
  APK is close to the script's 40 MB limit.
- **After the update:**
  - The first start downloads every group again, once.
  - Android backup is off, so changes that never synced stay on the old phone when someone switches phones.
- **Small things left as they are** (final-QA notes O1–O5):
  - "1.23" stays lit next to "By items".
  - An items error stays after you leave the sheet.
  - The filter sheet's style differs.
  - Small two-currency amounts on group cards.
  - First names only in item chips.

  Also: edit history shows an itemized split's change as raw text, and the Friends tab's "Add friend expense"
  still picks the friend in a sheet first.
- **Round 3 device "after" screenshots** are real-font golden renders, because the emulator was down. The motion
  video is still only 4 s: the round 5 re-recording and the two perf re-samples were skipped for the 23:30
  deadline (the R3-B capture itself ran to the end on the headless emulator, all 6 steps).
- **The monthly summary card** shows only in the first 7 days of a month.
