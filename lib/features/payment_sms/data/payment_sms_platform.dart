import 'dart:async';

import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:splitify/features/payment_sms/domain/payment_suggestion.dart';

final _log = Logger('payment_sms');

/// The phone side of payment SMS suggestions (`PaymentSmsBridge.kt`): the SMS receiver parses each message in
/// memory and keeps only the payment it found; this reads and updates those suggestions.
abstract interface class PaymentSmsPlatform {
  Future<PaymentSmsStatus> status();

  /// Switches suggestions on or off (on only works in builds with the receiver); returns the new status.
  Future<PaymentSmsStatus> setEnabled({required bool on});

  /// Shows Android's SMS permission dialog (when it still can); returns the permission afterwards.
  Future<SmsPermission> requestPermission();

  /// Android 13+: asks to post notifications; true when allowed.
  Future<bool> requestNotifications();

  /// Every kept suggestion, newest first (pending, added and dismissed).
  Future<List<PaymentSuggestion>> list();

  /// [id] became the expense [expenseId]; false when it was not pending any more.
  Future<bool> markAdded(String id, String expenseId);

  /// Hides [id]; false when it was not pending any more.
  Future<bool> dismiss(String id);

  /// Sign-out: forgets every suggestion and the opt-in.
  Future<void> clear();

  /// Opens Splitify's App info in Android (a blocked permission or restricted setting is allowed there).
  Future<bool> openAppSettings();

  /// Fires when an SMS added a suggestion while the app is running.
  Stream<void> get changes;
}

/// `splitify/payment_sms`. Without the native side (tests, other platforms) it behaves like a build without
/// the SMS receiver: unavailable, no suggestions.
class ChannelPaymentSmsPlatform implements PaymentSmsPlatform {
  static const _channel = MethodChannel('splitify/payment_sms');
  final _changes = StreamController<void>.broadcast();
  bool _listening = false;

  @override
  Stream<void> get changes {
    if (!_listening) {
      _listening = true;
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'changed') _changes.add(null);
      });
    }
    return _changes.stream;
  }

  Future<T?> _call<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      _log.info('$method failed: ${e.code}');
      return null;
    }
  }

  @override
  Future<PaymentSmsStatus> status() async =>
      PaymentSmsStatus.fromMap(await _call<Object?>('status'));

  @override
  Future<PaymentSmsStatus> setEnabled({required bool on}) async =>
      PaymentSmsStatus.fromMap(await _call<Object?>('setEnabled', on));

  @override
  Future<SmsPermission> requestPermission() async =>
      SmsPermission.parse(await _call<String>('requestPermission'));

  @override
  Future<bool> requestNotifications() async => await _call<bool>('requestNotifications') ?? false;

  @override
  Future<List<PaymentSuggestion>> list() async {
    final raw = await _call<List<Object?>>('list') ?? const [];
    return [for (final r in raw) ?PaymentSuggestion.tryParse(r)];
  }

  @override
  Future<bool> markAdded(String id, String expenseId) async =>
      await _call<bool>('markAdded', {'id': id, 'expenseId': expenseId}) ?? false;

  @override
  Future<bool> dismiss(String id) async => await _call<bool>('dismiss', id) ?? false;

  @override
  Future<void> clear() => _call<void>('clear');

  @override
  Future<bool> openAppSettings() async => await _call<bool>('openAppSettings') ?? false;
}
