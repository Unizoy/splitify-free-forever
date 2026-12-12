# Changelog

All notable changes are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).
Versions are git tags (for example `v1.0.0`), not branches.

## [Unreleased]

### Added

- **Payment SMS suggestions (test builds only).** When the phone gets a bank or UPI SMS about a payment you made,
  Splitify suggests it in Notifications and as an Android notification: "Paid ₹250.50 to Test Shop. Add this
  expense?". Tapping it opens a prefilled expense. You choose the group and split and tap Save. Nothing is added
  on its own. Credits, refunds, failed payments, OTPs, unclear amounts and duplicates are ignored. The SMS text is
  never stored or uploaded. Off by default, and only in builds made with `SPLITIFY_PAYMENT_SMS`; release APKs
  still ask for no SMS permission. See `docs/payment-sms.md`.

## [0.3.2] - 2026-11-29

- **New logo** everywhere: app icon, splash screen, notification icon, home-screen widget and inside the app.
- **Sign-in fixes:** clear messages when Google sign-in fails; the code field reopens the keyboard when tapped
  again; if you used Google before, signing in with an email code reminds you of that and uses the same account.

The production server was updated on 2026-11-29 (migrations 0025–0031 and `send-push`).

## [0.3.0] - Not released on its own (shipped as 0.3.2)

Simpler screens, plus every Splitwise Pro feature for free. To update from 0.2.0, install the same kind of APK
you had (most phones: arm64-v8a). Your data stays. The first start after the update downloads your groups once
more. The server needs the 0.3.0 update first (migrations 0025–0031; see `docs/RELEASE-0.3.0.md`).

### Added

**Adding expenses**

- **Split by items:** enter a bill's items and who had what. Tax, service charge, tip and discount are shared in
  proportion.
- **Scan a receipt:** take or pick a photo of a bill. The phone reads the total, date, shop name and items, even
  offline, and the picture is not uploaded for this. Works for receipts in Latin script.
- **Several photos and PDFs per expense:** up to 10 files (25 MB). Tap a photo to see it at full size. PDFs open
  page by page in the app, or in another app. Removing a file can be undone.
- **One tap for two people:** with just one other person you get quick answers, such as "You paid, split
  equally" or "They owe the full amount".
- **Several friends without a group:** pick more than one friend under "With you and". The expense shows on each
  friend's page, and no group is needed.
- **Pick people from your contacts:** Android's own contact picker. Only the name you pick comes into the app, so
  the app asks for no contacts permission.
- **Default payer:** "Save as group default" in the Paid by / split sheet remembers who usually pays and how you
  split.
- **Share to Splitify:** share a bill photo, or a UPI app's "Paid ₹250 to …" message, from another app to start an
  expense.
- **Category trend** on an expense's page: that category's last three months in the group.
- **Restore from the page:** a deleted expense or payment opened from Activity says "Deleted" and has a Restore
  button.

**Settling up and friends**

