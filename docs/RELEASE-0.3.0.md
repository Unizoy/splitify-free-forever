# Release 0.3.0: production runbook

Step-by-step guide for the owner. It takes the work on `feat/simple-add-expense` to production: the PR to `main`,
the version bump, the production database and functions, the APKs, a draft GitHub release and a check on a real
phone. Commands are PowerShell, run from the repo root of the main checkout, where `secrets\` is filled in.

Production project: `splitify-prod`, ref `lhjnbixfpgfdszeuocvi` (Mumbai, Free plan). 0.2.0 is live there with
migrations 0001–0024.

> **Status 2026-11-29 (shipped as 0.3.2+5002):** steps 3–8 are done. 0025–0031 were applied in the Dashboard SQL
> editor, each in `begin … commit` together with its own `supabase_migrations.schema_migrations` row (so the list
> has 27 rows; `created_by = 'dashboard-sql-editor'`). The `pull_changes` / `flush_push_batches` hashes matched
> before 0031. SQL tests 001, 190, 250–311 passed on prod inside rolled-back transactions (533 checks). `send-push`
> was redeployed from the Dashboard code editor (version 2, Verify JWT off). Advisors: 0 errors, 22 warnings,
> 5 info, as expected. Email OTP length is 6.

```powershell
$repo = "$HOME\OneDrive\Desktop\theCode\splitify-free-forever"
$ref  = 'lhjnbixfpgfdszeuocvi'
Set-Location $repo
```

## Read this first: the risky parts

| # | Risk | What to do |
| --- | --- | --- |
| R1 | **Do not use `supabase db push` on prod.** Our files are named `0025_…`, but prod's migration history has timestamp versions (`20261126…`). The CLI would not match them and would try to run 0001–0024 again. | Apply 0025–0031 one by one (step 3). |
| R2 | **The server URL is built into the APK.** If you want a custom domain (step 9), set it up **before** you build. Otherwise you need another build later. | Decide on step 9 before step 11. |
| R3 | **Version codes and split APKs.** `--split-per-abi` adds 1000 × ABI to the version code: 0.2.0 (build 3) was universal 3, armeabi-v7a 1003, arm64-v8a 2003, x86_64 4003. 0.3.0 is already set to **0.3.0+5000** (S-480): universal 5000, armeabi-v7a 6000, arm64-v8a 7000, x86_64 9000, so every 0.3.0 APK updates every 0.2.0 APK. | Keep the build number. The next release needs a build number above 5000 (e.g. 0.4.0+6000). |
| R4 | **Same signing key.** Only an APK signed with `secrets\splitify-release.jks` updates 0.2.0 without losing data. | Check that the build log says `Signing with secrets\release-key.properties`, then check the certificate in step 12. |
| R5 | **Order: database first, then the APK.** 0.3.0 needs the new tables and functions. 0.2.0 keeps working on the new schema, because every change is additive and old apps skip rows they don't know. | Do steps 3–7 before anyone installs 0.3.0. |
| R6 | **Push on a real phone was never tested.** Test builds (`.qa`) have no Firebase. Settle-up nudges, the monthly summary and one-push-per-batch were checked on the server only (`push_status`). Crash reports never ran on a device. | The real-phone checks in step 14 (items 12 and 18). |
| R7 | **Universal APK size limit.** `build_release.ps1` stops if the universal APK is 40 MB or more. Final QA measured 39.15 MB, and Crashlytics adds about 0.2 MB. | If it stops on this, the split APKs are already in `build\release-apks\`. Ship arm64-v8a + armeabi-v7a, then decide about the limit. |
| R8 | **Storage is 1 GB on the Free plan for the whole project.** One photo is about 0.75 MB (about 1,300 photos per GB). Removed files are soft-deleted and stay in storage. | Watch Dashboard → Usage after release. |
| R9 | **The main checkout is not clean.** It is on `phase/20-release` with uncommitted edits in `lib/l10n/*` and `planning/phases/phase-20-release.md`. | Step 0 stashes them before you switch to `main`. |

## 0. Before you start

- [ ] Rounds 4 (robustness, branch `feat/r4-robustness`, which carries `0031_r4_hardening.sql`) and 5 (final
      regression) are merged into `feat/simple-add-expense`, and the round-5 report says every gate passed.
- [ ] This docs branch `docs/r5-release-prep` is merged into `feat/simple-add-expense`.
- [ ] The PC has been rebooted (it clears the leaked `rundll32` processes; the emulator needs this).
- [ ] You have decided about the custom domain (step 9).
- [ ] Backups exist of `secrets\splitify-release.jks`, `secrets\release-key.properties`, `secrets\env.prod.json`
      and `secrets\google-services.json`, somewhere outside OneDrive and outside the repo.

Clean up the main checkout. Close VS Code first (it holds `.git\index.lock` on OneDrive):

```powershell
if (Test-Path .git\index.lock) { Remove-Item .git\index.lock }
git status
git stash push -m "leftover phase-20 edits (pre 0.3.0)"   # only if git status lists changes
git fetch origin
```

## 1. Merge `feat/simple-add-expense` into `main`

`main` has nothing that the feature branch lacks (its last merge, PR #31, is already in the branch), so the PR has
no conflicts.

```powershell
gh pr create --base main --head feat/simple-add-expense `
  --title "Release 0.3.0: one-screen add expense, minimal flows, Splitwise Pro features free" `
  --body "D-032, D-033, D-034 (waves 1 and 2), rounds 3-5 (layout, motion, robustness). See CHANGELOG.md [0.3.0] and docs/RELEASE-0.3.0.md."
gh pr view feat/simple-add-expense --web      # look it over
gh pr merge feat/simple-add-expense --merge   # merge commit (D-021); keep the branch
```

## 2. Version 0.3.0

Already done on the branch (round 5, S-480): `pubspec.yaml` says `version: 0.3.0+5000` and
`lib/core/config/app_info.dart` says `0.3.0` (a test keeps them in step and checks the codes stay above 4003).
Codes: universal 5000, armeabi-v7a 6000, arm64-v8a 7000, x86_64 9000 (see R3).

In `CHANGELOG.md`, change `## [0.3.0] - Unreleased` to today's date. Then:

```powershell
git switch main
git pull
git switch -c chore/changelog-0.3.0
Select-String -Path pubspec.yaml -Pattern '^version:'          # expect: version: 0.3.0+5000
git add CHANGELOG.md
git commit -m "chore: 0.3.0 release date"
git push -u origin chore/changelog-0.3.0
gh pr create --base main --head chore/changelog-0.3.0 --title "chore: 0.3.0 release date" --body "Release 0.3.0."
gh pr merge chore/changelog-0.3.0 --merge
git switch main
git pull
```

## 3. Production database: migrations 0025–0031

Apply each file exactly once, in number order, and stop at the first error.

**Recommended way (as for 0.2.0):** a Claude Code session in the main checkout with the `supabase-prod` MCP
server. The MCP guard allows the prod server only while `.claude/state/execution.json` says phase `"20"` with
status `"in-progress"`. Ask Claude to set that for the session and back to `"shipped"` afterwards. Then ask:
"apply supabase/migrations 0025 … 0031 to prod with `apply_migration`, name = file name without `.sql`, one at a
time, stop on any error". This way prod's migration list stays complete.

**Fallback:** Dashboard → SQL editor. Paste one file at a time. Put `begin;` on the first line and `commit;` on
the last, so a failing file changes nothing. Files applied this way do not show up in `list_migrations`, so tell
the next Claude session that you did this.

Check first that prod ends at 0024 (`list_migrations`, or in the SQL editor):

```sql
select version, name from supabase_migrations.schema_migrations order by version desc limit 3;
-- expect the newest to be 0024_hardening_fixes; 0025 or above must not be there yet
```

| File | What it does |
| --- | --- |
| `0025_friend_codes` | Personal friend codes. Table `friend_codes` (you can read only your own row), RPCs `my_friend_code`, `rotate_friend_code` and `add_friend_by_code`. Wrong codes count toward the same 10-per-hour limit as group joins. |
| `0026_group_extras` | Trip start and end dates, a settle-up reminder setting (off / weekly / monthly) and group notes (up to 5,000 characters) on `groups`. New activity types `settle_nudge` and `whiteboard_updated`. `private.send_settle_nudges()`, plus the cron job **`settle-nudges`** at 04:30 UTC (10:00 IST). Notification fan-out for both. |
| `0027_deleted_targets` | A bell row or push about a deleted expense or payment now opens that record (with Restore), not the group. Existing bell rows are moved over. |
| `0028_adhoc_groups` | Several friends without a group: column `groups.is_adhoc`, 4 new functions and 3 new triggers (the hidden group, linked member ids, claims that follow, at most 100 new ad-hoc groups per person per day). Additive only. |
| `0029_expense_attachments` | Several photos and PDFs per expense: table `expense_attachments` and the **private bucket `expense-files`** (5 MB per file, JPEG and PDF only), with storage policies (insert / select / update). At most 10 files and 25 MB per expense. Redefines `apply_mutations` and `pull_changes`. |
| `0030_summary_batch_push` | Monthly summary: notification kind `summary`, push off unless the user turns it on, cron job **`monthly-summary`** at 03:30 UTC on the 1st (09:00 IST). One push per batch settle-up (`batched` push state, `flush_push_batches`). Redefines `apply_mutations`, `fanout_notifications` and `upsert_notification_settings`. |
| `0031_r4_hardening` | Round-4 fixes: a pull can no longer skip rows that commit late (S-467); a member can't overwrite another member's attachment file (S-468); a batch id can't be replayed to re-send other people's pushes (S-469). Must be the **last** of these. |

**Order notes.** On DEV the files went in as 0025, 0026, 0027, 0029, 0030, **0028**, 0031: two agents worked in
parallel. On prod, plain number order is fine:

- 0028 only adds things. It redefines none of the functions that 0029/0030 redefine, and 0029–0031 never mention
  ad-hoc groups. Checked by searching the files.
- 0029 and 0030 extend the check constraints from what is already in the database, so values added by other files
  stay.
- 0031 rebuilds `pull_changes` from 0029's version and `flush_push_batches` from 0030's version, so it has to come
  after both.

Optional check before 0031: confirm that prod's two functions match the versions 0031 was built from. Line endings
can change the hash. If a hash differs, stop and ask Claude rather than guessing.

```sql
select proname, md5(prosrc) from pg_proc
where proname in ('pull_changes', 'flush_push_batches') order by proname;
-- flush_push_batches  fd94bea54575ce300a1e6ddcd409ec55
-- pull_changes        0754048f5764ec580ea4444f78f1d8ad
```

After 0031:

- `list_migrations` shows 27 rows, ending with 0025 … 0031.
- Ask Claude to run the SQL tests on prod inside `begin … rollback`, so they leave no data: `001`, `190` (attack
  suite), `250`, `260`, `270`, `280`, `290`, `300`, `310`, `311`. Every test must pass. On DEV it was 33 files and
  1,221 checks.
- Security advisors (`get_advisors`) should show the same as DEV:
  - WARN "signed-in users can execute SECURITY DEFINER function", 21 RPCs, by design;
  - WARN leaked-password protection (step 8);
  - INFO "RLS enabled, no policy" on `private.settings`, `private.settle_nudges_sent`,
    `private.monthly_summaries_sent`, `join_attempts` and `mutation_log`, which is intended.

  An ERROR means stop.

## 4. Edge Functions

Since 0.2.0, only **`send-push`** has changed: it uses the batch wording, `push_title` / `push_body`. `fetch-rates`
and `delete-account` are unchanged, so redeploying them is optional. The new `send-push` also works with the old
schema, and the old one with the new schema, so the order doesn't matter much. Deploy it right after step 3.

With the Supabase CLI (no install needed; `--use-api` bundles on the server, so Docker is not needed):

```powershell
npx supabase@latest login
npx supabase@latest functions deploy send-push --project-ref $ref --no-verify-jwt --use-api
# optional, unchanged since 0.2.0:
# npx supabase@latest functions deploy fetch-rates   --project-ref $ref --no-verify-jwt --use-api
# npx supabase@latest functions deploy delete-account --project-ref $ref --use-api
```

If the CLI doesn't know `--use-api`, leave it out and start Docker Desktop first. Or let the Claude release session
deploy it with the `supabase-prod` MCP (`deploy_edge_function`, as for 0.2.0).

Check: Dashboard → Edge Functions. `send-push` has a new version with "Verify JWT" **off**, and `delete-account`
has "Verify JWT" **on**. Secrets: `FCM_SERVICE_ACCOUNT_JSON` is still set. No new secret is needed.

## 5. `private.settings`

The new cron jobs (0026, 0030) read the same `project_url` row as the old ones. It was set for 0.2.0. Check it:

```sql
select key, value from private.settings;
-- expect: project_url = https://lhjnbixfpgfdszeuocvi.supabase.co
```

Keep the `supabase.co` address here even with a custom domain: the database calls its own functions from inside
Supabase. If the row is missing, the jobs and push do nothing:

```sql
insert into private.settings (key, value) values ('project_url', 'https://lhjnbixfpgfdszeuocvi.supabase.co')
on conflict (key) do update set value = excluded.value;
```

## 6. Cron jobs

```sql
select jobname, schedule, active from cron.job order by jobname;
```

Expect 6 jobs, all active (times are UTC):

| Job | Schedule | IST | New in 0.3.0 |
| --- | --- | --- | --- |
| `fetch-rates-evening` | `15 13 * * *` | 18:45 | |
| `fetch-rates-morning` | `15 1 * * *` | 06:45 | |
| `generate-recurring` | `40 18 * * *` | 00:10 | |
| `housekeeping` | `0 20 * * 0` | Mon 01:30 | |
| `monthly-summary` | `30 3 1 * *` | 1st, 09:00 | yes (0030) |
| `settle-nudges` | `30 4 * * *` | 10:00 | yes (0026) |

The next day, check that the jobs ran:

```sql
select j.jobname, d.status, d.start_time, left(d.return_message, 80) as msg
from cron.job_run_details d join cron.job j on j.jobid = d.jobid
order by d.start_time desc limit 20;
```

## 7. Storage: bucket and policies for attachments

0029 creates the bucket and policies, and 0031 tightens the update policy. Check:

```sql
select id, public, file_size_limit, allowed_mime_types from storage.buckets order by id;
-- expect expense-files | false | 5242880 | {image/jpeg,application/pdf}
-- (plus avatars, group-covers, receipts from 0.2.0)

select policyname, cmd from pg_policies
where schemaname = 'storage' and tablename = 'objects' and policyname like 'expense_files%'
order by policyname;
-- expect expense_files_insert (INSERT), expense_files_select (SELECT), expense_files_update (UPDATE)
```

Do not make `expense-files` public and do not add a delete policy: files are kept on purpose (rule 9). Watch the
storage meter (Dashboard → Organization → Usage). At about 0.75 MB per photo, the free 1 GB holds roughly 1,300
photos, shared with avatars, covers and receipts.

## 8. Auth settings

**Email OTP length.** Dashboard → Authentication → Sign In / Providers → Email:

- "Email OTP Length" = **6**. Prod started at 8; the app expects `EMAIL_OTP_LENGTH=6` from `secrets\env.prod.json`,
  and the two must match.
- "Email OTP Expiration" = 600 s.
- Confirm email stays ON.

**Leaked-password protection** (advisor WARN). Splitify uses no passwords (email code or Google only), so this
setting protects nothing for us. Turn it on under Authentication → Policies / Passwords if your plan offers it
(Supabase offers it on Pro and up). It's safe to leave it off.

**Google consent screen: publish it,** so friends can sign in with Google without being added as test users.
Google Cloud console → **Google Auth Platform**:

1. **Branding:**
   - App name: `Splitify Free Forever`, with your support email.
   - App home page: `https://github.com/Unizoy/splitify-free-forever`
   - App privacy policy: `https://github.com/Unizoy/splitify-free-forever/blob/main/docs/PRIVACY.md`
   - Authorized domains: `lhjnbixfpgfdszeuocvi.supabase.co`, and your custom domain if you set one up (step 9).

   Leave the logo out: a logo needs brand verification.
2. **Data access:** only `openid`, `.../auth/userinfo.email` and `.../auth/userinfo.profile`. These are
   non-sensitive scopes, so no review is needed.
3. **Audience → Publish app → In production.**

If Google asks you to verify a domain you don't own (`github.com`), host the two pages on a domain you control,
for example GitHub Pages or the custom domain, and use those URLs instead.

## 9. Custom domain (recommended for India)

Some Indian ISPs block `*.supabase.co`: this PC's ISP (ACT) answered with HTTP 451. People on those networks can't
use the app at all. Options:

| Option | Cost | Notes |
| --- | --- | --- |
| **Supabase custom domain**, for example `api.<your-domain>` (recommended) | Pro plan ($25/month) + Custom Domain add-on ($10/month) | Clean fix. Covers Auth, REST, Realtime and Storage. Pro also stops the 7-day inactivity pause of the Free plan. |
| Users set Android **Private DNS** to `dns.google` (Settings → Network & internet → Private DNS) | Free | Works for DNS blocks (this fixed the emulator). It's a per-user workaround, and it fails if the ISP blocks by other means. |
| Your own reverse proxy (for example Cloudflare Workers) | Free tier | Not tested with Auth redirects and Realtime. Not recommended without testing. |

If you choose the custom domain, do these steps **before step 11**. Move the project to Pro and turn on the Custom
Domain add-on (Dashboard → Project Settings → Add-ons) first:

```powershell
npx supabase@latest domains create   --project-ref $ref --custom-hostname api.<your-domain>
# add the CNAME (api.<your-domain> -> lhjnbixfpgfdszeuocvi.supabase.co) and the TXT record it prints at your DNS host
npx supabase@latest domains reverify --project-ref $ref
npx supabase@latest domains activate --project-ref $ref
```

Then:

- Google Cloud → Clients → the **Web** client → Authorized redirect URIs: add
  `https://api.<your-domain>/auth/v1/callback` (keep the `supabase.co` one).
- Supabase → Authentication → URL configuration: nothing changes.
- `secrets\env.prod.json`: set `"SUPABASE_URL": "https://api.<your-domain>"`.

The old `supabase.co` address keeps working, so 0.2.0 installs keep syncing.

## 10. Firebase: crash reports

- Firebase console → your project → **Crashlytics** → open the page and click Enable if it asks. Reports appear
  after the first release-build launch.
- The build turns Crashlytics on only when `secrets\google-services.json` is present (it is).
- **Mapping upload (optional).** It makes Java/Kotlin stack lines readable; Dart stack traces are readable without
  it. Gradle reads the flag as a project property. An environment variable did not reach the Gradle build that the
  flutter tool starts, so put the flag in your user Gradle file for this one build:

  ```powershell
  Add-Content "$HOME\.gradle\gradle.properties" "`nsplitifyCrashlyticsUpload=true"
  # ...build in step 11, then remove the line again:
  (Get-Content "$HOME\.gradle\gradle.properties") | Where-Object { $_ -ne 'splitifyCrashlyticsUpload=true' } | Set-Content "$HOME\.gradle\gradle.properties"
  ```

  With the flag on, the build needs internet. Skip it if you're not sure.

## 11. Build the APKs

```powershell
Set-Location $repo
git switch main
git pull
git log --oneline -1                     # the version-bump merge
. .\tool\env.ps1
flutter pub get
powershell -File tool\build_release.ps1 -EnvFile secrets/env.prod.json
```

The script builds `build\release-apks\splitify-arm64-v8a.apk`, `splitify-armeabi-v7a.apk`, `splitify-x86_64.apk`
and `splitify-universal.apk`, checks each manifest (no listener, accessibility, overlay or SMS permission) and
prints sizes and SHA-256s. Check that:

- it says `Signing with secrets\release-key.properties`, not "DEBUG key";
- arm64-v8a is about 25 MB and universal under 40 MB (see R7);
- every APK says `manifest OK`.

## 12. Checksums, certificate, version

```powershell
$out = "$repo\build\release-apks"
Get-ChildItem $out -Filter 'splitify-*.apk' | ForEach-Object {
  '{0}  {1}' -f (Get-FileHash $_.FullName -Algorithm SHA256).Hash.ToLower(), $_.Name
} | Set-Content "$out\SHA256SUMS.txt" -Encoding ascii
Get-Content "$out\SHA256SUMS.txt"

$bt = Get-ChildItem "$env:LOCALAPPDATA\Android\Sdk\build-tools" -Directory | Sort-Object { [version]($_.Name -replace '[^0-9.]', '') } | Select-Object -Last 1
& "$($bt.FullName)\apksigner.bat" verify --print-certs "$out\splitify-arm64-v8a.apk"
#   expect the release certificate: SHA-1 starting EB:03:F7:95 (the same as 0.2.0)
& "$($bt.FullName)\aapt2.exe" dump badging "$out\splitify-arm64-v8a.apk" | Select-String "versionCode"
#   expect package name='com.unizoy.splitify' versionCode='7000' versionName='0.3.0'
```

## 13. Draft GitHub release

Release notes come from the 0.3.0 section of the changelog:

```powershell
$c = [IO.File]::ReadAllText("$repo\CHANGELOG.md")
[IO.File]::WriteAllText("$out\release-notes-0.3.0.md", [regex]::Match($c, '(?s)## \[0\.3\.0\].*?(?=\r?\n## \[)').Value)
Get-Content "$out\release-notes-0.3.0.md" -TotalCount 5 -Encoding utf8   # starts with "## [0.3.0]"
gh release create v0.3.0 --draft --target main --title "Splitify Free Forever 0.3.0" `
  --notes-file "$out\release-notes-0.3.0.md" `
  "$out\splitify-arm64-v8a.apk" "$out\splitify-universal.apk" "$out\splitify-armeabi-v7a.apk" "$out\SHA256SUMS.txt"
gh release view v0.3.0 --web
```

The release stays a **draft** (D-014). The `v0.3.0` tag is made when you click Publish. Add a line at the top of
the notes: "Updating from 0.2.0: install the same kind of APK you had (most phones: arm64-v8a)." If the 0.2.0
draft was never published, you can leave it or delete it.

## 14. Smoke test on a real phone (release APK, prod)

Use your phone (it has 0.2.0) plus a second phone or a friend's. Tick each item:

1. [ ] Install arm64-v8a **over 0.2.0**: "App updated", still signed in, groups still there. The first open pulls
       every group once (S-431), which can take a few seconds.
2. [ ] Sign in on the second phone: email code (6 digits) and Google with an account that is **not** a test user
       (after step 8).
3. [ ] **+** opens the one-screen editor. Type a description and amount, pick "With you and" → a group, Save. The
       expense shows in the group and "Not synced yet" goes away.
4. [ ] Two-person one-tap answer ("You are owed the full amount"); Items split with tax and tip; scan a real paper
       bill with the camera, also in airplane mode.
5. [ ] Attachments: 2 photos + 1 PDF on one expense. A tap opens the full photo and the PDF pages. The other phone
       opens them too.
6. [ ] Several friends without a group: + → pick 2 friends → save. It shows on both friend pages, not in the
       Groups grid.
7. [ ] "From contacts" in With you and: the phone's contact picker opens, and only the name comes in.
8. [ ] Settle up → "Everything with …" across 2 groups → **Pay via UPI** opens your real UPI app with the total
       (back out, or pay ₹1) → Mark as paid records one payment per group.
9. [ ] Friend code: "Show my code" on phone A, scan on phone B; both see each other under Friends.
10. [ ] Share a reminder for a name-only person: the share sheet opens with the message.
11. [ ] Group notes; trip dates on a trip; settle-up reminder Weekly shows "Next reminder: …".
12. [ ] **Push** (never tested on a phone, R6): phone B gets a push for an expense from A. A "Settle everything"
       over 2 groups sends **one** push. Turn on Notifications → Monthly summary (it only fires on the 1st).
13. [ ] Show in INR with a dollar expense (saved rate) on Home and the friend page.
14. [ ] Search finds a payment and a comment; Insights trends; Totals → Month ‹ ›.
15. [ ] Account → Your data → Download: save the zip to Downloads and open it (the save dialog was stubbed in tests).
16. [ ] Share a photo from Gallery to Splitify: a new expense opens with the picture (never driven on a device).
17. [ ] Airplane mode: add an expense with a photo, then go online. It syncs and the photo uploads.
18. [ ] **Crash reports** (never run on a device, R6): Account → Settings shows "Send crash reports" (on). The
       Firebase Crashlytics page shows the app after the first launch.
19. [ ] App lock and the home-screen widget still work. An invite link opens Join.
20. [ ] On an ISP that blocks Supabase (if you have one): it works with the custom domain or Private DNS.
21. [ ] Quick look at text size 1.3–2.0 and in dark mode.

Write down anything odd with a screenshot. Fix-forward as 0.3.1 instead of rolling back, unless data is at risk.

## 15. Publish

When the smoke test passes: publish the draft (or share the arm64 APK link with friends). Then:

- Update `planning/PROGRESS.md` / the release notes if anything changed.
- Delete the extra line from `$HOME\.gradle\gradle.properties` if you added it.
- Pop your stash on the old branch if you still need those edits: `git switch phase/20-release; git stash pop`.

## Rollback notes

- **Database:** there is nothing to undo. 0025–0031 only add things, and 0.2.0 apps keep working on them. Never
  run DROP statements on prod. If a migration fails partway, don't apply later numbers. Check `list_migrations`,
  then fix forward with a new numbered file.
- **Pausing a new job:**

  ```sql
  select cron.unschedule('monthly-summary');
  select cron.unschedule('settle-nudges');
  ```

  To turn a job back on, run the `cron.schedule(...)` line from the end of 0030 or 0026.
- **`send-push`:** to go back, deploy the 0.2.0 version from `main` before the merge:

  ```powershell
  git worktree add ..\w-020 da2848d
  cd ..\w-020
  npx supabase@latest functions deploy send-push --project-ref $ref --no-verify-jwt --use-api
  ```

  The new version also works with the old wording, so this is rarely needed.
- **App:** Android doesn't install a lower version code over a higher one. To put 0.2.0 back on a phone, uninstall,
  then install 0.2.0 and sign in. Synced data comes back from the server; changes still waiting on that phone are
  lost. Prefer a quick 0.3.1.
- **GitHub:** a draft can be edited or deleted at any time. A published release can be marked pre-release or
  deleted, with its tag deleted too.

## Also open (not blocking this release)

- Android developer verification (sideload rules in India): register package `com.unizoy.splitify` and the release
  key's SHA-256 before Google's rollout.
- The Free plan pauses after 7 days without activity. Pro (see step 9) avoids that.
- Move the repo out of OneDrive (for example `C:\src\splitify-free-forever`). OneDrive keeps bringing back a stale
  `.git\index.lock`.
