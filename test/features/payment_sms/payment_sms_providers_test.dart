// Payment SMS suggestions: channel maps, the opt-in flow and the pending list.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:splitify/features/payment_sms/application/payment_sms_providers.dart';
import 'package:splitify/features/payment_sms/domain/payment_suggestion.dart';

import 'fake_payment_sms.dart';

ProviderContainer _container(FakePaymentSmsPlatform fake) {
  final c = ProviderContainer(overrides: [paymentSmsPlatformProvider.overrideWithValue(fake)]);
  addTearDown(c.dispose);
  return c;
}

Future<List<PaymentSuggestion>> _pending(ProviderContainer c) async {
  final sub = c.listen(paymentSuggestionsProvider, (_, _) {});
  addTearDown(sub.close);
  await pumpEventQueue();
  return c.read(paymentSuggestionsProvider).value ?? const [];
}

void main() {
  group('channel maps', () {
    test('a suggestion keeps integer paise and its fields', () {
      final s = PaymentSuggestion.tryParse({
        'id': 's1',
        'amountMinor': 25050,
        'currency': 'INR',
        'payee': 'Test Shop',
        'occurredAt': DateTime(2026, 12, 12, 14, 30).millisecondsSinceEpoch,
        'source': 'HDFCBK',
        'status': 'pending',
      })!;
      expect(s.amountMinor, 25050);
      expect(s.payee, 'Test Shop');
      expect(s.occurredAt, DateTime(2026, 12, 12, 14, 30));
      expect(s.isPending, isTrue);
    });

    test('broken maps are skipped, blank payees are unknown', () {
      expect(PaymentSuggestion.tryParse({'id': 's1'}), isNull);
      expect(PaymentSuggestion.tryParse({'id': 's1', 'amountMinor': 0, 'occurredAt': 1}), isNull);
      expect(PaymentSuggestion.tryParse('x'), isNull);
      final s = PaymentSuggestion.tryParse({
        'id': 's1',
        'amountMinor': 100,
        'occurredAt': 1,
        'payee': '  ',
        'status': 'added',
      })!;
      expect(s.payee, isNull);
      expect(s.status, SuggestionStatus.added);
    });

    test('status without the receiver is unavailable whatever else it says', () {
      final s = PaymentSmsStatus.fromMap({
        'available': false,
        'enabled': true,
        'permission': 'granted',
      });
      expect(s.available, isFalse);
      expect(s.enabled, isFalse);
      expect(s.permission, SmsPermission.unavailable);
      expect(PaymentSmsStatus.fromMap(null).available, isFalse);
    });

    test('running and paused', () {
      PaymentSmsStatus st(String p, {bool enabled = true}) =>
          PaymentSmsStatus.fromMap({'available': true, 'enabled': enabled, 'permission': p});
      expect(st('granted').running, isTrue);
      expect(st('blocked').paused, isTrue);
      expect(st('granted', enabled: false).running, isFalse);
      expect(st('granted', enabled: false).paused, isFalse);
    });

    test('autostart hint: only when the phone says so', () {
      expect(
        PaymentSmsStatus.fromMap({'available': true, 'autostartHint': true}).autostartHint,
        isTrue,
      );
      expect(PaymentSmsStatus.fromMap({'available': true}).autostartHint, isFalse);
      expect(PaymentSmsStatus.unavailable.autostartHint, isFalse);
    });
  });

  group('opt-in', () {
    test('asks Android, then switches on and asks once for notifications', () async {
      final fake = FakePaymentSmsPlatform(notificationsAllowed: false);
      final outcome = await _container(fake).read(paymentSmsActionsProvider).enable();
      expect(outcome, EnableOutcome.enabled);
      expect(fake.permissionRequests, 1);
      expect(fake.enabled, isTrue);
      expect(fake.notificationRequests, 1);
    });

    test('a refusal never switches on', () async {
      final fake = FakePaymentSmsPlatform(answer: SmsPermission.denied);
      final outcome = await _container(fake).read(paymentSmsActionsProvider).enable();
      expect(outcome, EnableOutcome.denied);
      expect(fake.enabled, isFalse);
      expect(fake.notificationRequests, 0);
    });

    test('blocked points to App info and stays off', () async {
      final fake = FakePaymentSmsPlatform(permission: SmsPermission.blocked);
      final outcome = await _container(fake).read(paymentSmsActionsProvider).enable();
      expect(outcome, EnableOutcome.blocked);
      expect(fake.enabled, isFalse);
    });

    test('a build without SMS access asks nothing', () async {
      final fake = FakePaymentSmsPlatform(available: false);
      final outcome = await _container(fake).read(paymentSmsActionsProvider).enable();
      expect(outcome, EnableOutcome.unavailable);
      expect(fake.permissionRequests, 0);
      expect(fake.enabled, isFalse);
    });

    test('already granted: no dialog', () async {
      final fake = FakePaymentSmsPlatform(permission: SmsPermission.granted);
      await _container(fake).read(paymentSmsActionsProvider).enable();
      expect(fake.permissionRequests, 0);
      expect(fake.enabled, isTrue);
    });
  });

  group('pending list', () {
    test('only pending suggestions, newest first', () async {
      final fake = FakePaymentSmsPlatform(
        items: [
          sampleSuggestion(id: 'old', at: DateTime(2026, 11, 20)),
          sampleSuggestion(id: 'new', at: DateTime(2026, 11, 21)),
          sampleSuggestion(id: 'done', status: SuggestionStatus.added),
          sampleSuggestion(id: 'gone', status: SuggestionStatus.dismissed),
        ],
      );
      final c = _container(fake);
      expect((await _pending(c)).map((s) => s.id), ['new', 'old']);
      expect(c.read(pendingSuggestionCountProvider), 2);
    });

    test('an SMS arriving while the app runs shows at once', () async {
      final fake = FakePaymentSmsPlatform();
      final c = _container(fake);
      expect(await _pending(c), isEmpty);
      fake.receive(sampleSuggestion());
      await pumpEventQueue();
      expect(c.read(paymentSuggestionsProvider).value!.map((s) => s.id), ['s1']);
    });

    test('added and dismissed suggestions leave the list', () async {
      final fake = FakePaymentSmsPlatform(
        items: [
          sampleSuggestion(),
          sampleSuggestion(id: 's2'),
        ],
      );
      final c = _container(fake);
      await _pending(c);
      final actions = c.read(paymentSmsActionsProvider);
      expect(await actions.markAdded('s1', 'e1'), isTrue);
      await actions.dismiss('s2');
      await pumpEventQueue();
      expect(c.read(paymentSuggestionsProvider).value, isEmpty);
      expect(fake.added, {'s1': 'e1'});
      expect(fake.dismissed, ['s2']);
      // Added once: a second save of the same suggestion is refused.
      expect(await actions.markAdded('s1', 'e2'), isFalse);
    });

    test('sign-out clears everything and never throws', () async {
      final fake = FakePaymentSmsPlatform(enabled: true, items: [sampleSuggestion()]);
      await _container(fake).read(paymentSmsActionsProvider).clear();
      expect(fake.clears, 1);
      expect(fake.items, isEmpty);
      expect(fake.enabled, isFalse);
    });
  });
}
