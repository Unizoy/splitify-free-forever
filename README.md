# Splitify Free Forever

Splitify is a free and open-source app for splitting expenses with friends, flatmates and groups. It is made for
India first (rupees, UPI) and works with other currencies too. You can track shared costs, see who owes whom and
settle up. It works offline. No ads, no limits, free forever.

## Features

Everything Splitwise Pro has, free.

- Sign in with Google or a one-time code sent by email.
- **Add an expense on one screen.** Split it equally, by exact amounts, percentages, shares, adjustments or by
  items (tax and tip shared in proportion), with one or several payers. Two-person expenses take one tap.
- **Scan a receipt** on the phone, even offline, and attach several photos and PDFs to an expense.
- Groups for trips, homes and couples, with covers, trip dates, shared notes, settle-up reminders and a filter.
  Add people by name or from your contacts (names only); they can claim their spot later through an invite or QR.
- Friends: balances with each person across all groups, expenses with several friends and no group, friend codes
  (QR), and "settle everything" with one friend in one go.
- Balances per currency, with an optional "simplify debts" view that never changes what anyone owes overall, and
  "Show in INR" using the saved rates.
- Settle up and pay via UPI. A payment is recorded only when you tap "Mark as paid". Reminders as push, or as a
  message you share with people who don't use the app.
- Works offline: everything is saved on the phone first and syncs when you are back online.
- Edit history, restore for anything deleted, and comments on expenses and payments.
- Push and in-app notifications, and an optional monthly summary.
- Other currencies, with the exchange rate saved on each expense.
- Repeating expenses, automatic categories ("Swiggy" → Takeaway) and a default payer per group.
- Search everything (expenses, payments, comments), spending charts and trends, and totals by month.
- Download all your data as a backup (JSON + CSV), and import from a Splitwise CSV export.
- App lock, home-screen widget, light and dark themes. Works on small phones, tablets and with large text.
- Optional crash reports with no personal data (you can turn them off).

## Screenshots

| | | |
| --- | --- | --- |
| ![Groups home with your overall balance](docs/screenshots/groups.webp) | ![A group's expense list](docs/screenshots/expenses.webp) | ![Choosing how to split an expense](docs/screenshots/split.webp) |
| ![Who owes whom in a group](docs/screenshots/balances.webp) | ![Spending by category](docs/screenshots/insights.webp) | ![Account and wallet card](docs/screenshots/account.webp) |

## Status

Android first. Release APKs are published on GitHub Releases. There is no Play Store listing yet. iOS may come
later.

The app asks for no accessibility, notification-access, "display over other apps" or SMS permission, so Google
Play Protect's fraud protection in India lets the APK install. Payment SMS suggestions (a debit SMS becomes "Paid
₹250.50 to Test Shop. Add this expense?") are only in test builds made with a build switch, never in release
APKs: see [docs/payment-sms.md](docs/payment-sms.md).

## Build from source

Android only for now. You need the [Flutter SDK](https://docs.flutter.dev/get-started/install) (stable, 3.50.x),
Android Studio (SDK + emulator) and JDK 17.

```powershell
. .\tool\env.ps1                                   # Windows: fixes PATH, sets JAVA_HOME
copy secrets\env.example.json secrets\env.dev.json # then fill in your own values (git-ignored)
flutter pub get
flutter run --dart-define-from-file=secrets/env.dev.json
```

Release APKs: `powershell -File tool\build_release.ps1` builds one APK per ABI and a universal phone APK into
`build\release-apks\` (`splitify-arm64-v8a.apk`, `splitify-armeabi-v7a.apk`, `splitify-x86_64.apk`,
`splitify-universal.apk`) and checks that none of them declares a notification-listener, accessibility, overlay or
SMS permission. By hand: `flutter build apk --release --dart-define-from-file=secrets/env.dev.json`.

Run all checks (format, analyze, guards, tests, coverage, debug APK) with `.\tool\verify.ps1`.
Never commit anything from `secrets/` except `*.example.json`.

## Self-hosting

The whole backend (database schema, security rules, Edge Functions) is in `supabase/`, so you can run your own
copy. See [supabase/README.md](supabase/README.md).

## Privacy

See [docs/PRIVACY.md](docs/PRIVACY.md). In short: no ads, no trackers, no selling data.

## Contributing

Contributions are welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md) before opening an issue or pull request,
and follow our [Code of Conduct](CODE_OF_CONDUCT.md).

## Security

Please do not report security issues in public. See [SECURITY.md](SECURITY.md).

## License

[MIT](LICENSE) © Unizoy
