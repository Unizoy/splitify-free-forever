/// Where a payment suggestion stands.
enum SuggestionStatus {
  /// Waiting in Notifications until it is added or dismissed.
  pending,

  /// Saved as an expense (once).
  added,

  /// Hidden by the person; the same SMS is not suggested again.
  dismissed;

  static SuggestionStatus parse(Object? v) => switch (v) {
    'added' => added,
    'dismissed' => dismissed,
    _ => pending,
  };
}

/// A payment found in a bank or UPI debit SMS on this phone ("Paid ₹250.50 to Test Shop"), offered as an
/// expense to add. Kept only on the phone, without the SMS text (`PaymentSuggestionStore.kt`); never synced.
class PaymentSuggestion {
  const PaymentSuggestion({
    required this.id,
    required this.amountMinor,
    required this.currency,
    required this.occurredAt,
    this.payee,
    this.source,
    this.status = SuggestionStatus.pending,
    this.expenseId,
  });

  /// From the platform channel's map; null when a field the app needs is missing.
  static PaymentSuggestion? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final amount = raw['amountMinor'];
    final at = raw['occurredAt'];
    if (id is! String || id.isEmpty || amount is! int || amount <= 0 || at is! int) return null;
    String? text(String key) {
      final v = raw[key];
      return v is String && v.trim().isNotEmpty ? v.trim() : null;
    }

    return PaymentSuggestion(
      id: id,
      amountMinor: amount,
      currency: text('currency') ?? 'INR',
      occurredAt: DateTime.fromMillisecondsSinceEpoch(at),
      payee: text('payee'),
      source: text('source'),
      status: SuggestionStatus.parse(raw['status']),
      expenseId: text('expenseId'),
    );
  }

  final String id;

  /// Integer minor units (paise) of [currency] (rule 1).
  final int amountMinor;

  /// Always INR for now: the parser reads rupee debits only.
  final String currency;

  /// When the bank sent the SMS (local time).
  final DateTime occurredAt;

  /// The payee when the SMS names one clearly ("Test Shop", "testshop@okaxis"), else null.
  final String? payee;

  /// The bank's SMS header without the operator prefix ("HDFCBK"); null for a phone number (test builds).
  final String? source;

  final SuggestionStatus status;

  /// The expense it became, once added.
  final String? expenseId;

  bool get isPending => status == SuggestionStatus.pending;
}

/// The SMS permission as Android reports it.
enum SmsPermission {
  /// This build has no SMS receiver (the default GitHub build).
  unavailable,

  /// Splitify never asked.
  notAsked,

  /// Asked and refused; asking again shows Android's dialog.
  denied,

  /// Refused for good (or a restricted setting): only Android's app settings can allow it.
  blocked,

  granted;

  static SmsPermission parse(Object? v) => switch (v) {
    'granted' => granted,
    'notAsked' => notAsked,
    'denied' => denied,
    'blocked' => blocked,
    _ => unavailable,
  };
}

/// Whether payment SMS suggestions can and do run on this phone.
class PaymentSmsStatus {
  const PaymentSmsStatus({
    required this.available,
    required this.enabled,
    required this.permission,
    required this.notificationsAllowed,
    this.testSenders = false,
    this.autostartHint = false,
  });

  /// From the platform channel's map; anything else reads as [unavailable].
  factory PaymentSmsStatus.fromMap(Object? raw) {
    if (raw is! Map) return unavailable;
    final available = raw['available'] == true;
    return PaymentSmsStatus(
      available: available,
      enabled: available && raw['enabled'] == true,
      permission: available ? SmsPermission.parse(raw['permission']) : SmsPermission.unavailable,
      notificationsAllowed: raw['notifications'] == true,
      testSenders: raw['testSenders'] == true,
      autostartHint: raw['autostartHint'] == true,
    );
  }

  /// Builds without the SMS receiver, tests and other platforms.
  static const unavailable = PaymentSmsStatus(
    available: false,
    enabled: false,
    permission: SmsPermission.unavailable,
    notificationsAllowed: false,
  );

  /// This build declares the SMS receiver (made with SPLITIFY_PAYMENT_SMS).
  final bool available;

  /// The person switched suggestions on in Splitify.
  final bool enabled;

  final SmsPermission permission;

  /// Android lets Splitify post notifications (suggestions show in the app either way).
  final bool notificationsAllowed;

  /// Test build: SMS from phone numbers count too (synthetic messages).
  final bool testSenders;

  /// This phone's maker stops apps from starting in the background unless allowed (Xiaomi "Autostart" and the
  /// like), so an SMS that arrives while Splitify is closed is missed until the person turns that on.
  final bool autostartHint;

  /// New debit SMS become suggestions right now.
  bool get running => available && enabled && permission == SmsPermission.granted;

  /// Switched on, but Android's SMS permission is off, so nothing new arrives.
  bool get paused => available && enabled && permission != SmsPermission.granted;
}
