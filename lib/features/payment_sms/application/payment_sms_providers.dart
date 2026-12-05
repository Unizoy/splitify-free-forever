import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:splitify/core/platform/payment_sms.dart';

/// The phone's payment SMS suggestions (`splitify/payment_sms`); tests override it with a fake.
final paymentSmsProvider = Provider<PaymentSms>((ref) => ChannelPaymentSms());

/// On / off / paused / not in this build; read again on every change (screens also refresh it on resume,
/// since the SMS permission can be changed in Android's settings).
final StreamProvider<PaymentSmsStatus> paymentSmsStatusProvider = StreamProvider.autoDispose(
  _status,
);

/// Payments waiting to be added, newest first; read again when one arrives or is removed.
final StreamProvider<List<PaymentSuggestion>> paymentSuggestionsProvider =
    StreamProvider.autoDispose(_suggestions);

Stream<PaymentSmsStatus> _status(Ref ref) async* {
  final sms = ref.watch(paymentSmsProvider);
  yield await sms.status();
  await for (final _ in sms.changes) {
    yield await sms.status();
  }
}

Stream<List<PaymentSuggestion>> _suggestions(Ref ref) async* {
  final sms = ref.watch(paymentSmsProvider);
  yield await sms.list();
  await for (final _ in sms.changes) {
    yield await sms.list();
  }
}

/// What happened when the person tried to turn suggestions on.
enum SmsTurnOn {
  on,

  /// Android's dialog was declined; it can be asked again.
  denied,

  /// Android will not ask (declined before, or a restricted setting): only the phone's settings can allow it.
  blocked,

  /// This build has no SMS receiver (or this is not Android).
  unavailable,
}

final paymentSmsActionsProvider = Provider<PaymentSmsActions>(PaymentSmsActions.new);

class PaymentSmsActions {
  PaymentSmsActions(this._ref);

  final Ref _ref;

  PaymentSms get _sms => _ref.read(paymentSmsProvider);

  /// Asks Android for RECEIVE_SMS (only now, after the person chose to turn it on), then turns suggestions on.
  /// A declined permission leaves everything as it was: off stays off, and suggestions already waiting stay.
  Future<SmsTurnOn> turnOn() async {
    final status = await _sms.status();
    if (!status.available) return SmsTurnOn.unavailable;
    final permission = status.permission == SmsPermission.granted
        ? SmsPermission.granted
        : await _sms.requestPermission();
    switch (permission) {
      case SmsPermission.granted:
        await _sms.setEnabled(on: true);
        // Best effort: a status-bar notification for each new suggestion (declining changes nothing else).
        await _sms.requestNotifications();
        return SmsTurnOn.on;
      case SmsPermission.denied:
        return SmsTurnOn.denied;
      case SmsPermission.blocked:
        return SmsTurnOn.blocked;
    }
  }

  /// Off: no more SMS are read, and the waiting suggestions are deleted.
  Future<void> turnOff() => _sms.setEnabled(on: false);

  /// "Not an expense": the suggestion goes and is not suggested again.
  Future<void> dismiss(String id) => _sms.remove(id);

  /// The expense was saved: the suggestion goes, so it cannot be added twice.
  Future<void> added(String id) => _sms.remove(id);

  Future<bool> openAppSettings() => _sms.openAppSettings();
}
