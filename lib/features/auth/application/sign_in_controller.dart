import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:splitify/data/data_providers.dart' show networkStatusProvider;
import 'package:splitify/data/local/sign_in_memory.dart';
import 'package:splitify/data/repositories/auth_repository.dart';
import 'package:splitify/features/auth/application/auth_providers.dart';
import 'package:splitify/l10n/app_localizations.dart';

final _log = Logger('auth');

/// State of the email-code sign-in (B1).
class SignInState {
  const SignInState({
    this.email = '',
    this.busy = false,
    this.failure,
    this.googleFailure,
    this.googleLinked = false,
    this.wrongTries = 0,
    this.codeSentAt,
  });

  final String email;
  final bool busy;

  /// Why the last email step failed (shown at the email field / code boxes).
  final AuthFailureCode? failure;

  /// Why the last Google sign-in failed (shown under the Google button, S-500); null after a cancel.
  final AuthFailureCode? googleFailure;

  /// The email code just signed in to an account that also has Google: show the one-time notice (S-503).
  final bool googleLinked;
  final int wrongTries;
  final DateTime? codeSentAt;

  SignInState copyWith({
    String? email,
    bool? busy,
    AuthFailureCode? failure,
    bool clearFailure = false,
    AuthFailureCode? googleFailure,
    bool? googleLinked,
    int? wrongTries,
    DateTime? codeSentAt,
  }) => SignInState(
    email: email ?? this.email,
    busy: busy ?? this.busy,
    failure: clearFailure ? null : failure ?? this.failure,
    googleFailure: clearFailure ? null : googleFailure ?? this.googleFailure,
    googleLinked: googleLinked ?? this.googleLinked,
    wrongTries: wrongTries ?? this.wrongTries,
    codeSentAt: codeSentAt ?? this.codeSentAt,
  );
}

final signInControllerProvider = NotifierProvider<SignInController, SignInState>(
  SignInController.new,
);

/// Drives sign-in: Google, email code (resend after 60 s, 5 wrong tries) and
/// the debug developer sign-in.
class SignInController extends Notifier<SignInState> {
  static const resendAfter = Duration(seconds: 60);
  static const maxTries = 5;
  static final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  @override
  SignInState build() => const SignInState();

  AuthRepository get _repo => ref.read(authRepositoryProvider);

  SignInMemory get _memory => ref.read(signInMemoryProvider);

  /// Seconds until "Resend code" is enabled (0 = now).
  int resendSecondsLeft() {
    final sent = state.codeSentAt;
    if (sent == null) return 0;
    final left = resendAfter - ref.read(clockProvider).now().difference(sent);
    return left.isNegative ? 0 : (left.inMilliseconds / 1000).ceil();
  }

  /// Sends a code; true when the code screen should open.
  Future<bool> sendCode(String email) async {
    final e = email.trim();
    if (!_email.hasMatch(e)) {
      state = state.copyWith(email: e, failure: AuthFailureCode.invalidEmail);
      return false;
    }
    return _run(() async {
      await _repo.sendEmailCode(e);
      state = state.copyWith(
        email: e,
        wrongTries: 0,
        codeSentAt: ref.read(clockProvider).now(),
        googleLinked: false,
      );
    });
  }

  /// Sends a new code to the same email.
  Future<bool> resend() => sendCode(state.email);

  /// Checks the code; true when signed in.
  Future<bool> verify(String code) async {
    if (state.wrongTries >= maxTries) {
      state = state.copyWith(failure: AuthFailureCode.tooManyTries);
      return false;
    }
    final ok = await _run(() => _repo.verifyEmailCode(email: state.email, code: code));
    if (!ok && state.failure == AuthFailureCode.invalidCode) {
      final tries = state.wrongTries + 1;
      state = state.copyWith(
        wrongTries: tries,
        failure: tries >= maxTries ? AuthFailureCode.tooManyTries : AuthFailureCode.invalidCode,
      );
    }
    if (ok) await _noteGoogleLink();
    return ok;
  }

  /// Supabase signs an email code into the account that already has this email (one account per email,
  /// S-504): when that account has Google, say so once per email on this phone (S-503).
  Future<void> _noteGoogleLink() async {
    final user = _repo.currentUser;
    if (user == null || !user.hasGoogle) return;
    final email = user.email ?? state.email;
    await _memory.rememberGoogle(email);
    if (_memory.noticeShown(email)) return;
    await _memory.markNoticeShown(email);
    state = state.copyWith(googleLinked: true);
  }

  /// Google sign-in (S-500): offline is said before the sheet opens, a cancelled sheet is quiet, every other
  /// failure lands in [SignInState.googleFailure]; the email is remembered for the sign-in hint (S-502).
  Future<bool> google() async {
    state = state.copyWith(busy: true, clearFailure: true, googleLinked: false);
    if (!await ref.read(networkStatusProvider).isOnline()) {
      state = state.copyWith(busy: false, googleFailure: AuthFailureCode.offline);
      return false;
    }
    AuthFailureCode? failure;
    try {
      await _repo.signInWithGoogle();
      await _memory.rememberGoogle(_repo.currentUser?.email);
    } on AuthFailure catch (e) {
      failure = e.code;
    } on Object catch (e) {
      _log.warning('Google sign-in failed: ${e.runtimeType} $e');
      failure = AuthFailureCode.unknown;
    }
    state = state.copyWith(
      busy: false,
      googleFailure: failure == AuthFailureCode.cancelled ? null : failure,
    );
    return failure == null;
  }

  /// Debug-only developer sign-in for `<user>@splitify.test`.
  Future<bool> devSignIn(String user) => _run(
    () => _repo.signInWithPassword(
      email: '$user@splitify.test',
      password: ref.read(e2ePasswordProvider),
    ),
  );

  void clearFailure() => state = state.copyWith(clearFailure: true);

  Future<bool> _run(Future<void> Function() body) async {
    state = state.copyWith(busy: true, clearFailure: true);
    try {
      await body();
      state = state.copyWith(busy: false);
      return true;
    } on AuthFailure catch (e) {
      state = state.copyWith(busy: false, failure: e.code);
      return false;
    } on Object catch (e) {
      // Never a spinner for ever (S-500): an unexpected error is "something went wrong".
      _log.warning('sign-in step failed: ${e.runtimeType} $e');
      state = state.copyWith(busy: false, failure: AuthFailureCode.unknown);
      return false;
    }
  }
}

/// Copy for a failed Google sign-in, in plain words (S-500); the real error is in the debug log.
String googleFailureText(AppLocalizations l, AuthFailureCode code) => switch (code) {
  AuthFailureCode.notConfigured => l.googleErrorNotSetUp,
  AuthFailureCode.offline => l.authErrorOffline,
  _ => l.googleErrorOther,
};

/// Friendly copy for each failure (TC-B1-02).
String authFailureText(AppLocalizations l, AuthFailureCode code) => switch (code) {
  AuthFailureCode.invalidCode => l.authErrorInvalidCode,
  AuthFailureCode.expiredCode => l.authErrorExpiredCode,
  AuthFailureCode.tooManyTries => l.authErrorTooManyTries,
  AuthFailureCode.invalidEmail => l.authErrorInvalidEmail,
  AuthFailureCode.offline => l.authErrorOffline,
  AuthFailureCode.serverError => l.authErrorServer,
  AuthFailureCode.cancelled => l.authErrorCancelled,
  AuthFailureCode.notConfigured => l.authErrorNotConfigured,
  AuthFailureCode.invalidCredentials => l.authErrorInvalidCredentials,
  AuthFailureCode.unknown => l.authErrorUnknown,
};
