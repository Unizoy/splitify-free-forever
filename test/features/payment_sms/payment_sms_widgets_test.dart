// Payment SMS suggestions in the app: the "Payments to add" rows in Notifications, the opt-in in Notification
// settings (permission declined / blocked explained, nothing presented as automatic when it is not), and the
// editor they open (prefilled, nothing saved until Save, added once).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:splitify/core/platform/payment_sms.dart';
import 'package:splitify/features/expenses/application/split_draft.dart';
import 'package:splitify/features/expenses/presentation/editor/expense_editor_screen.dart';
import 'package:splitify/features/groups/application/groups_providers.dart';
import 'package:splitify/features/notifications/presentation/notification_settings_screen.dart';
import 'package:splitify/features/notifications/presentation/notifications_screen.dart';
import 'package:splitify/features/payment_sms/application/payment_sms_providers.dart';
import 'package:splitify/l10n/app_localizations_en.dart';
import 'package:splitify/ui/components/components.dart';

import '../../support/notification_fakes.dart';
import '../../support/payment_sms_fakes.dart';
import '../expenses/expense_fixtures.dart';
import '../expenses/presentation/presentation_harness.dart';
import '../notifications/presentation/notif_harness.dart';

final _l = AppLocalizationsEn();

Future<void> _notifications(WidgetTester t, FakePaymentSms sms) => pumpNotif(
  t,
  const NotificationsScreen(),
  overrides: [
    ...notifOverrides(repo: FakeNotificationsRepository()),
    paymentSmsProvider.overrideWithValue(sms),
  ],
);

Future<void> _settings(WidgetTester t, FakePaymentSms sms) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await pumpNotif(
    t,
    const NotificationSettingsScreen(),
    height: 3200,
    overrides: [
      ...notifOverrides(
        repo: FakeNotificationsRepository(),
        push: FakePushMessaging(),
        remote: FakeNotificationsRemote(),
        prefs: prefs,
      ),
      groupsListProvider.overrideWithValue(const AsyncData([])),
      paymentSmsProvider.overrideWithValue(sms),
    ],
  );
}

bool _toggleOn(WidgetTester t) => t
    .widget<PillSwitch>(
      find.descendant(
        of: find.byKey(const Key('notif-sms-toggle')),
        matching: find.byType(PillSwitch),
      ),
    )
    .value;

