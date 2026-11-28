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
| 15:55– | **Round 4** robustness (still running when this was written; no report yet) | Server fix 0031 (on DEV): a pull could skip rows that committed late (S-467), a member could overwrite another member's attachment (S-468), and a push batch could be replayed (S-469). Client fixes: the bell re-reads late rows, a lost group drops its stuck uploads, a lost or duplicate edit pulls the group again, CSV keeps apostrophes, broken deep links don't crash, text is cut on whole characters, no Android backup, the debug log hides values. The device part waits for your reboot. |
| Round 5 | Release paperwork + final regression | This report, the release runbook, the changelog, README, privacy policy and the screenshot index. The final full regression, screen walk and preview APK follow once round 4 is merged. |

## Test numbers (from the reports)

| Point | Flutter tests | Server (pgTAP on DEV) | Other |
| --- | --- | --- | --- |
| D-033 minimal entry merged | 3,409 passed, coverage 95.6 % | — | device e2e minimal flows + Pay via UPI |
| D-034 WP-D / WP-A / WP-B / WP-C | 3,638 / 3,640 / 3,792 / 3,979 | 250 friend codes 27/27; 260 group extras 60/60 + regressions | receipt OCR on the device 8 of 8 |
| Round 1 final QA | **4,013 passed, 0 failed** (run twice), coverage 95.5 % (money 100 %) | 27 files, **1,035/1,035**; 270 10/10 | Edge Functions: 53 deno tests; **every device test passed** (about 35 files incl. airplane mode, background sync, app lock, UPI, perf) |
| Round 2 (W2-X + W2-Y merged) | 4,164 (W2-Y); merged tree 1,182 + 1,152 + 907 + 964 goldens (35 re-recorded on purpose), 0 failures | 280 attachments 47/47, 290 summary/batch 32/32, 300 ad-hoc 34/34, 190 attack 288/288 | deno 56; device e2e w2x + w2y passed |
| Round 3 (R3-A + R3-B merged) | **4,718 passed** (11 fixed and re-run green), coverage 95.0 % | — (no SQL) | 240 size-matrix goldens, 92 TalkBack-order, 83 contrast tests; profile perf numbers above |
| Round 4 (server part) | in progress | **33 files, 1,221 checks** (new: 310 attack 43, 311 seq race 20); advisors: nothing new | client stress + property tests committed; device scenarios written, not run yet |

DEV advisors now: no ERROR. WARN only for the 21 sign-in-only RPCs (by design) and leaked-password protection.
INFO for 5 internal tables with RLS and no policy (intended).

## What only you can do (in order)

1. **Reboot the PC.** About 7,710 leaked `rundll32` processes (~11.5 GB) have used up Windows' window handles
   (error 0x486), so the emulator can't start. This blocks the device part of rounds 4 and 5.
2. **Merge and release** with [docs/RELEASE-0.3.0.md](../../docs/RELEASE-0.3.0.md) when the final regression is
   green. It covers:
   - the PR to `main`;
   - the version (0.3.0+4);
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
  video is only 4 s. R3-B's full-suite chunk was cut by the memory reaper; round 5 re-runs everything.
- **The monthly summary card** shows only in the first 7 days of a month.
