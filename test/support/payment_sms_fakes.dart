// In-memory stand-in for the Android payment SMS bridge (lib/core/platform/payment_sms.dart).
import 'dart:async';

import 'package:splitify/core/platform/payment_sms.dart';

class FakePaymentSms implements PaymentSms {
  FakePaymentSms({
    this.available = true,
    this.enabled = false,
    this.permission = SmsPermission.denied,
    this.answer = SmsPermission.granted,
    List<PaymentSuggestion>? items,
  }) : items = items ?? [];

  bool available;
  bool enabled;
  SmsPermission permission;

  /// What Android's permission dialog answers.
  SmsPermission answer;
  final List<PaymentSuggestion> items;
  final removed = <String>[];
  int permissionRequests = 0;
  int settingsOpened = 0;
  final _changes = StreamController<void>.broadcast();

  PaymentSmsStatus get _status =>
      PaymentSmsStatus(available: available, enabled: enabled, permission: permission);

  /// A payment SMS arrives while the app is open.
  void arrive(PaymentSuggestion s) {
    items.insert(0, s);
    _changes.add(null);
  }

  @override
  Future<PaymentSmsStatus> status() async => _status;

  @override
  Future<SmsPermission> requestPermission() async {
    permissionRequests++;
    permission = answer;
    return answer;
  }

  int notificationRequests = 0;

  @override
  Future<bool> requestNotifications() async {
    notificationRequests++;
    return true;
  }

  @override
  Future<PaymentSmsStatus> setEnabled({required bool on}) async {
    enabled = on && available;
    if (!on) items.clear();
    _changes.add(null);
    return _status;
  }

  @override
  Future<List<PaymentSuggestion>> list() async => List.of(items);

  @override
  Future<PaymentSuggestion?> get(String id) async {
    for (final s in items) {
      if (s.id == id) return s;
    }
    return null;
  }

  @override
  Future<bool> remove(String id) async {
    removed.add(id);
    final before = items.length;
    items.removeWhere((s) => s.id == id);
    _changes.add(null);
    return items.length != before;
  }

  @override
  Future<bool> openAppSettings() async {
    settingsOpened++;
    return true;
  }

  @override
  Stream<void> get changes => _changes.stream;
}

/// "Paid ₹250.50 to Test Shop" on 20 Nov 2026, 9:15 pm (the harness clock is 21 Nov 2026, 10:00).
PaymentSuggestion sampleSuggestion({
  String id = 's1',
  int amount = 25050,
  String? payee = 'Test Shop',
  DateTime? at,
}) => PaymentSuggestion(
  id: id,
  amount: amount,
  currency: 'INR',
  payee: payee,
  receivedAt: at ?? DateTime(2026, 11, 20, 21, 15),
);
