import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart'
    show GoogleSignInException, GoogleSignInExceptionCode;
import 'package:mocktail/mocktail.dart';
import 'package:splitify/data/remote/supabase_auth_repository.dart';
import 'package:splitify/data/repositories/auth_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

class _Auth extends Mock implements sb.GoTrueClient {}

class _Functions extends Mock implements sb.FunctionsClient {}

class _Google implements GoogleIdTokenSource {
  _Google(this.token, {this.failSignOut = false});

  final String? token;
  final bool failSignOut;
  int signOuts = 0;

  @override
  Future<String?> idToken() async => token;

  @override
  Future<void> signOut() async {
    signOuts++;
    if (failSignOut) throw StateError('no credential manager');
  }
}

class _FailingGoogle implements GoogleIdTokenSource {
  @override
  Future<String?> idToken() async => throw const AuthFailure(AuthFailureCode.notConfigured);

  @override
  Future<void> signOut() async {}
}

final _user = sb.User(
  id: 'u1',
  appMetadata: const {},
  userMetadata: const {},
  aud: 'authenticated',
  createdAt: '2026-11-21T00:00:00Z',
  email: 'a@splitify.test',
);
final _session = sb.Session(accessToken: 'a', tokenType: 'bearer', user: _user);

Future<AuthFailureCode?> _code(Future<void> f) async {
  try {
    await f;
    return null;
  } on AuthFailure catch (e) {
    return e.code;
  }
}

