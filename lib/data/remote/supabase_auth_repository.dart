import 'dart:async';
import 'dart:io';

import 'package:google_sign_in/google_sign_in.dart';
import 'package:logging/logging.dart';
import 'package:splitify/data/repositories/auth_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

final _log = Logger('auth');

/// Gets a Google ID token from Credential Manager; null when cancelled.
/// Other failures throw an [AuthFailure].
abstract interface class GoogleIdTokenSource {
  Future<String?> idToken();

  /// Forgets the chosen account (Credential Manager `clearCredentialState`).
  Future<void> signOut();
}

/// `google_sign_in` 7.x (research 04): initialize once with the web client
/// id, then `authenticate()` -> `authentication.idToken`. On Android that is
/// Credential Manager's "Sign in with Google" sheet (`GetSignInWithGoogleOption`,
/// web client id as server client id, every account on the phone, no nonce:
/// Supabase "Skip nonce checks" is on; S-230).
class GoogleSignInIdTokenSource implements GoogleIdTokenSource {
  GoogleSignInIdTokenSource(this.serverClientId);

  final String serverClientId;
  bool _ready = false;

  Future<void> _init() async {
    if (_ready) return;
    await GoogleSignIn.instance.initialize(serverClientId: serverClientId);
    _ready = true;
  }

  @override
  Future<String?> idToken() => readGoogleIdToken(() async {
    await _init();
    final account = await GoogleSignIn.instance.authenticate();
    return account.authentication.idToken;
  });

  @override
  Future<void> signOut() async {
    await _init();
    await GoogleSignIn.instance.signOut();
  }
}

/// Runs the Google sheet ([authenticate] returns its ID token): null only when the person closed it; every
/// other outcome, a missing token and errors that are not Google's included, is an [AuthFailure] whose real
/// cause goes to the debug log, so the screen always shows a message and never keeps a spinner (S-500).
Future<String?> readGoogleIdToken(Future<String?> Function() authenticate) async {
  try {
    final token = await authenticate();
    if (token != null) return token;
    _log.warning('Google sign-in failed: no ID token in the credential');
    throw const AuthFailure(AuthFailureCode.unknown);
  } on AuthFailure {
    rethrow;
  } on GoogleSignInException catch (e) {
    final code = googleFailure(e.code, e.description);
    _log.warning(
      'Google sign-in ${code == null ? 'cancelled' : 'failed'}: code=${e.code.name} '
      'description=${e.description} details=${e.details}',
    );
    if (code == null) return null;
    throw AuthFailure(code);
  } on SocketException catch (e) {
    _log.warning('Google sign-in failed: $e');
    throw const AuthFailure(AuthFailureCode.offline);
  } on Object catch (e) {
    _log.warning('Google sign-in failed: ${e.runtimeType} $e');
    throw const AuthFailure(AuthFailureCode.unknown);
  }
}

/// Credential Manager messages of a Google Cloud set-up that does not know this app id + signing SHA-1:
/// "[16] Account reauth failed." comes as a cancel after the account was picked (google_sign_in_android
/// README), "[28444] Developer console is not set up correctly." / "[10]" (DEVELOPER_ERROR) as other errors.
const _setUpHints = ['reauth', '28444', 'developer console', 'developer_error', '[10]'];

/// Credential Manager messages of a missing network ("[7]" = NETWORK_ERROR).
const _networkHints = ['network', '[7]'];

/// Credential Manager errors -> [AuthFailureCode]; null = the person closed the sheet (S-231, S-500).
AuthFailureCode? googleFailure(GoogleSignInExceptionCode code, [String? description]) {
  final d = (description ?? '').toLowerCase();
  if (_setUpHints.any(d.contains)) return AuthFailureCode.notConfigured;
  if (_networkHints.any(d.contains)) return AuthFailureCode.offline;
  return switch (code) {
    GoogleSignInExceptionCode.canceled => null,
    GoogleSignInExceptionCode.clientConfigurationError ||
    GoogleSignInExceptionCode.providerConfigurationError => AuthFailureCode.notConfigured,
    _ => AuthFailureCode.unknown,
  };
}