void main() {
  group('Notifications: payments to add', () {
    testWidgets('one row per waiting payment; tapping it opens the prefilled editor', (t) async {
      final sms = FakePaymentSms(
        enabled: true,
        permission: SmsPermission.granted,
        items: [sampleSuggestion()],
      );
      await _notifications(t, sms);
      expect(find.text(_l.smsSuggestionsTitle.toUpperCase()), findsOneWidget);
      expect(find.text('Paid ₹250.50 to Test Shop. Add this expense?'), findsOneWidget);
      expect(find.byKey(const ValueKey('sms-suggestion-s1')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('sms-suggestion-s1')));
      await settle(t);
      expect(find.text('at /expense/new?suggestion=s1'), findsOneWidget);
      expect(sms.removed, isEmpty, reason: 'opening a suggestion adds nothing');
    });

    testWidgets('a payment SMS arriving while the screen is open shows up; no payee, no "to"', (
      t,
    ) async {
      final sms = FakePaymentSms(enabled: true, permission: SmsPermission.granted);
      await _notifications(t, sms);
      expect(find.byKey(const Key('sms-suggestions')), findsNothing);
      sms.arrive(sampleSuggestion(id: 's2', amount: 8000, payee: null));
      await settle(t);
      expect(find.text('Paid ₹80. Add this expense?'), findsOneWidget);
    });

    testWidgets('"Not an expense" removes it for good', (t) async {
      final sms = FakePaymentSms(
        enabled: true,
        permission: SmsPermission.granted,
        items: [sampleSuggestion()],
      );
      await _notifications(t, sms);
      await t.tap(find.byKey(const ValueKey('sms-dismiss-s1')));
      await settle(t);
      expect(sms.removed, ['s1']);
      expect(find.byKey(const ValueKey('sms-suggestion-s1')), findsNothing);
      expect(find.text(_l.smsSuggestionDismissed), findsOneWidget);
    });

    testWidgets('paused when Android took the SMS permission away; waiting payments stay', (
      t,
    ) async {
      final sms = FakePaymentSms(enabled: true, items: [sampleSuggestion()]);
      await _notifications(t, sms);
      expect(find.byKey(const Key('sms-paused')), findsOneWidget);
      expect(find.text(_l.smsPausedTitle), findsOneWidget);
      expect(find.byKey(const ValueKey('sms-suggestion-s1')), findsOneWidget);
      await t.tap(find.byKey(const Key('sms-paused-fix')));
      await settle(t);
      expect(find.text('at /account/notifications'), findsOneWidget);
    });

    testWidgets('nothing at all when off and nothing is waiting', (t) async {
      await _notifications(t, FakePaymentSms());
      expect(find.byKey(const Key('sms-suggestions')), findsNothing);
      expect(find.byKey(const Key('notifications-empty')), findsOneWidget);
    });
  });

  group('Notification settings: opt-in', () {
    testWidgets('hidden in builds without the SMS receiver', (t) async {
      await _settings(t, FakePaymentSms(available: false));
      expect(find.byKey(const Key('notif-section-sms')), findsNothing);
    });

    testWidgets('off by default; turning on explains first, then asks Android once', (t) async {
      final sms = FakePaymentSms();
      await _settings(t, sms);
      expect(_toggleOn(t), isFalse);
      expect(sms.permissionRequests, 0, reason: 'never asked before the person opts in');
      await tapKey(t, 'notif-sms-toggle');
      expect(find.text(_l.smsOptInTitle), findsOneWidget);
      await tapText(t, _l.smsOptInContinue);
      expect(sms.permissionRequests, 1);
      expect(
        sms.notificationRequests,
        1,
        reason: 'status-bar notifications asked for only after SMS',
      );
      expect(sms.enabled, isTrue);
      expect(_toggleOn(t), isTrue);
      expect(find.text(_l.smsOn), findsOneWidget);
    });

    testWidgets('cancelling the explanation asks nothing and stays off', (t) async {
      final sms = FakePaymentSms();
      await _settings(t, sms);
      await tapKey(t, 'notif-sms-toggle');
      await t.tapAt(const Offset(200, 40));
      await settle(t);
      expect(sms.permissionRequests, 0);
      expect(sms.enabled, isFalse);
    });

    testWidgets('permission declined: stays off and says manual entry still works', (t) async {
      final sms = FakePaymentSms(answer: SmsPermission.denied);
      await _settings(t, sms);
      await tapKey(t, 'notif-sms-toggle');
      await tapText(t, _l.smsOptInContinue);
      expect(sms.enabled, isFalse);
      expect(_toggleOn(t), isFalse);
      expect(find.text(_l.smsDenied), findsOneWidget);
    });

    testWidgets('permission blocked: explains restricted settings and opens App info', (t) async {
      final sms = FakePaymentSms(permission: SmsPermission.blocked, answer: SmsPermission.blocked);
      await _settings(t, sms);
      await tapKey(t, 'notif-sms-toggle');
      await tapText(t, _l.smsOptInContinue);
      expect(sms.enabled, isFalse);
      expect(find.byKey(const Key('notif-sms-banner')), findsOneWidget);
      expect(find.textContaining('Allow restricted settings'), findsOneWidget);
      await tapKey(t, 'notif-sms-open-settings');
      expect(sms.settingsOpened, 1);
    });

    testWidgets('turning off deletes what was waiting', (t) async {
      final sms = FakePaymentSms(
        enabled: true,
        permission: SmsPermission.granted,
        items: [sampleSuggestion()],
      );
      await _settings(t, sms);
      expect(_toggleOn(t), isTrue);
      await tapKey(t, 'notif-sms-toggle');
      expect(sms.enabled, isFalse);
      expect(sms.items, isEmpty);
      expect(find.text(_l.smsOff), findsOneWidget);
    });
  });

  group('editor from a suggestion', () {
    final empty = sampleDraft(
      expenseId: null,
      amount: '',
      split: SplitDraft.initial(ids, 2),
    ).copyWith(description: '');

    Future<EditorHandle> open(WidgetTester t, FakePaymentSms sms) => pumpEditor(
      t,
      empty,
      args: newArgs,
      overrides: [
        paymentSmsProvider.overrideWithValue(sms),
        paymentSmsActionsProvider.overrideWith(PaymentSmsActions.new),
      ],
      build: (args) => const ExpenseEditorScreen(groupId: gid, suggestionId: 's1'),
    );

    testWidgets('prefills amount, payee and day; backing out saves nothing and keeps it', (
      t,
    ) async {
      final sms = FakePaymentSms(
        enabled: true,
        permission: SmsPermission.granted,
        items: [sampleSuggestion()],
      );
      final h = await open(t, sms);
      // The editor's own amount form (ScaledInput, like a shared "Paid ₹250" → "250").
      expect(h.draft.amountText, '250.5');
      expect(h.draft.description, 'Test Shop');
      expect(h.draft.date, DateTime(2026, 11, 20));
      expect(t.widget<TextField>(fieldIn('expense-amount')).controller!.text, '250.5');
      await t.state<NavigatorState>(find.byType(Navigator).first).maybePop();
      await settle(t);
      expect(
        find.byType(ExpenseEditorScreen),
        findsNothing,
        reason: 'nothing typed: leaves without asking',
      );
      expect(h.controller!.saves, 0);
      expect(sms.removed, isEmpty);
      expect(sms.items.single.id, 's1');
    });

    testWidgets('Save adds it once and removes the suggestion', (t) async {
      final sms = FakePaymentSms(
        enabled: true,
        permission: SmsPermission.granted,
        items: [sampleSuggestion()],
      );
      final h = await open(t, sms);
      await tapKey(t, 'expense-save-top');
      await settle(t, 12);
      expect(h.controller!.saves, 1);
      expect(sms.removed, ['s1']);
      expect(sms.items, isEmpty);
    });

    testWidgets('a suggestion already added or dismissed fills nothing and says so', (t) async {
      final sms = FakePaymentSms(enabled: true, permission: SmsPermission.granted);
      final h = await open(t, sms);
      expect(h.draft.amountText, '');
      expect(h.draft.description, '');
      expect(find.text(_l.smsSuggestionGone), findsOneWidget);
    });
  });
}
