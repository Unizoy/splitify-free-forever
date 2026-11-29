import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:splitify/app/app_route.dart';
import 'package:splitify/app/not_found_screen.dart';
import 'package:splitify/app/shell/app_shell.dart';
import 'package:splitify/features/account/presentation/about_screen.dart';
import 'package:splitify/features/account/presentation/account_screen.dart';
import 'package:splitify/features/account/presentation/delete_account_screen.dart';
import 'package:splitify/features/account/presentation/profile_edit_screen.dart';
import 'package:splitify/features/activity/presentation/activity_screen.dart';
import 'package:splitify/features/app_lock/presentation/security_routes.dart';
import 'package:splitify/features/auth/application/auth_providers.dart';
import 'package:splitify/features/auth/application/pending_join.dart';
import 'package:splitify/features/auth/presentation/code_screen.dart';
import 'package:splitify/features/auth/presentation/dev_login_screen.dart';
import 'package:splitify/features/auth/presentation/profile_confirm_screen.dart';
import 'package:splitify/features/auth/presentation/sign_in_screen.dart';
import 'package:splitify/features/debug/presentation/gallery_screen.dart';
import 'package:splitify/features/expenses/presentation/expense_routes.dart';
import 'package:splitify/features/friends/presentation/friend_routes.dart';
import 'package:splitify/features/friends/presentation/friends_screen.dart';
import 'package:splitify/features/groups/presentation/deleted_groups_screen.dart';
import 'package:splitify/features/groups/presentation/group_detail_screen.dart';
import 'package:splitify/features/groups/presentation/group_form_screen.dart';
import 'package:splitify/features/groups/presentation/group_notes_screen.dart';
import 'package:splitify/features/groups/presentation/group_settings_screen.dart';
import 'package:splitify/features/groups/presentation/groups_home_screen.dart';
import 'package:splitify/features/groups/presentation/join_screen.dart';
import 'package:splitify/features/history/presentation/history_routes.dart';
import 'package:splitify/features/import_splitwise/presentation/import_routes.dart';
import 'package:splitify/features/insights/presentation/insights_routes.dart';
import 'package:splitify/features/notifications/presentation/notifications_binding.dart';
import 'package:splitify/features/onboarding/presentation/welcome_screen.dart';
import 'package:splitify/features/payments/presentation/payment_routes.dart';
import 'package:splitify/features/search/presentation/search_screen.dart' show searchRoutes;
import 'package:splitify/features/sync/presentation/sync_storage_screen.dart';
import 'package:splitify/ui/components/fade_through_stack.dart';

/// Route paths (planning/07-screens-and-flows.md §1).
abstract final class Routes {
  static const welcome = '/welcome';
  static const signIn = '/sign-in';
  static const signInCode = '/sign-in/code';
  static const signInProfile = '/sign-in/profile';
  static const groups = '/groups';
  static const newGroup = '/groups/new';
  static const join = '/join';
  static const deletedGroups = '/account/deleted-groups';
  static const friends = '/friends';
  static const activity = '/activity';
  static const account = '/account';
  static const appearance = '/account/appearance';
  static const profile = '/account/profile';
  static const deleteAccount = '/account/delete';
  static const syncStorage = '/account/sync';
  static const about = '/account/about';
  static const gallery = '/debug/gallery';

  static String group(String id) => '/groups/$id';
  static String groupSettings(String id) => '/groups/$id/settings';
  static String editGroup(String id) => '/groups/$id/edit';
  static String groupNotes(String id) => '/groups/$id/notes';
  static const devLogin = '/debug/login';
}

