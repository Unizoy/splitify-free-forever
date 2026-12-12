# Payment SMS suggestions (opt-in build)

When the phone gets a bank or UPI SMS about a payment you made, Splitify can suggest it as an expense:
"Paid ₹250.50 to Test Shop. Add this expense?". The suggestion shows in **Splitify → Notifications** and as an
Android notification. Tapping it opens a new expense with the amount, payee and date filled in. You pick the group
and the split and tap **Save**. Nothing is added on its own.

The feature is **not in the default build**. Release APKs from `tool/build_release.ps1` and a plain
`flutter build apk` ask for no SMS permission, and the release script fails if one does. It is turned on with a
build switch, and then the user still has to turn it on in the app.

## Why it is a separate build

- **Google Play.** `RECEIVE_SMS` is a restricted permission. Play allows it only for the default SMS app or for an
  approved exception, and only for the app's core feature. "SMS-based money management" is one of the listed
  exceptions, but Google reviews each app, and Splitify's core feature is splitting, so approval is unlikely. A Play
  build should not declare it. See the Play policy on
  [SMS and Call Log permissions](https://support.google.com/googleplay/android-developer/answer/10208820).
- **Sideloaded APKs in India.** Play Protect's enhanced fraud protection blocks installs from browsers, messaging
  apps and file managers when the APK declares `RECEIVE_SMS` (or `READ_SMS`, notification access or accessibility).
  Installs with `adb` are not blocked
  ([Play Protect guidance](https://developers.google.com/android/play-protect/warning-dev-guidance)).
- **Restricted settings** (Android 13+). For an app installed from a browser or file manager, Android may grey out
  the SMS permission until the user turns on App info → ⋮ → **Allow restricted settings**. Apps installed with
  `adb` are exempt.

So it is meant for test builds installed with `adb`, not for GitHub Releases or the Play Store.

## Build

The switch is the `SPLITIFY_PAYMENT_SMS` environment variable, or the Gradle property `-PsplitifyPaymentSms`:

| Value | What the APK gets |
| --- | --- |
| *(unset)* | No SMS permission, no receiver. Settings show that this version can't read SMS. |
| `on` | `RECEIVE_SMS` and the receiver. Only SMS from bank sender IDs (`VM-HDFCBK`, `AX-ICICIB`, …) count. |
| `test` | Like `on`, and SMS from phone numbers count too, so you can test with `adb emu sms send` or a second phone. Never ship this one. |

A side-by-side test copy (`com.unizoy.splitify.qa`) with the feature:

```bash
SPLITIFY_PAYMENT_SMS=test SPLITIFY_APP_ID_SUFFIX=.qa \
  flutter build apk --release --dart-define-from-file=secrets/env.dev.json
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

The overlay manifest is `android/app/src/paymentSms/AndroidManifest.xml`, added by `android/app/build.gradle.kts`
only when the switch is set. Check an APK with
`aapt2 dump badging <apk> | grep -E "uses-permission|package"`.

## How it works

- `PaymentSmsReceiver` (Kotlin) gets each new SMS from Android. If the user hasn't turned the feature on, it does
  nothing. Otherwise `PaymentSmsParser` looks for a payment the user made. It ignores credits, refunds, cashback,
  failed, pending or reversed payments, payment requests, future debits, OTP messages, ATM withdrawals, amounts
  that are not in rupees, and messages with no amount or more than one amount.
- Only the result is kept, in the app's private storage (`splitify_payment_sms` shared preferences): amount, payee,
  times, the sender ID and SHA-256 hashes of the text and of the bank reference, used to spot duplicates. **The SMS
  text is never stored, logged or uploaded.** The receiver runs even when the app is closed.
- These count as duplicates and are not suggested again: the same SMS, the same bank reference, or the same amount
  within 10 minutes with a matching payee (one payment, two SMS: bank and UPI app). Suggestions are kept 30 days,
  100 at most.
- Xiaomi, Redmi and POCO phones (and Oppo, Realme, OnePlus, Vivo and similar) don't start a closed app for an
  incoming SMS unless **Autostart** ("Allow background activity") is on for it in App info. Without it, Android
  skips the receiver ("Security_WakePath Restrict" on a POCO). On those phones the Payment SMS settings say so,
  with a button to App info.
- Dart reads them over the `splitify/payment_sms` method channel (`lib/features/payment_sms/`). The expense editor
  opens with `/expense/new?suggestion=<id>`. After **Save**, the suggestion is marked added and its notification
  goes away. **Dismiss** in Notifications hides it. Signing out deletes all suggestions.

## Test without spending money

Use made-up messages only, never real bank SMS.

1. Build with `SPLITIFY_PAYMENT_SMS=test` and install with `adb install`.
2. In the app: Account → Notifications → **Payment SMS** → turn it on, read the note, **Allow SMS access**, then
   allow Android's SMS and notification prompts.
3. Send an SMS to the emulator:

   ```bash
   adb emu sms send 5551234 "Sent Rs.250.50 From HDFC Bank A/C *1234 To Test Shop On 12/12/26 Ref 434512345678 Not You? Call 18002586161"
   ```

   On a real phone, send the same text from a second phone instead.
4. You should see one notification "Paid ₹250.50 to Test Shop" and one row in Splitify → Notifications. Tap it,
   pick a group, **Save**.
5. Things that must not make a suggestion: the same SMS again, a credit ("Rs.500.00 credited to your A/c …"), an
   OTP, a refund, a failed payment, a payment request, or a chat message with an amount.

No Supabase settings at hand? `integration_test/support/offline_main.dart` is the real app with no backend,
already signed in as a local test person. Groups and expenses stay on the phone ("not synced yet"):

```bash
SPLITIFY_PAYMENT_SMS=test SPLITIFY_APP_ID_SUFFIX=.qa flutter build apk --release \
  -t integration_test/support/offline_main.dart --dart-define-from-file=secrets/env.example.json
```

Tests: `flutter test test/features/payment_sms` (Dart) and, from `android/`,
`./gradlew :app:testDebugUnitTest --tests 'com.unizoy.splitify.paymentsms.*'` (parser and duplicate rules).
