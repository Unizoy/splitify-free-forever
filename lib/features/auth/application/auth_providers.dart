import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:splitify/core/config/env.dart';
import 'package:splitify/core/config/preferences.dart';
import 'package:splitify/data/data_providers.dart';
import 'package:splitify/data/local/sign_in_memory.dart';
import 'package:splitify/data/media_providers.dart';
import 'package:splitify/data/repositories/auth_repository.dart';
import 'package:splitify/data/repositories/local_wipe.dart';
import 'package:splitify/data/repositories/profile_repository.dart';
import 'package:splitify/domain/entities/profile.dart';
import 'package:splitify/features/notifications/application/notifications_providers.dart';
import 'package:splitify/features/payment_sms/application/payment_sms_providers.dart';

export 'package:splitify/data/data_providers.dart' show clockProvider;

/// Auth backend; bootstrap overrides it with the Supabase one.
final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => const UnconfiguredAuthRepository(),
);

/// Remote profile calls; null when Supabase is not configured.
final profileRemoteProvider = Provider<ProfileRemote?>((ref) => null);

/// True when Google sign-in is set up in this build (D-020).
final googleConfiguredProvider = Provider<bool>((ref) => false);

/// Digits in the email sign-in code (`EMAIL_OTP_LENGTH`, S-232); bootstrap overrides it from [Env].
final emailCodeLengthProvider = Provider<int>((ref) => Env.defaultEmailOtpLength);

/// True when the debug-only developer sign-in is available (T4, TC-B1-08).
final devLoginProvider = Provider<bool>((ref) => false);

/// Password for the e2e test users (debug builds only).
final e2ePasswordProvider = Provider<String>((ref) => '');

/// Which emails signed in with Google on this phone (hashed, kept on sign-out; S-502).
final signInMemoryProvider = Provider<SignInMemory>(
  (ref) => SignInMemory(ref.watch(sharedPreferencesProvider)),
);

final profileRepositoryProvider = Provider<ProfileRepository>(
  (ref) => ProfileRepository(
    remote: ref.watch(profileRemoteProvider),
    prefs: ref.watch(sharedPreferencesProvider),
  ),
);

final localWipeProvider = Provider<LocalWipe>(
  (ref) => LocalWipe(
    prefs: ref.watch(sharedPreferencesProvider),
    clearDatabase: () async {
      await ref.read(syncRepositoryProvider).wipeLocal();
      try {
        await ref.read(mediaFilesProvider).wipe();
      } on Object catch (e) {
        // Photo files must never block a sign-out (no file system plugin in some test setups).
        Logger('auth').warning('photo files not wiped: $e');
      }
    },
    // Payment SMS suggestions live in Android code: off and deleted, so the next person opts in again.
    clearNative: () => ref.read(paymentSmsActionsProvider).turnOff(),
  ),
);

/// The signed-in user (null = signed out).
final authUserProvider = StreamProvider<AuthUser?>((ref) {
  final repo = ref.watch(authRepositoryProvider);
  return repo.authStateChanges();
});

/// The signed-in person's profile; cached locally, refreshed from the server.
final profileProvider = AsyncNotifierProvider<ProfileController, Profile?>(ProfileController.new);

class ProfileController extends AsyncNotifier<Profile?> {
  @override
  Future<Profile?> build() async {
    final user = ref.watch(authUserProvider).value ?? ref.watch(authRepositoryProvider).currentUser;
    final repo = ref.watch(profileRepositoryProvider);
    if (user == null) return null;
    final cached = repo.cached;
    try {
      return await repo.load(user.id) ?? cached;
    } on ProfileFailure {
      return cached;
    }
  }

  /// Saves [profile] (online only) and returns the server copy.
  Future<Profile> save(Profile profile, {Uint8List? photo}) async {
    final saved = await ref.read(profileRepositoryProvider).save(profile, photo: photo);
    state = AsyncData(saved);
    return saved;
  }
}

/// Runs before signing out while the session is still valid (phase 13: remove the push token). Never throws.
final signOutHooksProvider = Provider<Future<void> Function()>(
  (ref) =>
      () => ref.read(pushRegistrationProvider).unregister(),
);

/// Sign out (T8) and delete account (T7): server call, then wipe this phone.
/// The router redirect then shows the welcome screen.
final accountActionsProvider = Provider<AccountActions>(AccountActions.new);

class AccountActions {
  AccountActions(this._ref);

  final Ref _ref;

  /// 04 §7: send waiting changes (10 s best effort) → unregister this phone's push token (rule 10, best
  /// effort) → sign out → wipe the local database and sign-in data.
  Future<void> signOut() async {
    await _ref.read(syncRepositoryProvider).pushBeforeSignOut();
    await _ref.read(signOutHooksProvider)();
    await _ref.read(backgroundSyncProvider).stop();
    try {
      await _ref.read(authRepositoryProvider).signOut();
    } finally {
      await _ref.read(localWipeProvider).wipe();
    }
  }

  /// Online only: waiting changes go first so they stay in the groups, then the server deletes the account.
  Future<void> deleteAccount() async {
    if (!await _ref.read(networkStatusProvider).isOnline()) {
      throw const AuthFailure(AuthFailureCode.offline);
    }
    await _ref.read(syncRepositoryProvider).pushBeforeSignOut();
    await _ref.read(signOutHooksProvider)();
    final email = _ref.read(authRepositoryProvider).currentUser?.email;
    await _ref.read(authRepositoryProvider).deleteAccount();
    // The deleted account's sign-in hint goes too (S-502).
    await _ref.read(signInMemoryProvider).forget(email);
    await _ref.read(backgroundSyncProvider).stop();
    await _ref.read(localWipeProvider).wipe();
  }
}