/// Where the router sends [uri] for the given auth state (T3), or null to stay.
/// Signed out: only welcome, sign-in and debug pages; with a [pendingJoin], `/join` (and a friend-code page,
/// S-404) goes to sign-in and is kept for later (S-283). Signed in: the sign-in pages lead on (code → profile confirm, others → groups,
/// or the profile step when a join is kept: it opens the join). The debug deep link `splitify://dev/login?user=e2e-a` opens the developer sign-in (T4).
String? authRedirect(
  Uri uri, {
  required bool signedIn,
  bool debug = kDebugMode,
  PendingJoin? pendingJoin,
}) {
  final path = uri.path;
  final link = linkRedirect(uri);
  if (link != null) return link;
  if (debug && (path == '/login' || path == '/dev/login')) {
    final query = _query(uri);
    return Uri(path: Routes.devLogin, queryParameters: query.isEmpty ? null : query).toString();
  }
  final public =
      path == Routes.welcome || path.startsWith(Routes.signIn) || path.startsWith('/debug/');
  if (!signedIn) {
    if (public) return null;
    if (pendingJoin != null && (path == Routes.join || path.startsWith('${Routes.join}/'))) {
      final segments = _segments(uri);
      pendingJoin.remember(_query(uri)['code'] ?? (segments.length > 1 ? segments[1] : null));
      return Routes.signIn;
    }
    // A friend-code link waits for sign-in the same way (S-404).
    if (pendingJoin != null &&
        (path == FriendRoutes.addByCode || path.startsWith('${FriendRoutes.addByCode}/'))) {
      pendingJoin.rememberFriend(uri.path);
      return Routes.signIn;
    }
    return Routes.welcome;
  }
  if (path == Routes.signInCode) return Routes.signInProfile;
  if (path == Routes.welcome || path == Routes.signIn) {
    // A kept invite opens after the profile step, which takes it (the email-code screen sits on top of
    // sign-in, so this runs for both sign-in kinds; S-283).
    return (pendingJoin?.waiting ?? false) ? Routes.signInProfile : Routes.groups;
  }
  return null;
}

/// App links by host: invite QR / share link `splitify://join?code=…` → the join screen; other hosts → the
/// page of that name; a bare `/` → Groups. Null for everything else.
String? linkRedirect(Uri uri) {
  final path = uri.path;
  if (uri.host == 'join' && path != Routes.join) {
    return Uri(path: Routes.join, queryParameters: _code(uri)).toString();
  }
  // Personal friend code QR / link `splitify://friend?code=…` → add a friend by code (D-034 B4).
  if (uri.host == 'friend' && path != FriendRoutes.addByCode) {
    final code = _code(uri)?['code'];
    return code == null ? FriendRoutes.addByCode : FriendRoutes.addCode(code);
  }
  // A hand-made link whose path or query escapes don't decode (`/groups/%BA`) would throw in the router or
  // in the page that reads it: Groups instead (R4, S-474).
  if (!_decodes(uri)) return Routes.groups;
  // Any other app link `splitify://<page>/<rest>` opens `/<page>/<rest>` (`group` = `groups`); a page that
  // does not exist shows [NotFoundScreen] (final QA, S-250). `splitify://dev/…` stays for the debug sign-in.
  if (uri.scheme == 'splitify' && uri.host.isNotEmpty && uri.host != 'dev') {
    final page = uri.host == 'group' ? 'groups' : uri.host;
    final query = _query(uri);
    return Uri(
      path: '/$page${path == '/' ? '' : path}',
      queryParameters: query.isEmpty ? null : query,
    ).toString();
  }
  if (uri.host.isEmpty && (path.isEmpty || path == '/')) return Routes.groups;
  return null;
}

Map<String, String>? _code(Uri uri) {
  final code = _query(uri)['code'];
  return code == null ? null : {'code': code};
}

/// [uri]'s query parameters, or none when a hand-made link has broken percent-escapes (`?code=%E0%A4`):
/// decoding them throws, and a redirect that throws crashes the navigation (R4, S-474).
Map<String, String> _query(Uri uri) {
  try {
    return uri.queryParameters;
  } on FormatException {
    return const {};
    // ignore: avoid_catching_errors, Uri decoding reports a bad escape as an ArgumentError.
  } on ArgumentError {
    return const {};
  }
}

/// True when every path segment and query parameter of [uri] decodes.
bool _decodes(Uri uri) {
  try {
    // Both getters decode (and cache) everything; reading them is the check.
    final segments = uri.pathSegments;
    final query = uri.queryParametersAll;
    return segments.length + query.length >= 0;
  } on FormatException {
    return false;
    // ignore: avoid_catching_errors, Uri decoding reports a bad escape as an ArgumentError.
  } on ArgumentError {
    return false;
  }
}

