// The Dart side of `splitify/payment_sms`: what the Android bridge answers becomes typed values, a missing
// channel (tests, other platforms) reads as "not available", and changes are announced.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:splitify/core/platform/payment_sms.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('splitify/payment_sms');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('no channel: not available, nothing waiting', () async {
    final sms = ChannelPaymentSms();
    expect(await sms.status(), PaymentSmsStatus.unavailable);
    expect(await sms.list(), isEmpty);
    expect(await sms.get('x'), isNull);
    expect(await sms.requestPermission(), SmsPermission.denied);
  });

  test('reads status, suggestions and permission answers', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'status' || 'setEnabled' => {
          'available': true,
          'enabled': call.method == 'setEnabled' ? call.arguments : true,
          'permission': 'blocked',
        },
        'requestPermission' => 'granted',
        'list' => [
          {
            'id': 'a',
            'amount': 25050,
            'currency': 'INR',
            'payee': 'Test Shop',
            'receivedAt': 1796000000000,
          },
          {
            'id': 'b',
            'amount': 8000,
            'currency': 'INR',
            'payee': null,
            'receivedAt': 1796000001000,
          },
        ],
        'get' =>
          call.arguments == 'a'
              ? {
                  'id': 'a',
                  'amount': 25050,
                  'currency': 'INR',
                  'payee': 'Test Shop',
                  'receivedAt': 1796000000000,
                }
              : null,
        'remove' => true,
        _ => null,
      };
    });
    final sms = ChannelPaymentSms();
    final status = await sms.status();
    expect(status.available, isTrue);
    expect(status.enabled, isTrue);
    expect(status.permission, SmsPermission.blocked);
    expect(status.paused, isTrue);
    expect(status.active, isFalse);

    expect(await sms.requestPermission(), SmsPermission.granted);

    final list = await sms.list();
    expect(list.map((s) => s.id), ['a', 'b']);
    expect(list.first.amount, 25050);
    expect(list.first.payee, 'Test Shop');
    expect(list.last.payee, isNull);
    expect(list.first.receivedAt, DateTime.fromMillisecondsSinceEpoch(1796000000000));
    expect((await sms.get('a'))?.payee, 'Test Shop');
    expect(await sms.get('zzz'), isNull);

    var changes = 0;
    final sub = sms.changes.listen((_) => changes++);
    expect(await sms.remove('a'), isTrue);
    expect((await sms.setEnabled(on: false)).enabled, isFalse);
    await pumpEventQueue();
    expect(changes, 2);
    await sub.cancel();
    expect(calls.where((c) => c.method == 'setEnabled').single.arguments, false);
  });

  test('the bridge announcing a new suggestion reaches listeners', () async {
    final sms = ChannelPaymentSms();
    var changes = 0;
    final sub = sms.changes.listen((_) => changes++);
    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(const MethodCall('changed')),
      (_) {},
    );
    await pumpEventQueue();
    expect(changes, 1);
    await sub.cancel();
  });
}
