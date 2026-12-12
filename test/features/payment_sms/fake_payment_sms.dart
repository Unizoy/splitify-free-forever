// In-memory stand-in for the phone side of payment SMS suggestions (PaymentSmsBridge.kt).
import 'dart:async';

import 'package:splitify/features/payment_sms/data/payment_sms_platform.dart';
import 'package:splitify/features/payment_sms/domain/payment_suggestion.dart';

/// A synthetic suggestion: "Paid ₹250.50 to Test Shop" from HDFCBK at 21 Nov 2026, 9:30.
PaymentSuggestion sampleSuggestion({
  String id = 's1',
  int amountMinor = 25050,
  String? payee = 'Test Shop',
  String? source = 'HDFCBK',
  DateTime? at,
  SuggestionStatus status = SuggestionStatus.pending,
}) => PaymentSuggestion(
  id: id,
  amountMinor: amountMinor,
  currency: 'INR',
  occurredAt: at ?? DateTime(2026, 11, 21, 9, 30),
  payee: payee,
  source: source,
  status: status,
);

class FakePaymentSmsPlatform implements PaymentSmsPlatform {
  FakePaymentSmsPlatform({
    this.available = true,
    this.enabled = false,
    this.permission = SmsPermission.notAsked,
    this.notificationsAllowed = true,
    this.testSenders = false,
    this.autostartHint = false,
    this.answer = SmsPermission.granted,
    List<PaymentSuggestion> items = const [],
  }) : items = [...items];

  bool available;
  bool enabled;
  SmsPermission permission;
  bool notificationsAllowed;
  bool testSenders;
  bool autostartHint;

  /// What Android's SMS dialog answers.
  SmsPermission answer;
  final List<PaymentSuggestion> items;

  int permissionRequests = 0;
  int notificationRequests = 0;
  int settingsOpened = 0;
  int clears = 0;
  final added = <String, String>{};
  final dismissed = <String>[];
  final _changes = StreamController<void>.broadcast();

  /// An SMS added [s] while the app runs.
  void receive(PaymentSuggestion s) {
    items.insert(0, s);
    _changes.add(null);
  }

  PaymentSmsStatus get _status => PaymentSmsStatus(
    available: available,
    enabled: available && enabled,
    permission: available ? permission : SmsPermission.unavailable,
    notificationsAllowed: notificationsAllowed,
    testSenders: testSenders,
    autostartHint: autostartHint,
  );

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Future<PaymentSmsStatus> status() async => _status;

  @override
  Future<PaymentSmsStatus> setEnabled({required bool on}) async {
    enabled = on && available;
    return _status;
  }

  @override
  Future<SmsPermission> requestPermission() async {
    permissionRequests++;
    if (!available) return SmsPermission.unavailable;
    if (permission != SmsPermission.blocked) permission = answer;
    return permission;
  }

  @override
  Future<bool> requestNotifications() async {
    notificationRequests++;
    return notificationsAllowed;
  }

  @override
  Future<List<PaymentSuggestion>> list() async => List.of(items);

  PaymentSuggestion _with(PaymentSuggestion s, SuggestionStatus status, {String? expenseId}) =>
      PaymentSuggestion(
        id: s.id,
        amountMinor: s.amountMinor,
        currency: s.currency,
        occurredAt: s.occurredAt,
        payee: s.payee,
        source: s.source,
        status: status,
        expenseId: expenseId,
      );

  @override
  Future<bool> markAdded(String id, String expenseId) async {
    final i = items.indexWhere((s) => s.id == id && s.isPending);
    if (i < 0) return false;
    items[i] = _with(items[i], SuggestionStatus.added, expenseId: expenseId);
    added[id] = expenseId;
    return true;
  }

  @override
  Future<bool> dismiss(String id) async {
    final i = items.indexWhere((s) => s.id == id && s.isPending);
    if (i < 0) return false;
    items[i] = _with(items[i], SuggestionStatus.dismissed);
    dismissed.add(id);
    return true;
  }

  @override
  Future<void> clear() async {
    clears++;
    items.clear();
    enabled = false;
  }

  @override
  Future<bool> openAppSettings() async {
    settingsOpened++;
    return true;
  }
}
