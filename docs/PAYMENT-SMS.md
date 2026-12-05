# Payment SMS suggestions

When the bank texts "Sent Rs.250.50 … To TEST SHOP …", Splitify shows **"Paid ₹250.50 to Test Shop. Add this
expense?"** in Notifications (and as an Android notification). Tapping it opens Add expense with the amount, the
payee as the description and the day filled in; the person picks the group and split and taps Save. Nothing is
added automatically. Opt-in, Android only, and only in builds made with the SMS switch (below).

## How it works

| Piece | Where |
|---|---|
| Incoming SMS → suggestion (in memory; the text is never stored) | `android/.../sms/PaymentSmsReceiver.kt` |
| Strict parser: bank sender IDs only, debits only, exactly one amount | `android/.../sms/PaymentSmsParser.kt` |
| Duplicate check (bank reference, same message, same amount/account/payee within 10 min) | `android/.../sms/DuplicateCheck.kt` |
| Phone-only store (opt-in flag, waiting suggestions, hashes) | `android/.../sms/PaymentSmsStore.kt` |
| Android notification → `splitify://expense/new?suggestion=<id>` | `android/.../sms/PaymentSmsNotifier.kt` |
| Channel `splitify/payment_sms` | `PaymentSmsBridge.kt`, `lib/core/platform/payment_sms.dart` |
| "Payments to add" in Notifications, opt-in in Notification settings | `lib/features/payment_sms/` |
| Prefilled editor; Save removes the suggestion (added once) | `expense_editor_screen.dart` (`suggestionId`) |

- **Skipped:** OTPs, credits, refunds, reversals, cashback, failed/declined payments, collect requests, mandates,
  auto-pay and bill reminders, ATM withdrawals, other currencies, messages with no amount or more than one
  possible amount (balances and limits are ignored), and SMS from ordinary phone numbers (spoofing). Test copies
  (`.qa`) also accept phone-number senders so a synthetic SMS from another phone can be used.
- **Permissions:** `RECEIVE_SMS` only (no `READ_SMS`, no inbox, no sending), asked when the person turns the
  feature on, after an explanation. The receiver is disabled until then and requires `BROADCAST_SMS`, so only
  Android can deliver to it. `POST_NOTIFICATIONS` is asked too (Android 13+); declining it only loses the status-bar
  notification. Declined/blocked/restricted permissions are explained in the app; adding expenses by hand is
  unaffected.
- **Privacy:** see `docs/PRIVACY.md` ("Payment SMS suggestions"). Off or sign-out deletes everything waiting.

## Why this approach (checked 2026-12-05)

- **SMS User Consent / SMS Retriever APIs** (Play services) only hand over one-time codes; they cannot read bank
  debit messages.
- **Notification listener** (reading the Messages app's notifications) needs access to *every* notification, is
  hidden for one-time codes on Android 15, and is blocked by the same Play Protect rule below. More access, same
  problems: rejected.
- **`RECEIVE_SMS` broadcast receiver**: the least access that works offline, in the background, with no other app
  involved. Chosen.

## Where it can ship

| Channel | Viable? |
|---|---|
| **Test APK installed with `adb install`** (or Android Studio) | Yes. Verified on the API 36 emulator. |
| **APK downloaded on a phone (browser, WhatsApp, Files) in India** | Usually **blocked**: Google Play Protect's enhanced fraud protection (India, rolling out since Oct 2024) blocks installs from internet sideloading sources of apps that declare `RECEIVE_SMS`/`READ_SMS`, notification-listener or accessibility services (D-028). If it does install, Android 15+ may still treat SMS as a restricted setting: App info → ⋮ → **Allow restricted settings**, then allow SMS. |
| **Google Play** | Only with an approved **SMS Permissions Declaration**. Play lists "SMS-based money management (apps that track and manage budget)" as a possible *temporary* exception for `RECEIVE_SMS`, granted case by case, only when it is the app's core functionality and there is no alternative. For an expense-*splitting* app where this is an optional extra, approval is unlikely. |

So the **standard release APK stays without any SMS permission** (default; `tool/build_release.ps1` still fails
an APK that declares one), and the feature is built in only on purpose:

```powershell
# Release APKs with the feature (adb installs / a future approved Play listing). READ_SMS/SEND_SMS stay forbidden.
powershell -File tool\build_release.ps1 -EnvFile secrets/env.prod.json -SmsSuggestions
# Same switch for any build: -PsplitifySmsSuggestions=true or SPLITIFY_SMS_SUGGESTIONS=true.
# Debug and profile builds always include it.
```

Without the switch the app hides the setting entirely (nothing is presented as automatic when it is not).

Sources: [Play: Use of SMS or Call Log permission groups](https://support.google.com/googleplay/android-developer/answer/10208820),
[Google: enhanced fraud protection pilot in India](https://blog.google/intl/en-in/products/launching-enhanced-fraud-protection-pilot-in-india/),
[Android 15 restricted settings for sideloaded apps](https://www.androidauthority.com/android-15-restricted-settings-sideloading-3481098/),
`planning/research/09-payment-capture.md` (bank SMS formats).

## Testing

- Kotlin parser, duplicates, rupee format: `cd android; .\gradlew.bat :app:testDebugUnitTest --tests "com.unizoy.splitify.sms.*"`
- Dart: `flutter test test/features/payment_sms test/core/platform/payment_sms_channel_test.dart`
- Emulator (synthetic SMS, free): `adb emu sms send VM-HDFCBK "Sent Rs.250.50 From HDFC Bank A/C *1234 To TEST SHOP On 05/12/26 Ref 612345678922"`
- Real phone, free: install the `.qa` test copy with `adb install`, turn it on, then text the phone from another
  phone with a bank-style message like the one above (test copies accept phone-number senders).
