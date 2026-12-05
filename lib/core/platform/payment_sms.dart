import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';

final _log = Logger('payment_sms');

/// Android's answer for RECEIVE_SMS: [blocked] = Android will not ask again (denied twice, "Don't allow", or a
/// restricted setting for an app installed from a file), so only the phone's settings can allow it.
enum SmsPermission { granted, denied, blocked }

/// Payment SMS suggestions on this phone.
@immutable
class PaymentSmsStatus {
  const PaymentSmsStatus({
    required this.available,
    required this.enabled,
    required this.permission,
  });

  /// Not Android, or a build made without the SMS receiver (the standard release APK, D-028).
  static const unavailable = PaymentSmsStatus(
    available: false,
    enabled: false,
    permission: SmsPermission.denied,
  );

  /// This build can read payment SMS (Android, built with the receiver).
  final bool available;

  /// The person turned suggestions on.
  final bool enabled;
  final SmsPermission permission;

  /// New payment SMS become suggestions right now.
  bool get active => available && enabled && permission == SmsPermission.granted;

  /// Turned on, but Android no longer lets Splitify receive SMS.
  bool get paused => available && enabled && permission != SmsPermission.granted;

  @override
  bool operator ==(Object other) =>
      other is PaymentSmsStatus &&
      other.available == available &&
      other.enabled == enabled &&
      other.permission == permission;

  @override
  int get hashCode => Object.hash(available, enabled, permission);
}

/// A payment read from a bank or UPI debit SMS, waiting to be added or dismissed. Only these fields exist on
/// the phone; the SMS text is never kept (`android/.../sms/PaymentSmsReceiver.kt`).
@immutable
class PaymentSuggestion {
  const PaymentSuggestion({
    required this.id,
    required this.amount,
    required this.currency,
    required this.receivedAt,
    this.payee,
  });

  factory PaymentSuggestion.fromMap(Map<Object?, Object?> m) => PaymentSuggestion(
    id: m['id']! as String,
    amount: (m['amount']! as num).toInt(),
    currency: m['currency']! as String,
    payee: m['payee'] as String?,
    receivedAt: DateTime.fromMillisecondsSinceEpoch((m['receivedAt']! as num).toInt()),
  );

  final String id;

  /// Minor units (paise).
  final int amount;
  final String currency;

  /// Who was paid, when the SMS names them clearly; null otherwise.
  final String? payee;
  final DateTime receivedAt;
}

/// `MainActivity.kt` → `PaymentSmsBridge` (channel `splitify/payment_sms`).
abstract interface class PaymentSms {
  Future<PaymentSmsStatus> status();

  /// Shows Android's SMS permission dialog (when Android still shows it).
  Future<SmsPermission> requestPermission();

  /// Android 13+: asks to show notifications (so a suggestion can also appear in the status bar); true when they
  /// can be shown. Suggestions wait in Splitify → Notifications either way.
  Future<bool> requestNotifications();

  /// Turns suggestions on or off; off also deletes the waiting suggestions.
  Future<PaymentSmsStatus> setEnabled({required bool on});

  /// Waiting suggestions, newest first.
  Future<List<PaymentSuggestion>> list();
  Future<PaymentSuggestion?> get(String id);

  /// Removes a suggestion (saved as an expense, or dismissed); it is not suggested again.
  Future<bool> remove(String id);

  /// Splitify's App info page in Android (permissions, "Allow restricted settings").
  Future<bool> openAppSettings();

  /// Fires when a suggestion arrives while the app runs, or one is removed.
  Stream<void> get changes;
}

class ChannelPaymentSms implements PaymentSms {
  ChannelPaymentSms() {
    if (_supported) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'changed') _changes.add(null);
      });
    }
  }

  static const _channel = MethodChannel('splitify/payment_sms');
  final _changes = StreamController<void>.broadcast();

  bool get _supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<T?> _call<T>(String method, [Object? arguments]) async {
    if (!_supported) return null;
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      // Tests, and platforms without the channel.
      return null;
    } on PlatformException catch (e) {
      _log.warning('$method failed: ${e.code}');
      return null;
    }
  }

  static PaymentSmsStatus _status(Map<Object?, Object?>? m) => m == null
      ? PaymentSmsStatus.unavailable
      : PaymentSmsStatus(
          available: m['available'] == true,
          enabled: m['enabled'] == true,
          permission: _permission(m['permission']),
        );

  static SmsPermission _permission(Object? value) => switch (value) {
    'granted' => SmsPermission.granted,
    'blocked' => SmsPermission.blocked,
    _ => SmsPermission.denied,
  };

  @override
  Future<PaymentSmsStatus> status() async => _status(await _call<Map<Object?, Object?>>('status'));

  @override
  Future<SmsPermission> requestPermission() async =>
      _permission(await _call<String>('requestPermission'));

  @override
  Future<bool> requestNotifications() async => await _call<bool>('requestNotifications') ?? false;

  @override
  Future<PaymentSmsStatus> setEnabled({required bool on}) async {
    final status = _status(await _call<Map<Object?, Object?>>('setEnabled', on));
    _changes.add(null);
    return status;
  }

  @override
  Future<List<PaymentSuggestion>> list() async {
    final rows = await _call<List<Object?>>('list') ?? const [];
    return [
      for (final row in rows)
        if (row is Map) PaymentSuggestion.fromMap(row),
    ];
  }

  @override
  Future<PaymentSuggestion?> get(String id) async {
    final row = await _call<Map<Object?, Object?>>('get', id);
    return row == null ? null : PaymentSuggestion.fromMap(row);
  }

  @override
  Future<bool> remove(String id) async {
    final removed = await _call<bool>('remove', id) ?? false;
    _changes.add(null);
    return removed;
  }

  @override
  Future<bool> openAppSettings() async => await _call<bool>('openAppSettings') ?? false;

  @override
  Stream<void> get changes => _changes.stream;
}
