import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:splitify/app/router.dart';
import 'package:splitify/core/config/preferences.dart';
import 'package:splitify/data/data_providers.dart';
import 'package:splitify/data/local/sign_in_memory.dart';
import 'package:splitify/data/repositories/auth_repository.dart';
import 'package:splitify/data/repositories/profile_repository.dart';
import 'package:splitify/features/account/presentation/profile_edit_screen.dart';
import 'package:splitify/features/auth/application/auth_providers.dart';
import 'package:splitify/features/auth/presentation/code_screen.dart' show CodeBoxes;
import 'package:splitify/features/photos/application/photo_providers.dart';
import 'package:splitify/domain/entities/prepared_image.dart';
import 'package:splitify/l10n/app_localizations.dart';
import 'package:splitify/ui/components/components.dart' show Avatar, AvatarSize, DotsPulse;
import 'package:splitify/ui/theme/theme.dart';

import '../../../support/fakes.dart';

const _png1x1 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';

class _Harness {
  _Harness(this.auth, this.remote, this.router);

  final FakeAuthRepository auth;
  final FakeProfileRemote remote;
  final GoRouter router;
}

Future<_Harness> _pump(
  WidgetTester tester,
  String location, {
  AuthUser? user,
  bool dev = false,
  bool google = false,
  bool gate = false,
  Uint8List? photo,
  Uint8List? profilePhoto,
  int codeLength = 6,
  List<String> usedGoogle = const [],
}) async {
  FlutterSecureStorage.setMockInitialValues({});
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  for (final email in usedGoogle) {
    await SignInMemory(prefs).rememberGoogle(email);
  }
  final auth = FakeAuthRepository(user: user);
  const avatarPath = 'u1/avatar.jpg';
  final remote = FakeProfileRemote(
    profilePhoto == null ? sampleProfile : sampleProfile.copyWith(avatarPath: avatarPath),
  );
  File? avatarFile;
  if (profilePhoto != null) {
    final dir = Directory.systemTemp.createTempSync('avatar');
    addTearDown(() => dir.deleteSync(recursive: true));
    avatarFile = File('${dir.path}/avatar.jpg')..writeAsBytesSync(profilePhoto);
  }
  final db = testDb();
  addTearDown(db.close);
  tester.view.physicalSize = const Size(412 * 3, 915 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final router = buildRouter(
    initialLocation: location,
    gate: gate
        ? AuthGate(signedIn: user != null, changes: auth.authStateChanges().map((u) => u != null))
        : null,
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        appDatabaseProvider.overrideWithValue(db),
        authRepositoryProvider.overrideWithValue(auth),
        profileRemoteProvider.overrideWithValue(remote),
        devLoginProvider.overrideWithValue(dev),
        googleConfiguredProvider.overrideWithValue(google),
        emailCodeLengthProvider.overrideWithValue(codeLength),
        e2ePasswordProvider.overrideWithValue('pw'),
        photoPickerProvider.overrideWithValue(() async => photo),
        if (avatarFile != null)
          storedPhotoProvider((bucket: MediaBuckets.avatars, path: avatarPath, thumb: false))
              .overrideWith((ref) async => avatarFile!),
        ...emptyGroupsOverrides(),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: AppTheme.light(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  return _Harness(auth, remote, router);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  testWidgets('TC-B1-01 sign-in shows Google and email; dev login only when enabled', (
    tester,
  ) async {
    await _pump(tester, Routes.signIn);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Send code'), findsOneWidget);
    expect(find.text('Not set up in this build'), findsOneWidget);
    expect(find.text('Developer sign-in'), findsNothing);

    await tester.tap(find.text('Continue with Google'));
    await tester.pump();
    expect(find.textContaining("Google sign-in isn't set up in this build"), findsOneWidget);

    await _pump(tester, Routes.signIn, dev: true, google: true);
    expect(find.text('Developer sign-in'), findsOneWidget);
    expect(find.text('Not set up in this build'), findsNothing);
  });

  testWidgets('email code flow: bad email, send, wrong code, right code → profile → groups', (
    tester,
  ) async {
    final h = await _pump(tester, Routes.signIn, gate: true);
    await tester.enterText(find.byType(TextField), 'nope');
    await tester.tap(find.text('Send code'));
    await tester.pump();
    expect(find.text('Enter an email like name@example.com'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'asha@splitify.test');
    await tester.tap(find.text('Send code'));
    await _settle(tester);
    expect(find.text('Enter the 6-digit code'), findsOneWidget);
    // The address may break only after "@" and "." (zero-width spaces there, R3-A S-446).
    expect(
      find.byWidgetPredicate(
        (w) => w is Text && (w.data ?? '').replaceAll('\u200B', '').contains('asha@splitify.test'),
      ),
      findsOneWidget,
    );
    expect(find.text('Resend code in 60\u00A0s'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('code-input')), '000000');
    await _settle(tester);
    expect(find.textContaining('That code is wrong or has expired'), findsOneWidget);
    // S-233: the refused code is cleared so the next try starts with empty boxes.
    expect(find.bySemanticsLabel('6-digit code, 0 of 6 entered'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('code-input')), '1');
    await _settle(tester);
    expect(
      find.textContaining('That code is wrong'),
      findsNothing,
      reason: 'typing clears the error',
    );

    await tester.enterText(find.byKey(const Key('code-input')), '123456');
    await _settle(tester);
    expect(h.auth.currentUser, isNotNull);
    expect(find.text('What should friends call you?'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('profile-upi')).last, 'bad');
    await tester.tap(find.text('Continue'));
    await tester.pump();
    expect(find.text('Enter a UPI ID like name@bank'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('profile-upi')).last, 'asha@ybl');
    await tester.tap(find.text('Continue'));
    await _settle(tester);
    expect(h.remote.profile?.upiId, 'asha@ybl');
    expect(h.router.state.uri.path, Routes.groups);
  });

  testWidgets('S-232 an 8-digit project shows 8 boxes and verifies only 8 digits', (tester) async {
    final h = await _pump(
      tester,
      '${Routes.signInCode}?email=asha%40splitify.test',
      gate: true,
      codeLength: 8,
    );
    h.auth.goodCode = '12345678';
    expect(find.text('Enter the 8-digit code'), findsOneWidget);
    expect(find.bySemanticsLabel('8-digit code, 0 of 8 entered'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('code-input')), '123456');
    await _settle(tester);
    expect(h.auth.calls.where((c) => c.startsWith('verify')), isEmpty, reason: '6 of 8 digits');
    await tester.enterText(find.byKey(const Key('code-input')), '1234567890');
    await _settle(tester);
    expect(h.auth.calls, contains('verify:12345678'), reason: 'input stops at 8 digits');
    expect(h.auth.currentUser, isNotNull);
  });

  testWidgets('offline verify keeps the typed code', (tester) async {
    final h = await _pump(tester, '${Routes.signInCode}?email=asha%40splitify.test');
    h.auth.fail = const AuthFailure(AuthFailureCode.offline);
    await tester.enterText(find.byKey(const Key('code-input')), '123456');
    await _settle(tester);
    expect(find.textContaining('offline'), findsOneWidget);
    expect(find.bySemanticsLabel('6-digit code, 6 of 6 entered'), findsOneWidget);
  });

  testWidgets('Google: the spinner is on the Google button while the sheet is open', (
    tester,
  ) async {
    final h = await _pump(tester, Routes.signIn, google: true);
    final gate = Completer<void>();
    h.auth.googleGate = gate.future;
    await tester.tap(find.text('Continue with Google'));
    await tester.pump();
    Finder dots(String key) =>
        find.descendant(of: find.byKey(Key(key)), matching: find.byType(DotsPulse));
    expect(dots('sign-in-google'), findsOneWidget);
    expect(dots('sign-in-send'), findsNothing, reason: '"Send code" keeps its label');
    gate.complete();
    await _settle(tester);
    expect(h.auth.calls, contains('google'));
    expect(find.text('Continue with Google'), findsOneWidget);
  });

  testWidgets('S-500 a Google failure shows its own message, never a spinner left on', (
    tester,
  ) async {
    final h = await _pump(tester, Routes.signIn, google: true);
    Finder dots(String key) =>
        find.descendant(of: find.byKey(Key(key)), matching: find.byType(DotsPulse));
    Future<void> tapGoogle() async {
      await tester.tap(find.byKey(const Key('sign-in-google')));
      await _settle(tester);
    }

    const notSetUp =
        "Google sign-in isn't set up for this version of the app. Use the email code instead.";
    const other = "Couldn't sign in with Google. Try again or use the email code.";
    h.auth.fail = const AuthFailure(AuthFailureCode.notConfigured);
    await tapGoogle();
    expect(find.text(notSetUp), findsOneWidget);
    expect(dots('sign-in-google'), findsNothing);
    expect(dots('sign-in-send'), findsNothing);
    // Shown under the Google button, not as the email field's error.
    expect(
      tester.getTopLeft(find.text(notSetUp)).dy,
      lessThan(tester.getTopLeft(find.byKey(const Key('sign-in-email'))).dy),
    );

    h.auth.googleError = StateError('plugin');
    await tapGoogle();
    expect(find.text(other), findsOneWidget);
    expect(dots('sign-in-google'), findsNothing);
    expect(dots('sign-in-send'), findsNothing);

    h.auth.fail = const AuthFailure(AuthFailureCode.offline);
    await tapGoogle();
    expect(find.textContaining("You're offline"), findsOneWidget);

    h.auth.fail = const AuthFailure(AuthFailureCode.cancelled);
    await tapGoogle();
    expect(find.text(notSetUp), findsNothing);
    expect(find.text(other), findsNothing);
    expect(find.textContaining("You're offline"), findsNothing);
    expect(h.auth.currentUser, isNull);
    await tapGoogle();
    expect(h.auth.currentUser?.email, 'g@splitify.test');
  });

  testWidgets('S-502 an email used with Google on this phone suggests Google above Send code', (
    tester,
  ) async {
    final h = await _pump(tester, Routes.signIn, google: true, usedGoogle: ['asha@splitify.test']);
    const hint = "You've used Google with this email. Continue with Google?";
    expect(find.text(hint), findsNothing);
    await tester.enterText(find.byType(TextField), 'ravi@splitify.test');
    await tester.pump();
    expect(find.text(hint), findsNothing);
    await tester.enterText(find.byType(TextField), ' Asha@splitify.test');
    await tester.pump();
    expect(find.text(hint), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const Key('sign-in-google-hint'))).dy,
      lessThan(tester.getTopLeft(find.byKey(const Key('sign-in-send'))).dy),
    );
    await tester.tap(find.byKey(const Key('sign-in-google-hint')));
    await _settle(tester);
    expect(h.auth.calls, ['google']);
  });

  testWidgets('S-503 email code into a Google-linked account: notice on the next page', (
    tester,
  ) async {
    final h = await _pump(tester, Routes.signIn, gate: true);
    h.auth.verifyProviders = const {'email', 'google'};
    await tester.enterText(find.byType(TextField), 'asha@splitify.test');
    await tester.tap(find.text('Send code'));
    await _settle(tester);
    await tester.enterText(find.byKey(const Key('code-input')), '123456');
    await _settle(tester);
    expect(find.text('What should friends call you?'), findsOneWidget);
    expect(
      find.text(
        'This email is linked to your Google account — you can also use Continue with Google.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('S-501 tapping the code boxes after closing the keyboard opens it again', (
    tester,
  ) async {
    await _pump(tester, '${Routes.signInCode}?email=asha%40splitify.test');
    expect(tester.testTextInput.isVisible, isTrue, reason: 'autofocus opens the keyboard');
    // The person closes the keyboard (back / hide key): the hidden field keeps its focus.
    tester.testTextInput.hide();
    final focus = tester.widget<TextField>(find.byKey(const Key('code-input'))).focusNode!;
    expect(focus.hasFocus, isTrue);
    await tester.tap(find.byType(CodeBoxes));
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue);
    // Without focus a tap focuses the field and opens the keyboard too.
    focus.unfocus();
    await tester.pump();
    tester.testTextInput.hide();
    await tester.tap(find.byType(CodeBoxes));
    await tester.pump();
    expect(focus.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
  });

  testWidgets('dev login deep link signs in e2e-a and opens groups (T4)', (tester) async {
    final h = await _pump(tester, '${Routes.devLogin}?user=e2e-a', dev: true, gate: true);
    await _settle(tester);
    expect(h.auth.calls, contains('password:e2e-a@splitify.test'));
    expect(h.router.state.uri.path, Routes.groups);
  });

  testWidgets('dev login screen lists the test users and shows failures', (tester) async {
    final h = await _pump(tester, Routes.devLogin, dev: true);
    expect(find.text('Test user e2e-b'), findsOneWidget);
    h.auth.fail = const AuthFailure(AuthFailureCode.invalidCredentials);
    await tester.tap(find.text('Test user e2e-b'));
    await _settle(tester);
    expect(find.text('Wrong email or password'), findsOneWidget);
  });

  testWidgets('TC-B2-03 profile edit validates, picks a photo and saves', (tester) async {
    final h = await _pump(
      tester,
      Routes.profile,
      user: const AuthUser(id: 'u1'),
      photo: base64Decode(_png1x1),
    );
    await _settle(tester);
    expect(find.text('Asha Rao'), findsWidgets);
    await tester.enterText(find.byKey(const Key('profile-name')).last, '   ');
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(find.text('Enter your name (up to 50 characters)'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('profile-name')).last, 'Asha R');
    await tester.tap(find.byKey(const Key('profile-photo')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('profile-currency')));
    await _settle(tester);
    // The searchable currency picker (final QA S-253).
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('currency-search')),
        matching: find.byType(TextField),
      ),
      'usd',
    );
    await _settle(tester);
    await tester.tap(find.byKey(const Key('currency-found-USD')));
    await _settle(tester);
    await tester.tap(find.text('Save'));
    await _settle(tester);
    expect(h.remote.profile?.displayName, 'Asha R');
    expect(h.remote.profile?.defaultCurrency, 'USD');
    expect(h.remote.uploads, hasLength(1));
  });

  // D-033 bug (reproduced before the fix): the saved profile photo never showed on the profile screen
  // (only a photo picked in this visit did), so after saving it looked as if the photo was lost.
  testWidgets('D-033 profile edit shows the saved photo', (tester) async {
    await _pump(
      tester,
      Routes.profile,
      user: const AuthUser(id: 'u1'),
      profilePhoto: base64Decode(_png1x1),
    );
    await _settle(tester);
    expect(tester.widget<Avatar>(find.byType(Avatar).first).image, isNotNull);
  });

  // Final QA (S-402): the Account tab's big avatar showed the initials even with a saved photo.
  testWidgets('Account tab shows the saved profile photo', (tester) async {
    await _pump(
      tester,
      Routes.account,
      user: const AuthUser(id: 'u1'),
      profilePhoto: base64Decode(_png1x1),
    );
    await _settle(tester);
    final mine = find.byWidgetPredicate((w) => w is Avatar && w.size == AvatarSize.s96);
    expect(mine, findsOneWidget);
    expect(tester.widget<Avatar>(mine).image, isNotNull);
  });

  testWidgets('profile edit offline shows "Needs internet"', (tester) async {
    final h = await _pump(tester, Routes.profile, user: const AuthUser(id: 'u1'));
    await _settle(tester);
    h.remote.fail = const ProfileFailure(ProfileFailureCode.offline);
    await tester.tap(find.text('Save'));
    await _settle(tester);
    expect(find.text('Needs internet. Connect and try again.'), findsOneWidget);
  });

  testWidgets('delete account needs DELETE typed, then signs out to welcome', (tester) async {
    final h = await _pump(tester, Routes.deleteAccount, user: const AuthUser(id: 'u1'), gate: true);
    final button = find.text('Delete my account');
    expect(button, findsOneWidget);
    await tester.tap(button);
    await tester.pump();
    expect(h.auth.calls, isNot(contains('delete')));

    h.auth.fail = const AuthFailure(AuthFailureCode.unknown);
    await tester.enterText(find.byType(TextField), 'DELETE');
    await tester.pump();
    await tester.tap(button);
    await _settle(tester);
    expect(find.textContaining('Could not delete your account'), findsOneWidget);
    // Offline: "Needs internet" (rule 9).
    h.auth.fail = const AuthFailure(AuthFailureCode.offline);
    await tester.tap(button);
    await _settle(tester);
    expect(find.text('Needs internet. Connect and try again.'), findsOneWidget);

    await tester.tap(button);
    await _settle(tester);
    expect(h.auth.calls.last, 'delete');
    expect(h.router.state.uri.path, Routes.welcome);
  });

  testWidgets(
    'settings list on Account (D-033): profile row, sign out confirm wipes and redirects',
    (tester) async {
      final h = await _pump(tester, Routes.account, user: const AuthUser(id: 'u1'), gate: true);
      await _settle(tester);
      expect(find.text('Asha Rao'), findsWidgets);
      expect(find.byTooltip('Account settings'), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('settings-profile')));
      expect(find.textContaining('asha.rao@okaxis'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('settings-sign-out')));
      await tester.tap(find.byKey(const Key('settings-sign-out')));
      await _settle(tester);
      expect(find.text('Sign out?'), findsOneWidget);
      await tester.tap(find.byKey(const Key('sign-out-confirm')));
      await _settle(tester);
      expect(h.auth.calls, contains('signOut'));
      expect(h.router.state.uri.path, Routes.welcome);
    },
  );

  group('authRedirect (T3)', () {
    Uri u(String s) => Uri.parse(s);
    test('signed out: only public pages', () {
      expect(authRedirect(u('/groups'), signedIn: false), Routes.welcome);
      expect(authRedirect(u('/account/profile'), signedIn: false), Routes.welcome);
      expect(authRedirect(u('/welcome'), signedIn: false), isNull);
      expect(authRedirect(u('/sign-in/code?email=a'), signedIn: false), isNull);
      expect(authRedirect(u('/debug/gallery'), signedIn: false), isNull);
    });
    test('signed in: sign-in pages lead on', () {
      expect(authRedirect(u('/welcome'), signedIn: true), Routes.groups);
      expect(authRedirect(u('/sign-in'), signedIn: true), Routes.groups);
      expect(authRedirect(u('/sign-in/code'), signedIn: true), Routes.signInProfile);
      expect(authRedirect(u('/sign-in/profile'), signedIn: true), isNull);
      expect(authRedirect(u('/groups'), signedIn: true), isNull);
    });
    test('dev deep link only in debug', () {
      expect(authRedirect(u('/login?user=e2e-a'), signedIn: false), '/debug/login?user=e2e-a');
      expect(authRedirect(u('/dev/login'), signedIn: false), '/debug/login');
      expect(authRedirect(u('/login'), signedIn: false, debug: false), Routes.welcome);
    });
    test('AuthGate notifies only on changes', () async {
      final changes = StreamController<bool>();
      final gate = AuthGate(signedIn: false, changes: changes.stream);
      var n = 0;
      gate.addListener(() => n++);
      changes
        ..add(false)
        ..add(true);
      await Future<void>.delayed(Duration.zero);
      expect(gate.signedIn, isTrue);
      expect(n, 1);
      gate.dispose();
      await changes.close();
    });
  });
}
