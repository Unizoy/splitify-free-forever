// Payment SMS suggestions on screen: the rows in Notifications, the settings switch with its explanation and
// permission outcomes, and the add-expense review that a suggestion opens (prefilled, nothing saved until
// Save, saved once).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:splitify/features/expenses/application/expense_editor_controller.dart';
import 'package:splitify/features/expenses/application/split_draft.dart';
import 'package:splitify/features/expenses/presentation/editor/expense_editor_screen.dart';
import 'package:splitify/features/groups/application/groups_providers.dart';
import 'package:splitify/features/notifications/presentation/notification_settings_screen.dart';
import 'package:splitify/features/notifications/presentation/notifications_screen.dart';
import 'package:splitify/features/payment_sms/application/payment_sms_providers.dart';
import 'package:splitify/features/payment_sms/domain/payment_suggestion.dart';
import 'package:splitify/ui/components/components.dart' show PillSwitch;

import '../../support/notification_fakes.dart';
import '../expenses/expense_fixtures.dart';
import '../expenses/presentation/presentation_harness.dart';
import '../notifications/presentation/notif_harness.dart';
import 'fake_payment_sms.dart';

Future<FakePaymentSmsPlatform> _notifications(
  WidgetTester t,
  FakePaymentSmsPlatform fake, {
  bool withBellRows = false,
}) async {
  final repo = FakeNotificationsRepository(rows: withBellRows ? sampleNotifRows() : const []);
  final router = await pumpNotif(
    t,
    const NotificationsScreen(),
    overrides: [
      ...notifOverrides(repo: repo),
      paymentSmsPlatformProvider.overrideWithValue(fake),
    ],
    stubs: const ['/expense/new', '/expense/:id', '/groups/:id', '/account/notifications'],
  );
  addTearDown(router.dispose);
  return fake;
}

Future<void> _settings(WidgetTester t, FakePaymentSmsPlatform fake) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await pumpNotif(
    t,
    const NotificationSettingsScreen(),
    overrides: [
      ...notifOverrides(
        repo: FakeNotificationsRepository(),
        push: FakePushMessaging(),
        remote: FakeNotificationsRemote(),
        prefs: prefs,
      ),
      groupsListProvider.overrideWithValue(const AsyncData([])),
      paymentSmsPlatformProvider.overrideWithValue(fake),
    ],
    height: 3200,
  );
  await reveal(t, find.byKey(const Key('payment-sms-toggle')));
}

Finder get _toggle => find.descendant(
  of: find.byKey(const Key('payment-sms-toggle')),
  matching: find.byType(PillSwitch),
);

PillSwitch _switch(WidgetTester t) => t.widget<PillSwitch>(_toggle);