/// [uri]'s decoded path segments, or none when their percent-escapes are broken (see [_query]).
List<String> _segments(Uri uri) {
  try {
    return uri.pathSegments;
  } on FormatException {
    return const [];
    // ignore: avoid_catching_errors, Uri decoding reports a bad escape as an ArgumentError.
  } on ArgumentError {
    return const [];
  }
}

/// Auth state for the router: the current answer plus a change signal.
class AuthGate extends ChangeNotifier {
  AuthGate({required bool signedIn, required Stream<bool> changes}) : _signedIn = signedIn {
    _sub = changes.listen((v) {
      if (v == _signedIn) return;
      _signedIn = v;
      notifyListeners();
    });
  }

  bool _signedIn;
  late final StreamSubscription<bool> _sub;

  bool get signedIn => _signedIn;

  @override
  void dispose() {
    unawaited(_sub.cancel());
    super.dispose();
  }
}

/// Builds the app router. [initialLocation] is for tests; without a [gate]
/// there are no auth redirects (screenshots, widget tests). [pendingJoin] keeps an invite through sign-in (S-283).
GoRouter buildRouter({
  String initialLocation = Routes.welcome,
  AuthGate? gate,
  PendingJoin? pendingJoin,
}) {
  // One root navigator per router, not a global key: goldens put several apps side by side (R3-A, S-440).
  final rootKey = GlobalKey<NavigatorState>(debugLabel: 'root');
  return GoRouter(
    navigatorKey: rootKey,
    initialLocation: initialLocation,
    refreshListenable: gate,
    redirect: (context, state) => gate == null
        ? linkRedirect(state.uri)
        : authRedirect(state.uri, signedIn: gate.signedIn, pendingJoin: pendingJoin),
    errorBuilder: (context, state) => const NotFoundScreen(),
    routes: [
      AppRoute(path: Routes.welcome, builder: (context, state) => const WelcomeScreen()),
      AppRoute(
        path: Routes.signIn,
        builder: (context, state) => const SignInScreen(),
        routes: [
          AppRoute(
            path: 'code',
            builder: (context, state) => CodeScreen(email: state.uri.queryParameters['email']),
          ),
          AppRoute(path: 'profile', builder: (context, state) => const ProfileConfirmScreen()),
        ],
      ),
      AppRoute(
        path: Routes.join,
        builder: (context, state) => JoinScreen(code: state.uri.queryParameters['code']),
        routes: [
          AppRoute(
            path: ':code',
            builder: (context, state) => JoinScreen(code: state.pathParameters['code']),
          ),
        ],
      ),
      // Tabs keep their state (like indexedStack) and fade through on a switch (S-263).
      StatefulShellRoute(
        // A page too, so it shifts back under a page pushed over the tabs (S-288).
        pageBuilder: (context, state, shell) => appPage(state, AppShell(shell: shell)),
        navigatorContainerBuilder: (context, shell, children) =>
            FadeThroughStack(index: shell.currentIndex, children: children),
        branches: [
          StatefulShellBranch(
            routes: [
              AppRoute(
                path: Routes.groups,
                builder: (context, state) => const GroupsHomeScreen(),
                routes: [
                  AppRoute(
                    path: 'new',
                    parentNavigatorKey: rootKey,
                    builder: (context, state) => const GroupFormScreen(),
                  ),
                  AppRoute(
                    path: ':id',
                    parentNavigatorKey: rootKey,
                    builder: (context, state) => GroupDetailScreen(
                      groupId: state.pathParameters['id']!,
                      initialTab: state.uri.queryParameters['tab'],
                    ),
                    routes: [
                      AppRoute(
                        path: 'edit',
                        parentNavigatorKey: rootKey,
                        builder: (context, state) =>
                            GroupFormScreen(groupId: state.pathParameters['id']),
                      ),
                      AppRoute(
                        path: 'settings',
                        parentNavigatorKey: rootKey,
                        builder: (context, state) =>
                            GroupSettingsScreen(groupId: state.pathParameters['id']!),
                      ),
                      // The group notes (whiteboard, D-034 C5).
                      AppRoute(
                        path: 'notes',
                        parentNavigatorKey: rootKey,
                        builder: (context, state) =>
                            GroupNotesScreen(groupId: state.pathParameters['id']!),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              AppRoute(path: Routes.friends, builder: (context, state) => const FriendsScreen()),
            ],
          ),
          StatefulShellBranch(
            routes: [
              AppRoute(path: Routes.activity, builder: (context, state) => const ActivityScreen()),
            ],
          ),
          StatefulShellBranch(
            routes: [
              AppRoute(
                path: Routes.account,
                builder: (context, state) => const AccountScreen(),
                routes: [
                  // A sheet on the Account list since D-033; the old page link lands on Account.
                  AppRoute(path: 'appearance', redirect: (context, state) => Routes.account),
                  AppRoute(
                    path: 'profile',
                    parentNavigatorKey: rootKey,
                    builder: (context, state) => const ProfileEditScreen(),
                  ),
                  AppRoute(
                    path: 'delete',
                    parentNavigatorKey: rootKey,
                    builder: (context, state) => const DeleteAccountScreen(),
                  ),
                  AppRoute(
                    path: 'sync',
                    parentNavigatorKey: rootKey,
                    builder: (context, state) => const SyncStorageScreen(),
                  ),
                  AppRoute(
                    path: 'about',
                    parentNavigatorKey: rootKey,
                    builder: (context, state) => const AboutScreen(),
                  ),
                  AppRoute(
                    path: 'deleted-groups',
                    parentNavigatorKey: rootKey,
                    builder: (context, state) => const DeletedGroupsScreen(),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
      ...expenseRoutes(),
      ...historyRoutes(),
      ...paymentRoutes(),
      ...insightsRoutes(),
      ...friendRoutes(),
      ...searchRoutes(),
      ...notificationRoutes(),
      ...importRoutes(),
      ...securityRoutes(),
      if (kDebugMode) ...[
        AppRoute(path: Routes.gallery, builder: (context, state) => const GalleryScreen()),
        AppRoute(
          path: Routes.devLogin,
          builder: (context, state) => DevLoginScreen(user: state.uri.queryParameters['user']),
        ),
      ],
    ],
  );
}

/// App router, one per app run, redirecting by auth state.
final routerProvider = Provider<GoRouter>((ref) {
  final auth = ref.watch(authRepositoryProvider);
  final gate = AuthGate(
    signedIn: auth.currentUser != null,
    changes: auth.authStateChanges().map((u) => u != null),
  );
  final router = buildRouter(gate: gate, pendingJoin: ref.read(pendingJoinProvider));
  ref.onDispose(() {
    router.dispose();
    gate.dispose();
  });
  return router;
});

/// What the app hands to `MaterialApp.router`: [routerProvider] behind [SafeRouteParser].
final routerConfigProvider = Provider<RouterConfig<Object>>(
  (ref) => safeRouterConfig(ref.watch(routerProvider)),
);

/// [router] with every location checked before go_router matches it (R4, S-474): go_router decodes path
/// parameters while matching, before any redirect runs, so an app link like `splitify://x/groups/%BA`
/// threw a FormatException out of the Router and left a broken screen. Such a location opens Groups (or
/// the welcome page when signed out) instead.
RouterConfig<RouteMatchList> safeRouterConfig(GoRouter router) => RouterConfig<RouteMatchList>(
  routeInformationProvider: router.routeInformationProvider,
  routeInformationParser: SafeRouteParser(router.routeInformationParser),
  routerDelegate: router.routerDelegate,
  backButtonDispatcher: router.backButtonDispatcher,
);

/// A route parser that replaces a location whose escapes don't decode with [Routes.groups].
class SafeRouteParser<T> extends RouteInformationParser<T> {
  SafeRouteParser(this.inner);

  final RouteInformationParser<T> inner;

  @override
  Future<T> parseRouteInformationWithDependencies(
    RouteInformation routeInformation,
    BuildContext context,
  ) => inner.parseRouteInformationWithDependencies(
    _decodes(routeInformation.uri)
        ? routeInformation
        : RouteInformation(
            uri: Uri(path: Routes.groups),
            state: routeInformation.state,
          ),
    context,
  );

  @override
  RouteInformation? restoreRouteInformation(T configuration) =>
      inner.restoreRouteInformation(configuration);
}