/// [AuthRepository] over Supabase Auth + the `delete-account` Edge Function.
class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository({required this.auth, required this.functions, this.google});

  final sb.GoTrueClient auth;
  final sb.FunctionsClient functions;

  /// Null when no Google client id is configured (D-020).
  final GoogleIdTokenSource? google;

  static AuthUser? _user(sb.User? u) =>
      u == null ? null : AuthUser(id: u.id, email: u.email, providers: _providers(u));

  /// The account's sign-in methods: its identities plus `app_metadata.providers` (S-503).
  static Set<String> _providers(sb.User u) {
    final listed = u.appMetadata['providers'];
    return {
      ...?u.identities?.map((i) => i.provider),
      if (listed is List) ...listed.whereType<String>(),
      if (u.appMetadata['provider'] case final String p) p,
    };
  }

  @override
  AuthUser? get currentUser => _user(auth.currentUser);

  /// A sign-out event always reads as signed out: when a token refresh re-saved the session during the
  /// sign-out, the event still carries that session (S-483).
  @override
  Stream<AuthUser?> authStateChanges() => auth.onAuthStateChange.map(
    (s) => s.event == sb.AuthChangeEvent.signedOut ? null : _user(s.session?.user),
  );

  @override
  Future<void> signInWithGoogle() => _guard(() async {
    final g = google;
    if (g == null) throw const AuthFailure(AuthFailureCode.notConfigured);
    final token = await g.idToken();
    if (token == null) throw const AuthFailure(AuthFailureCode.cancelled);
    await auth.signInWithIdToken(provider: sb.OAuthProvider.google, idToken: token);
  });

  @override
  Future<void> sendEmailCode(String email) =>
      _guard(() => auth.signInWithOtp(email: email.trim(), shouldCreateUser: true));

  @override
  Future<void> verifyEmailCode({required String email, required String code}) =>
      _guard(() => auth.verifyOTP(type: sb.OtpType.email, email: email.trim(), token: code.trim()));

  @override
  Future<void> signInWithPassword({required String email, required String password}) =>
      _guard(() async {
        try {
          await auth.signInWithPassword(email: email, password: password);
        } on sb.AuthException catch (e) {
          if (mapAuthError(e) != AuthFailureCode.invalidCredentials) rethrow;
          // Test users are created on first use (T4 harness).
          final r = await auth.signUp(email: email, password: password);
          if (r.session == null) throw const AuthFailure(AuthFailureCode.invalidCredentials);
        }
      });

  @override
  Future<void> signOut() => _guard(() async {
    await _signOutHere();
    try {
      await google?.signOut();
    } on Object catch (e) {
      // Best effort: the Supabase session is what signs the person out.
      _log.info('Google sign-out failed: $e');
    }
  });

  @override
  Future<void> deleteAccount() => _guard(() async {
    final r = await functions.invoke('delete-account', method: sb.HttpMethod.post);
    if (r.status != 200) throw const AuthFailure(AuthFailureCode.unknown);
    await _signOutHere();
  });

  /// Signs out on this phone. A token refresh already on its way (app start, resume) can save its new session
  /// after the sign-out removed the old one, which left the person signed in (device run, round 5, S-483): sign
  /// out again while a session is left, a few times at most.
  Future<void> _signOutHere() async {
    for (var i = 0; i < 2; i++) {
      await auth.signOut(scope: sb.SignOutScope.local);
      if (auth.currentSession == null) return;
      _log.info('a refreshed session came back after sign-out: signing out again');
    }
    await auth.signOut(scope: sb.SignOutScope.local);
  }

  Future<void> _guard(Future<void> Function() body) async {
    try {
      await body();
    } on AuthFailure {
      rethrow;
    } on sb.AuthRetryableFetchException catch (e) {
      throw AuthFailure(retryableFailure(e));
    } on sb.AuthException catch (e) {
      throw AuthFailure(mapAuthError(e));
    } on SocketException {
      throw const AuthFailure(AuthFailureCode.offline);
    } on TimeoutException {
      throw const AuthFailure(AuthFailureCode.offline);
    } on sb.FunctionException {
      throw const AuthFailure(AuthFailureCode.unknown);
    }
  }
}

/// gotrue throws [sb.AuthRetryableFetchException] both when the request never reached the server (no status
/// code) and when the server answered 5xx (with a status code). Only the first is "offline"; a 5xx is the
/// server's own problem, e.g. its mail server refused to send the code (prod 2026-11-29: SMTP 535, S-520).
AuthFailureCode retryableFailure(sb.AuthRetryableFetchException e) {
  if (e.statusCode == null) return AuthFailureCode.offline;
  _log.warning('auth server error ${e.statusCode}: ${e.message}');
  return AuthFailureCode.serverError;
}

/// Supabase Auth error codes -> [AuthFailureCode].
AuthFailureCode mapAuthError(sb.AuthException e) {
  switch (e.code) {
    // Supabase answers 403 `otp_expired` ("Token has expired or is invalid") for a mistyped, a used and an
    // expired code alike (seen live 2026-11-22), so it counts as a wrong try (S-233).
    case 'otp_expired':
      return AuthFailureCode.invalidCode;
    case 'otp_disabled' || 'email_provider_disabled' || 'provider_disabled':
      return AuthFailureCode.notConfigured;
    case 'over_request_rate_limit' || 'over_email_send_rate_limit':
      return AuthFailureCode.tooManyTries;
    case 'email_address_invalid' || 'validation_failed':
      return AuthFailureCode.invalidEmail;
    case 'invalid_credentials':
      return AuthFailureCode.invalidCredentials;
  }
  if (e.statusCode == '429') return AuthFailureCode.tooManyTries;
  final m = e.message.toLowerCase();
  if (m.contains('expired') || m.contains('invalid') && m.contains('token')) {
    return AuthFailureCode.invalidCode;
  }
  return AuthFailureCode.unknown;
}