void main() {
  setUpAll(() {
    registerFallbackValue(sb.OAuthProvider.google);
    registerFallbackValue(sb.OtpType.email);
    registerFallbackValue(sb.SignOutScope.local);
    registerFallbackValue(sb.HttpMethod.post);
  });

  late _Auth auth;
  late _Functions functions;
  late SupabaseAuthRepository repo;

  setUp(() {
    auth = _Auth();
    functions = _Functions();
    repo = SupabaseAuthRepository(auth: auth, functions: functions, google: _Google('id-token'));
    when(() => auth.signOut(scope: any(named: 'scope'))).thenAnswer((_) async {});
  });

  test('session user and auth state stream', () async {
    when(() => auth.currentUser).thenReturn(_user);
    when(() => auth.onAuthStateChange).thenAnswer(
      (_) => Stream.fromIterable([
        sb.AuthState(sb.AuthChangeEvent.signedIn, _session),
        const sb.AuthState(sb.AuthChangeEvent.signedOut, null),
      ]),
    );
    expect(repo.currentUser?.id, 'u1');
    expect(repo.currentUser?.email, 'a@splitify.test');
    expect(await repo.authStateChanges().map((u) => u?.id).toList(), ['u1', null]);
  });

  test('Google: id token goes to signInWithIdToken; cancel and missing config fail', () async {
    when(
      () => auth.signInWithIdToken(
        provider: any(named: 'provider'),
        idToken: any(named: 'idToken'),
      ),
    ).thenAnswer((_) async => sb.AuthResponse(session: _session));
    await repo.signInWithGoogle();
    verify(() => auth.signInWithIdToken(provider: sb.OAuthProvider.google, idToken: 'id-token'))
        .called(1);
    final cancelled = SupabaseAuthRepository(
      auth: auth,
      functions: functions,
      google: _Google(null),
    );
    expect(await _code(cancelled.signInWithGoogle()), AuthFailureCode.cancelled);
    final none = SupabaseAuthRepository(auth: auth, functions: functions);
    expect(await _code(none.signInWithGoogle()), AuthFailureCode.notConfigured);
    // A Credential Manager error reaches the screen as a failure (no endless spinner, S-231).
    final broken = SupabaseAuthRepository(
      auth: auth,
      functions: functions,
      google: _FailingGoogle(),
    );
    expect(await _code(broken.signInWithGoogle()), AuthFailureCode.notConfigured);
  });

  test('Credential Manager errors map to failure codes (S-231, S-500)', () {
    expect(googleFailure(GoogleSignInExceptionCode.canceled), isNull);
    expect(
      googleFailure(GoogleSignInExceptionCode.canceled, 'activity is cancelled by the user.'),
      isNull,
    );
    // An app id / SHA-1 that Google Cloud does not know: the account is picked, then Credential Manager
    // answers "canceled" with this message (google_sign_in_android README), or a developer-console error.
    expect(
      googleFailure(GoogleSignInExceptionCode.canceled, '[16] Account reauth failed.'),
      AuthFailureCode.notConfigured,
    );
    expect(
      googleFailure(
        GoogleSignInExceptionCode.unknownError,
        '[28444] Developer console is not set up correctly.',
      ),
      AuthFailureCode.notConfigured,
    );
    expect(
      googleFailure(GoogleSignInExceptionCode.unknownError, '[10] DEVELOPER_ERROR'),
      AuthFailureCode.notConfigured,
    );
    expect(
      googleFailure(GoogleSignInExceptionCode.unknownError, '[7] Network error'),
      AuthFailureCode.offline,
    );
    expect(
      googleFailure(GoogleSignInExceptionCode.clientConfigurationError),
      AuthFailureCode.notConfigured,
    );
    expect(
      googleFailure(GoogleSignInExceptionCode.providerConfigurationError),
      AuthFailureCode.notConfigured,
    );
    for (final c in [
      GoogleSignInExceptionCode.unknownError,
      GoogleSignInExceptionCode.interrupted,
      GoogleSignInExceptionCode.uiUnavailable,
      GoogleSignInExceptionCode.userMismatch,
    ]) {
      expect(googleFailure(c), AuthFailureCode.unknown);
    }
  });

  test(
    'readGoogleIdToken: every failure is an AuthFailure, only a cancel is null (S-500)',
    () async {
      Future<Object?> run(Future<String?> Function() body) async {
        try {
          return await readGoogleIdToken(body);
        } on AuthFailure catch (e) {
          return e.code;
        }
      }

      expect(await run(() async => 'tok'), 'tok');
      expect(
        await run(
          () async => throw const GoogleSignInException(code: GoogleSignInExceptionCode.canceled),
        ),
        isNull,
      );
      expect(
        await run(
          () async => throw const GoogleSignInException(
            code: GoogleSignInExceptionCode.canceled,
            description: '[16] Account reauth failed.',
          ),
        ),
        AuthFailureCode.notConfigured,
      );
      expect(
        await run(
          () async => throw const GoogleSignInException(
            code: GoogleSignInExceptionCode.clientConfigurationError,
          ),
        ),
        AuthFailureCode.notConfigured,
      );
      // No token in a "successful" answer, a plugin error and anything else: a message, never a spinner.
      expect(await run(() async => null), AuthFailureCode.unknown);
      expect(await run(() async => throw PlatformException(code: 'x')), AuthFailureCode.unknown);
      expect(await run(() async => throw StateError('init failed')), AuthFailureCode.unknown);
      expect(await run(() async => throw const SocketException('x')), AuthFailureCode.offline);
    },
  );

  test('the signed-in user carries its sign-in methods (S-503)', () {
    final linked = sb.User(
      id: 'u2',
      appMetadata: const {
        'provider': 'email',
        'providers': ['email', 'google'],
      },
      userMetadata: const {},
      aud: 'authenticated',
      createdAt: '2026-11-21T00:00:00Z',
      email: 'g@splitify.test',
    );
    when(() => auth.currentUser).thenReturn(linked);
    expect(repo.currentUser?.providers, {'email', 'google'});
    expect(repo.currentUser?.hasGoogle, isTrue);
    when(() => auth.currentUser).thenReturn(_user);
    expect(repo.currentUser?.hasGoogle, isFalse);
  });

  test('sign out also clears the Google credential, best effort', () async {
    final google = _Google('t');
    await SupabaseAuthRepository(auth: auth, functions: functions, google: google).signOut();
    expect(google.signOuts, 1);
    final failing = _Google('t', failSignOut: true);
    await SupabaseAuthRepository(auth: auth, functions: functions, google: failing).signOut();
    expect(failing.signOuts, 1);
    verify(() => auth.signOut(scope: sb.SignOutScope.local)).called(2);
  });

  test('sign out again when a token refresh saved a new session in between (R5, S-483)', () async {
    // App start / resume refreshes an expired token; its new session landed after signOut removed the old one
    // and the person stayed signed in (device run, round 5).
    final left = [_session, null];
    when(() => auth.currentSession).thenAnswer((_) => left.removeAt(0));
    await repo.signOut();
    verify(() => auth.signOut(scope: sb.SignOutScope.local)).called(2);

    // A session that keeps coming back does not loop for ever.
    when(() => auth.currentSession).thenReturn(_session);
    await repo.signOut();
    verify(() => auth.signOut(scope: sb.SignOutScope.local)).called(3);
  });

  test('a signedOut event never reads as signed in (R5, S-483)', () async {
    when(() => auth.onAuthStateChange).thenAnswer(
      (_) => Stream.fromIterable([
        sb.AuthState(sb.AuthChangeEvent.tokenRefreshed, _session),
        // The refresh above re-saved the session, so the sign-out event still carries it.
        sb.AuthState(sb.AuthChangeEvent.signedOut, _session),
      ]),
    );
    expect(await repo.authStateChanges().toList(), [isA<AuthUser>(), isNull]);
  });

  test('email code: send and verify', () async {
    when(
      () => auth.signInWithOtp(
        email: any(named: 'email'),
        shouldCreateUser: any(named: 'shouldCreateUser'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => auth.verifyOTP(
        type: any(named: 'type'),
        email: any(named: 'email'),
        token: any(named: 'token'),
      ),
    ).thenAnswer((_) async => sb.AuthResponse(session: _session));
    await repo.sendEmailCode(' a@splitify.test ');
    await repo.verifyEmailCode(email: 'a@splitify.test', code: ' 123456 ');
    verify(() => auth.signInWithOtp(email: 'a@splitify.test', shouldCreateUser: true)).called(1);
    verify(() => auth.verifyOTP(type: sb.OtpType.email, email: 'a@splitify.test', token: '123456'))
        .called(1);
  });

  test('errors map to failure codes', () async {
    Future<AuthFailureCode?> send(Object error) {
      when(
        () => auth.signInWithOtp(
          email: any(named: 'email'),
          shouldCreateUser: any(named: 'shouldCreateUser'),
        ),
      ).thenAnswer((_) async => throw error);
      return _code(repo.sendEmailCode('a@b.co'));
    }

    expect(await send(sb.AuthRetryableFetchException()), AuthFailureCode.offline);
    // A 5xx answer (prod 2026-11-29: the mail server refused the login, SMTP 535) is not "offline" (S-520).
    expect(
      await send(sb.AuthRetryableFetchException(message: '{"code":500}', statusCode: '500')),
      AuthFailureCode.serverError,
    );
    expect(await send(const SocketException('x')), AuthFailureCode.offline);
    expect(await send(TimeoutException('x')), AuthFailureCode.offline);
    expect(
      await send(const sb.AuthException('m', code: 'over_email_send_rate_limit')),
      AuthFailureCode.tooManyTries,
    );
    expect(
      await send(const sb.AuthException('m', code: 'otp_expired')),
      AuthFailureCode.invalidCode,
    );
  });

  test('mapAuthError covers the Supabase codes', () {
    AuthFailureCode m(String msg, {String? code, String? status}) =>
        mapAuthError(sb.AuthException(msg, code: code, statusCode: status));
    expect(m('x', code: 'otp_disabled'), AuthFailureCode.notConfigured);
    expect(m('x', code: 'email_address_invalid'), AuthFailureCode.invalidEmail);
    expect(m('x', code: 'invalid_credentials'), AuthFailureCode.invalidCredentials);
    expect(m('x', status: '429'), AuthFailureCode.tooManyTries);
    expect(m('Token has expired or is invalid'), AuthFailureCode.invalidCode);
    expect(m('boom'), AuthFailureCode.unknown);
  });

  test('developer sign-in creates the test user when missing (T4)', () async {
    when(
      () => auth.signInWithPassword(
        email: any(named: 'email'),
        password: any(named: 'password'),
      ),
    ).thenThrow(const sb.AuthException('bad', code: 'invalid_credentials'));
    when(
      () => auth.signUp(
        email: any(named: 'email'),
        password: any(named: 'password'),
      ),
    ).thenAnswer((_) async => sb.AuthResponse(session: _session));
    await repo.signInWithPassword(email: 'e2e-a@splitify.test', password: 'pw');
    verify(() => auth.signUp(email: 'e2e-a@splitify.test', password: 'pw')).called(1);

    when(
      () => auth.signUp(
        email: any(named: 'email'),
        password: any(named: 'password'),
      ),
    ).thenAnswer((_) async => sb.AuthResponse());
    expect(
      await _code(repo.signInWithPassword(email: 'e', password: 'p')),
      AuthFailureCode.invalidCredentials,
    );

    when(
      () => auth.signInWithPassword(
        email: any(named: 'email'),
        password: any(named: 'password'),
      ),
    ).thenThrow(const sb.AuthException('slow', code: 'over_request_rate_limit'));
    expect(
      await _code(repo.signInWithPassword(email: 'e', password: 'p')),
      AuthFailureCode.tooManyTries,
    );
  });

  test('sign out is local; delete account calls the Edge Function then signs out', () async {
    await repo.signOut();
    verify(() => auth.signOut(scope: sb.SignOutScope.local)).called(1);

    when(() => functions.invoke(any(), method: any(named: 'method')))
        .thenAnswer((_) async => sb.FunctionResponse(status: 200, data: {'deleted': true}));
    await repo.deleteAccount();
    verify(() => functions.invoke('delete-account', method: sb.HttpMethod.post)).called(1);
    verify(() => auth.signOut(scope: sb.SignOutScope.local)).called(1);

    when(() => functions.invoke(any(), method: any(named: 'method')))
        .thenAnswer((_) async => sb.FunctionResponse(status: 202));
    expect(await _code(repo.deleteAccount()), AuthFailureCode.unknown);

    when(() => functions.invoke(any(), method: any(named: 'method')))
        .thenThrow(const sb.FunctionException(status: 500));
    expect(await _code(repo.deleteAccount()), AuthFailureCode.unknown);
  });

  test('UnconfiguredAuthRepository is signed out and reports notConfigured', () async {
    const r = UnconfiguredAuthRepository();
    expect(r.currentUser, isNull);
    expect(await r.authStateChanges().first, isNull);
    await r.signOut();
    for (final f in [
      r.signInWithGoogle(),
      r.sendEmailCode('a'),
      r.verifyEmailCode(email: 'a', code: '1'),
      r.signInWithPassword(email: 'a', password: 'b'),
      r.deleteAccount(),
    ]) {
      expect(await _code(f), AuthFailureCode.notConfigured);
    }
    expect(const AuthFailure(AuthFailureCode.offline).toString(), contains('offline'));
  });
}
