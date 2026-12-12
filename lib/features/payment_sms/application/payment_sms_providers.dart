import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:splitify/features/payment_sms/data/payment_sms_platform.dart';
import 'package:splitify/features/payment_sms/domain/payment_suggestion.dart';

final _log = Logger('payment_sms');

/// The phone side (`PaymentSmsBridge.kt`); tests override it with a fake.
final paymentSmsPlatformProvider = Provider<PaymentSmsPlatform>(
  (ref) => ChannelPaymentSmsPlatform(),
);

/// Counts in-app changes (dismiss, added, switched on/off, app back in front) so the lists reload.
class _Revision extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

final NotifierProvider<_Revision, int> _revisionProvider = NotifierProvider<_Revision, int>(
  _Revision.new,
);

/// Whether this build can read SMS, the opt-in and Android's permissions (re-read on every change).
final FutureProvider<PaymentSmsStatus> paymentSmsStatusProvider =
    FutureProvider.autoDispose<PaymentSmsStatus>((ref) async {
      ref.watch(_revisionProvider);
      try {
        return await ref.watch(paymentSmsPlatformProvider).status();
      } on Object catch (e) {
        _log.info('status failed: $e');
        return PaymentSmsStatus.unavailable;
      }
    });

/// Pending payment suggestions, newest first: reloads when an SMS adds one while the app runs and after
/// every change made in the app.
final paymentSuggestionsProvider = StreamProvider<List<PaymentSuggestion>>((ref) async* {
  ref.watch(_revisionProvider);
  final platform = ref.watch(paymentSmsPlatformProvider);
  Future<List<PaymentSuggestion>> pending() async {
    try {
      final all = await platform.list();
      return [
        for (final s in all)
          if (s.isPending) s,
      ]..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
    } on Object catch (e) {
      _log.info('list failed: $e');
      return const [];
    }
  }

  yield await pending();
  await for (final _ in platform.changes) {
    yield await pending();
  }
});

/// How many suggestions wait (added to the bell badge).
final pendingSuggestionCountProvider = Provider<int>(
  (ref) => ref.watch(paymentSuggestionsProvider).value?.length ?? 0,
);

/// What switching suggestions on ended with.
enum EnableOutcome {
  /// On: new debit SMS become suggestions.
  enabled,

  /// This build cannot read SMS.
  unavailable,

  /// The person said no in Android's dialog; asking again is possible.
  denied,

  /// Android will not ask again (or a restricted setting): only App info can allow it.
  blocked,
}

/// Opt-in, permissions and suggestion changes; every call reloads the lists.
class PaymentSmsActions {
  PaymentSmsActions(this._ref);

  final Ref _ref;

  PaymentSmsPlatform get _platform => _ref.read(paymentSmsPlatformProvider);

  /// Re-reads status and suggestions (after a change, or when the app comes back to the front).
  void reload() => _ref.read(_revisionProvider.notifier).bump();

  /// Asks Android for the SMS permission (after the in-app explanation), then switches suggestions on and
  /// asks once to post notifications. Never switches on without the permission.
  Future<EnableOutcome> enable() async {
    try {
      final status = await _platform.status();
      if (!status.available) return EnableOutcome.unavailable;
      final permission = status.permission == SmsPermission.granted
          ? SmsPermission.granted
          : await _platform.requestPermission();
      switch (permission) {
        case SmsPermission.granted:
          break;
        case SmsPermission.unavailable:
          return EnableOutcome.unavailable;
        case SmsPermission.blocked:
          return EnableOutcome.blocked;
        case SmsPermission.notAsked:
        case SmsPermission.denied:
          return EnableOutcome.denied;
      }
      final now = await _platform.setEnabled(on: true);
      if (!now.enabled) return EnableOutcome.unavailable;
      if (!now.notificationsAllowed) await _platform.requestNotifications();
      return EnableOutcome.enabled;
    } finally {
      reload();
    }
  }

  Future<void> disable() async {
    try {
      await _platform.setEnabled(on: false);
    } finally {
      reload();
    }
  }

  /// The suggestion [id] as kept now (any status), or null when it is gone.
  Future<PaymentSuggestion?> find(String id) async {
    final all = await _platform.list();
    return all.where((s) => s.id == id).firstOrNull;
  }

  Future<void> dismiss(String id) async {
    try {
      await _platform.dismiss(id);
    } finally {
      reload();
    }
  }

  /// The review saved [id] as the expense [expenseId]: it leaves the list (and is never offered again).
  Future<bool> markAdded(String id, String expenseId) async {
    try {
      return await _platform.markAdded(id, expenseId);
    } finally {
      reload();
    }
  }

  /// Sign-out: forgets every suggestion and the opt-in on this phone. Never throws.
  Future<void> clear() async {
    try {
      await _platform.clear();
    } on Object catch (e) {
      _log.info('clear failed: $e');
    }
    reload();
  }

  Future<bool> openAppSettings() => _platform.openAppSettings();
}

final paymentSmsActionsProvider = Provider<PaymentSmsActions>(PaymentSmsActions.new);
