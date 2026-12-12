// The real app with no backend, already signed in as a local test person, for device checks of on-phone features
// (payment SMS suggestions) on a machine without the dev Supabase settings. Everything the app writes stays in the
// phone's database and outbox ("not synced yet"); nothing reaches a server. Sign-out wipes the phone's data as usual
// and the same test person stays signed in. Never shipped: the store build uses lib/main.dart.
//
//   SPLITIFY_PAYMENT_SMS=test SPLITIFY_APP_ID_SUFFIX=.qa flutter build apk --debug --target-platform android-x64 \
//     -t integration_test/support/offline_main.dart --dart-define-from-file=secrets/env.example.json
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:splitify/app/app.dart';
import 'package:splitify/app/bootstrap.dart';
import 'package:splitify/core/config/env.dart';
import 'package:splitify/core/logging/logger.dart';
import 'package:splitify/data/remote/supabase_client.dart';
import 'package:splitify/data/repositories/auth_repository.dart';
import 'package:splitify/data/sync/network_status.dart';

/// Always signed in as the same local person; every sign-in method fails like an unconfigured build.
class LocalTestAuth implements AuthRepository {
  const LocalTestAuth();

  static const user = AuthUser(
    id: '00000000-0000-4000-8000-00000000a11c',
    email: 'sms-test@splitify.test',
  );
  static const _failure = AuthFailure(AuthFailureCode.notConfigured);

  @override
  AuthUser? get currentUser => user;

  @override
  Stream<AuthUser?> authStateChanges() => Stream<AuthUser?>.value(user);

  @override
  Future<void> signInWithGoogle() => Future.error(_failure);

  @override
  Future<void> sendEmailCode(String email) => Future.error(_failure);

  @override
  Future<void> verifyEmailCode({required String email, required String code}) =>
      Future.error(_failure);

  @override
  Future<void> signInWithPassword({required String email, required String password}) =>
      Future.error(_failure);

  @override
  Future<void> signOut() async {}

  @override
  Future<void> deleteAccount() => Future.error(_failure);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  initLogging();
  installErrorHandlers();
  registerFontLicences();
  final prefs = await SharedPreferences.getInstance();
  runApp(
    ProviderScope(
      overrides: appOverrides(
        env: Env.load(),
        prefs: prefs,
        remote: const RemoteServices(auth: LocalTestAuth(), profiles: null),
        network: ConnectivityNetworkStatus(),
      ),
      child: const App(),
    ),
  );
}
