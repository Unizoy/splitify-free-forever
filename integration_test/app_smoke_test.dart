import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:splitify/app/bootstrap.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/harness.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('app launches on welcome and Get started opens sign-in', (tester) async {
    // The test binding's handler: bootstrap installs the app's own, and a failing expectation under it hung
    // the run ("A test overrode FlutterError.onError…", final QA S-411).
    final testOnError = FlutterError.onError;
    final app = await bootstrap();
    FlutterError.onError = testOnError;
    // Side-by-side device runs keep the app's data (--no-uninstall): an earlier test's session would open the
    // shell instead of the welcome, so start signed out (this phone only).
    // The saved token is often expired by then: the refresh it starts can save a new session after the sign-out
    // (S-483), so sign out until none is left.
    final auth = Supabase.instance.client.auth;
    for (var i = 0; i < 5 && auth.currentSession != null; i++) {
      await auth.signOut(scope: SignOutScope.local);
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    expect(auth.currentSession, isNull);
    await tester.pumpWidget(app);
    // The welcome screen animates forever, so never wait for it to settle. Wait for it instead of a fixed
    // second: a debug build on the CPU renderer (headless emulator, S-481) needs a few seconds for the first frames.
    final getStarted = find.byKey(const Key('welcome-get-started'));
    await pumpUntil(tester, () => getStarted.evaluate().isNotEmpty, reason: 'welcome screen');
    expect(getStarted, findsOneWidget);

    // Signed out (phase 05+), Get started leads to sign-in, not the shell (phase 19 regression update).
    await tester.tap(getStarted);
    final email = find.byKey(const Key('sign-in-email'));
    await pumpUntil(tester, () => email.evaluate().isNotEmpty, reason: 'sign-in screen');
    expect(email, findsOneWidget);
  });
}