void main() {
  group('Notifications', () {
    testWidgets('shows a pending suggestion as a sentence with its source and time', (t) async {
      await _notifications(t, FakePaymentSmsPlatform(enabled: true, items: [sampleSuggestion()]));
      expect(find.text('PAYMENT SUGGESTIONS'), findsOneWidget);
      expect(find.text('Paid ₹250.50 to Test Shop. Add this expense?'), findsOneWidget);
      expect(find.textContaining('HDFCBK SMS · 9:30'), findsOneWidget);
      // Only a suggestion: no "No notifications yet" under it.
      expect(find.byKey(const Key('notifications-empty')), findsNothing);
    });

    testWidgets('no payee: amount only; test sender says so', (t) async {
      await _notifications(
        t,
        FakePaymentSmsPlatform(items: [sampleSuggestion(payee: null, source: null)]),
      );
      expect(find.text('Paid ₹250.50. Add this expense?'), findsOneWidget);
      expect(find.textContaining('Test SMS from a phone number'), findsOneWidget);
    });

    testWidgets('a tap opens the prefilled review; nothing is marked added', (t) async {
      final fake = await _notifications(t, FakePaymentSmsPlatform(items: [sampleSuggestion()]));
      await t.tap(find.byKey(const ValueKey('payment-suggestion-open-s1')));
      await settle(t);
      expect(find.text('at /expense/new?suggestion=s1'), findsOneWidget);
      expect(fake.added, isEmpty);
      expect(fake.items.single.isPending, isTrue);
    });

    testWidgets('x dismisses it', (t) async {
      final fake = await _notifications(t, FakePaymentSmsPlatform(items: [sampleSuggestion()]));
      await t.tap(find.byKey(const ValueKey('payment-suggestion-dismiss-s1')));
      await settle(t);
      expect(fake.dismissed, ['s1']);
      expect(find.byKey(const ValueKey('payment-suggestion-s1')), findsNothing);
      expect(find.text('Suggestion dismissed'), findsOneWidget);
    });

    testWidgets('suggestions sit above the bell rows', (t) async {
      await _notifications(
        t,
        FakePaymentSmsPlatform(items: [sampleSuggestion()]),
        withBellRows: true,
      );
      final suggestion = t.getTopLeft(find.byKey(const ValueKey('payment-suggestion-s1'))).dy;
      expect(suggestion, lessThan(t.getTopLeft(find.text('TODAY')).dy));
    });

    testWidgets('switched on without the SMS permission: a paused note with Fix', (t) async {
      await _notifications(
        t,
        FakePaymentSmsPlatform(enabled: true, permission: SmsPermission.blocked),
      );
      expect(find.byKey(const Key('payment-sms-paused')), findsOneWidget);
      await t.tap(find.byKey(const Key('payment-sms-fix')));
      await settle(t);
      expect(find.text('at /account/notifications'), findsOneWidget);
    });

    testWidgets('a build without SMS access adds nothing to Notifications', (t) async {
      await _notifications(t, FakePaymentSmsPlatform(available: false));
      expect(find.byKey(const Key('payment-suggestions')), findsNothing);
      expect(find.byKey(const Key('notifications-empty')), findsOneWidget);
    });
  });

  group('settings', () {
    testWidgets('not in this build: explained, switch disabled, manual entry mentioned', (t) async {
      await _settings(t, FakePaymentSmsPlatform(available: false));
      expect(find.text('Not in this version of Splitify.'), findsOneWidget);
      expect(find.textContaining('add every expense by hand'), findsOneWidget);
      expect(_switch(t).enabled, isFalse);
    });

    testWidgets('switching on explains first; "Not now" asks Android nothing', (t) async {
      final fake = FakePaymentSmsPlatform();
      await _settings(t, fake);
      expect(find.textContaining('Off. Splitify can spot payments'), findsOneWidget);
      await t.tap(_toggle);
      await settle(t);
      expect(find.byKey(const Key('payment-sms-disclosure')), findsOneWidget);
      expect(find.textContaining('never the SMS, and uploads nothing'), findsOneWidget);
      await tapKey(t, 'payment-sms-later');
      expect(fake.permissionRequests, 0);
      expect(fake.enabled, isFalse);
    });

    testWidgets('"Allow SMS access" → Android allows → on', (t) async {
      final fake = FakePaymentSmsPlatform();
      await _settings(t, fake);
      await t.tap(_toggle);
      await settle(t);
      await tapKey(t, 'payment-sms-allow');
      expect(fake.permissionRequests, 1);
      expect(fake.enabled, isTrue);
      expect(find.text('Payment suggestions are on'), findsOneWidget);
      expect(find.textContaining('On. New payments show in Notifications'), findsOneWidget);
    });

    testWidgets('Android refuses → stays off with a message', (t) async {
      final fake = FakePaymentSmsPlatform(answer: SmsPermission.denied);
      await _settings(t, fake);
      await t.tap(_toggle);
      await settle(t);
      await tapKey(t, 'payment-sms-allow');
      expect(fake.enabled, isFalse);
      expect(find.textContaining("SMS access wasn't allowed"), findsOneWidget);
      expect(_switch(t).value, isFalse);
    });

    testWidgets('blocked → how to allow it in App info, with a button there', (t) async {
      final fake = FakePaymentSmsPlatform(permission: SmsPermission.blocked);
      await _settings(t, fake);
      await t.tap(_toggle);
      await settle(t);
      await tapKey(t, 'payment-sms-allow');
      expect(find.byKey(const Key('payment-sms-blocked')), findsOneWidget);
      expect(find.textContaining('Allow restricted settings'), findsOneWidget);
      await tapKey(t, 'payment-sms-open-settings');
      expect(fake.settingsOpened, 1);
    });

    testWidgets('on with notifications blocked and a test build: both said', (t) async {
      await _settings(
        t,
        FakePaymentSmsPlatform(
          enabled: true,
          permission: SmsPermission.granted,
          notificationsAllowed: false,
          testSenders: true,
        ),
      );
      expect(find.textContaining('suggestions only show in Notifications'), findsOneWidget);
      expect(find.textContaining('Test build'), findsOneWidget);
    });

    testWidgets('Xiaomi-like phone, on: says to allow Autostart, with a button to App info', (
      t,
    ) async {
      final fake = FakePaymentSmsPlatform(
        enabled: true,
        permission: SmsPermission.granted,
        autostartHint: true,
      );
      await _settings(t, fake);
      expect(find.byKey(const Key('payment-sms-autostart')), findsOneWidget);
      expect(find.textContaining('Autostart'), findsOneWidget);
      await tapKey(t, 'payment-sms-autostart-open');
      expect(fake.settingsOpened, 1);
    });

    testWidgets('no Autostart note when off, or on phones that need none', (t) async {
      await _settings(t, FakePaymentSmsPlatform(autostartHint: true));
      expect(find.byKey(const Key('payment-sms-autostart')), findsNothing);
      await _settings(t, FakePaymentSmsPlatform(enabled: true, permission: SmsPermission.granted));
      expect(find.byKey(const Key('payment-sms-autostart')), findsNothing);
    });

    testWidgets('switching off needs no confirmation', (t) async {
      final fake = FakePaymentSmsPlatform(enabled: true, permission: SmsPermission.granted);
      await _settings(t, fake);
      await t.tap(_toggle);
      await settle(t);
      expect(fake.enabled, isFalse);
      expect(find.byKey(const Key('payment-sms-disclosure')), findsNothing);
    });
  });

  group('review', () {
    // An empty new expense in the Goa trip (the person picks the group; here it is already picked).
    final unpicked = sampleDraft(
      expenseId: null,
      amount: '',
      description: '',
      split: SplitDraft.initial(ids, 2),
    );

    // Like pumpEditor, with the fake platform in the app scope (the suggestion actions live there).
    Future<EditorHandle> review(WidgetTester t, FakePaymentSmsPlatform fake) async {
      usePhone(t);
      await t.pumpWidget(const SizedBox());
      final handle = EditorHandle();
      await t.pumpWidget(
        expenseApp(
          const PushHost(ExpenseEditorScreen(groupId: gid, suggestionId: 's1')),
          overrides: [
            paymentSmsPlatformProvider.overrideWithValue(fake),
            expenseEditorProvider(newArgs).overrideWith(() {
              final c = FixedEditorController(newArgs, unpicked);
              handle.controller = c;
              return c;
            }),
          ],
        ),
      );
      await t.tap(find.byKey(const Key('open')));
      await settle(t);
      return handle;
    }

    testWidgets('prefills amount, payee and day; shows where it came from', (t) async {
      final h = await review(t, FakePaymentSmsPlatform(items: [sampleSuggestion()]));
      await settle(t);
      // The editor's input style (no trailing zeros, like editing a saved ₹250.50): 25050 paise.
      expect(h.draft.amountText, '250.5');
      expect(h.draft.total, 25050);
      expect(h.draft.description, 'Test Shop');
      expect(h.draft.currency, 'INR');
      expect(h.draft.date, DateTime(2026, 11, 21));
      expect(t.widget<TextField>(fieldIn('expense-amount')).controller!.text, '250.5');
      expect(find.byKey(const Key('expense-suggestion-note')), findsOneWidget);
      expect(find.textContaining('From a HDFCBK SMS'), findsOneWidget);
      expect(h.controller!.saves, 0);
    });

    testWidgets('backing out saves nothing, asks nothing and keeps the suggestion', (t) async {
      final fake = FakePaymentSmsPlatform(items: [sampleSuggestion()]);
      final h = await review(t, fake);
      await settle(t);
      await t.tap(find.byTooltip('Back'));
      await settle(t);
      expect(find.byKey(const Key('open')), findsOneWidget, reason: 'back on the host page');
      expect(h.controller!.saves, 0);
      expect(fake.added, isEmpty);
      expect(fake.items.single.isPending, isTrue);
    });

    testWidgets('Save adds it once and marks the suggestion added', (t) async {
      final fake = FakePaymentSmsPlatform(items: [sampleSuggestion()]);
      final h = await review(t, fake);
      await settle(t);
      await t.tap(find.byKey(const Key('expense-save-top')));
      await settle(t, 12);
      expect(h.controller!.saves, 1);
      expect(fake.added, {'s1': 'new-id'});
      expect(find.byKey(const Key('open')), findsOneWidget);
    });

    testWidgets('already added (e.g. its notification tapped later): says so, prefills nothing', (
      t,
    ) async {
      final fake = FakePaymentSmsPlatform(
        items: [sampleSuggestion(status: SuggestionStatus.added)],
      );
      final h = await review(t, fake);
      await settle(t);
      expect(find.text('This payment was already added or dismissed.'), findsOneWidget);
      expect(find.byKey(const Key('open')), findsOneWidget, reason: 'the review closed');
      expect(h.controller!.saves, 0);
    });

    testWidgets('added from another screen meanwhile: Save does not add it again', (t) async {
      final fake = FakePaymentSmsPlatform(items: [sampleSuggestion()]);
      final h = await review(t, fake);
      await settle(t);
      await fake.markAdded('s1', 'other');
      await t.tap(find.byKey(const Key('expense-save-top')));
      await settle(t, 12);
      expect(h.controller!.saves, 0);
      expect(find.text('This payment was already added or dismissed.'), findsOneWidget);
    });
  });

  testWidgets('the bell badge counts waiting suggestions', (t) async {
    final fake = FakePaymentSmsPlatform(
      items: [
        sampleSuggestion(),
        sampleSuggestion(id: 's2'),
      ],
    );
    final container = ProviderContainer(
      overrides: [paymentSmsPlatformProvider.overrideWithValue(fake)],
    );
    addTearDown(container.dispose);
    final sub = container.listen(paymentSuggestionsProvider, (_, _) {});
    addTearDown(sub.close);
    await t.pump();
    await t.pump();
    expect(container.read(pendingSuggestionCountProvider), 2);
  });
}