- **Settle everything with a friend:** one payment across all your shared groups ("Everything with Asha · 2
  groups"). Part payments go to the biggest group balance first. Pay via UPI makes one link for the total, and the
  friend gets one notification.
- **Friend codes:** your own QR code and link. Scanning a friend's code makes you friends on both phones.
- **Share a reminder:** for people without the app, a ready-made message for WhatsApp or any app, with your UPI
  link for rupee amounts. "Share instead" appears when a push can't be sent.
- **Settled items fold away** on friend and group pages once everyone is square ("Show settled items").

**Groups**

- **Who owes whom** at the top of the group page, up to three lines.
- **Group notes:** one shared text page per group (a whiteboard). It works offline.
- **Trip dates and settle-up reminders:** start and end dates for trips. Reminders come weekly, monthly or the day
  after a trip ends, at 10:00 India time, to people who still owe or are owed.
- **Groups filter:** All, Outstanding, I owe, Owe me.
- **Search from a group's page.**

**Money views and your data**

- **Show in INR:** Home and friend pages can show totals in rupees, using only the rates saved with each expense
  (never recalculated). Amounts without a saved rate are listed separately.
- **Monthly summary:** a card in Activity during the first week of each month. An optional push on the 1st is off
  by default.
- **Search everything:** payments and comments too, with type chips and your last five searches.
- **Insights:** "Category over time" over 12 months, and "Who paid" per month in a group.
- **Totals by month:** use ‹ › to go month by month in a group's Totals tab.
- **Download my data:** a `.zip` made on your phone (it works offline) with a JSON backup of every group and a CSV
  per group. The format is in `docs/backup-format.md`.
- **Crash reports:** the app can send crash reports (Firebase Crashlytics) so crashes get fixed. They hold no
  personal data. Turn them off in Account → Settings.

### Changed

- **Add expense is one screen, like Splitwise.** The + button opens it at once with the description ready to type.
  The amount uses the phone's number keyboard. "Paid by and split" is one sheet, and the Date, Notes, Receipt and
  Repeat chips sit above the keyboard. Save always works and points at anything that's missing. Back asks before
  throwing away changes, and only if you made some. The "Add to which group?" sheet and calculator maths in the
  amount field are gone; the loan form keeps its keypad.
- **Simpler flows everywhere:**
  - Recording a payment or a loan is one screen.
  - Settle up starts from a list of balances.
  - The payment page is compact.
  - Default split is a sheet.
  - Creating or editing a group is one screen.
  - The invite sheet has a link with Copy.
  - Join is one code field with Paste and Scan QR.
  - Adding a friend and editing your profile are one sheet and one screen.
  - Splitwise import takes three steps.
  - The Account tab is the settings list itself, without the "Your stats" card.
  - Activity has one line of filters and compact rows.
  - Notification settings and Security are grouped cards.
- The "all settled" celebration is shorter (1.4 s) and can be skipped. It plays only when you are fully square.
- **Every phone size:** checked from small phones (320 dp) to tablets and text sizes 0.85 to 2.0.
  - Tablets and open foldables keep a phone-width column.
  - Contrast is better.
  - Amounts line up in columns.
  - Labels never break in the middle of a word.
- **Motion and touch:** short animations (under 300 ms) only where something changes, and none when "Remove
  animations" is on. A check mark draws itself when you save. Taps, saves and errors give a light vibration.
- **Faster:**
  - With 50 groups, Home shows its cards in 1.3 s (was 8.5 s).
  - No stutter while syncing.
  - The editor opens in 99 ms (was 158 ms).
  - Insights opens in 66 ms (was 316 ms).
  - Start-up is about 25 % quicker.
- **Download size:** the arm64 APK is about 25 MB (0.2.0: 17.8 MB). Most of the difference is the on-device
  receipt reader. The universal APK no longer carries emulator (x86) libraries.

### Fixed

- Saving an expense without a description could lose the amount or not show it. Now both fields show an error
  inline.
- Tapping the description showed the keyboard and the number pad on top of each other.
- Settling up with someone who had left the group opened a broken screen.
- Your saved profile photo did not show on the profile screen or the Account tab.
- Avatar initials could use digits ("E8"). They now use letters only.
- Payments recorded before 05:30 in the morning were dated "Yesterday", and "this month" used the wrong month.
- A notification about a deleted expense or payment opened the group instead of that record.
- A new trip group showed both "created" and "updated" in Activity.
- A friend-code link opened while signed out was forgotten after signing in.
- "Settle everything" could save only some of its payments if it failed partway. Now it saves all or nothing.
- The tab bar no longer overflows on very small phones.
- The exchange-rate refresh no longer crashes during sign-in.
- Restore is no longer offered in archived groups.
- A sync could miss changes from another phone that finished saving a moment late (S-467). The bell could miss
  late notifications the same way.
- Losing access to a group no longer leaves its uploads stuck in the queue.
- After an edit was lost or sent twice, the phone now fetches the group again, so it matches the server.
- CSV export and import keep apostrophes. Splitwise exports with a "Total balance" line import correctly.
- Links with broken characters no longer crash the app.
- Long names and notes are cut between whole characters (no broken emoji). The group-notes limit counts
  characters the same way the server does.
- Animations that were never cleaned up leaked memory.

### Security

- A group member could overwrite another member's attachment file. Now only the uploader can replace their own
  file (S-468).
- A batch id seen in a notification could be replayed to re-send other people's push notifications. Fixed
  (S-469).
- Attachments are in a private bucket:
  - only group members can open them;
  - only files the app registered can be uploaded;
  - nobody can delete them;
  - size limits are checked on the server.
- Friend codes: only you can read yours. Wrong codes count toward the same 10-per-hour limit as group invites, and
  you can reset your code at any time.
- Hidden groups for several friends can't be switched to or from normal groups. People from groups you're not in
  stay name-only, and each person can create at most 100 such groups a day.
- Crash reports carry only the error type and stack trace: never messages, names, amounts or email addresses.
- The app's data is left out of Android backup and phone-to-phone copy. The database, the saved sign-in and the
  app-lock keys stay on the phone. Pictures shared to Splitify are accepted only through Android's content links.
- Debug logs no longer contain database values or quoted text.
- More attack tests for the server: 33 SQL test files with 1,221 checks.

## [0.2.0] - 2026-11-26

### Removed

- **Payment bubble** (and with it "Payments to add", the Account row and its settings screen). It will come back
  later in a separate release. There is now one Android build: the app asks for no accessibility,
  notification-access, "display over other apps" or SMS permission. Payments the bubble had kept on the phone are
  deleted when you update.

## [1.0.0] - Unreleased

### Added

- **Sign-in** with Google or a one-time email code.
- **Groups and people**: groups with covers, name-only members, invite codes, claiming a name-only member from a
  real account, and friends.
- **Expenses**: five split types, multiple payers, loans, receipt photos, categories and notes.
- **Balances**: balances per currency, an optional simplify-debts view per currency, settle up, and Pay via UPI
  (a payment is recorded only when you tap "Mark as paid").
- **Offline-first sync**: works offline, a local change queue sent in order, "not synced yet" markers, last save
  wins with both versions kept.
- **History and comments**: edit history, restore of deleted items, and comments on expenses and payments.
- **Notifications**: in-app notifications from the activity log, push notifications, per-user settings and
  payment reminders.
- **Currencies**: many currencies, daily exchange rates from the server, rates saved with each expense, and a
  typed rate when offline.
- **Repeating expenses**: copies added automatically by the server.
- **Search**, **charts** (insights) and **CSV export**.
- **Splitwise import** from CSV.
- **App lock** with biometrics or the device PIN.
- **Home-screen widget** with a balance summary.
- **Automatic categories**: the description picks the category ("Swiggy" → Takeaway), and a category you pick by
  hand is remembered on the phone.
- **Backend** in `supabase/`: migrations, three Edge Functions and SQL tests, so anyone can self-host.
- A privacy policy in `docs/PRIVACY.md`.

### Security

- Row Level Security on every table.
- An attack test suite (`supabase/tests/190_attack.test.sql`) and payload size limits.
- Storage object name checks and per-user folder rules.
- Only the publishable key ships in the app.
