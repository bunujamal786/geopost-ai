import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';

import '../data/auth_repository.dart';
import '../data/demo_data.dart';
import '../data/house_repository.dart';
import '../main.dart' show RegistrationScreen;
import '../screens/home/home_screen.dart';
import '../screens/home/house_id_screen.dart';
import '../screens/home/navigate_screen.dart';
import '../screens/home/notifications_screen.dart';
import '../screens/home/photo_screen.dart';
import '../screens/home/share_screen.dart';
import '../screens/start/login_screen.dart';
import '../screens/start/otp_screen.dart';
import '../screens/start/welcome_screen.dart';
import 'app_shell.dart';
import 'placeholder_screen.dart';
import 'routes.dart';

GoRoute _placeholder(String path, String name, {List<RouteBase> routes = const []}) {
  final spec = screenByName(name);
  return GoRoute(
    path: path,
    name: name,
    builder: (context, state) => PlaceholderScreen(spec: spec),
    routes: routes,
  );
}

/// Builds the app router. Create one per app instance (see GeoPostApp).
///
/// Until build step 5 replaces it, `/register/address` shows the existing
/// RegistrationScreen (GPS capture + OSM map picker), so that flow is
/// unchanged. Sign-in uses [auth] and house data uses [house]; by default
/// both are the in-memory demo (lib/data/demo_data.dart).
GoRouter createRouter({
  String? initialLocation,
  bool includeDevRoutes = kDebugMode,
  AuthRepository? auth,
  HouseRepository? house,
}) {
  final authRepository = auth ?? DemoAuthRepository();
  final houseRepository = house ?? DemoHouseRepository();
  return GoRouter(
    initialLocation: initialLocation,
    errorBuilder: (context, state) =>
        RouteNotFoundScreen(onHome: () => context.go(AppRoutes.welcome)),
    routes: [
      GoRoute(
        path: AppRoutes.welcome,
        name: 'Welcome',
        builder: (context, state) => const WelcomeScreen(),
      ),
      GoRoute(
        path: AppRoutes.login,
        name: 'Login',
        builder: (context, state) => LoginScreen(auth: authRepository),
        routes: [
          GoRoute(
            path: 'otp',
            name: 'Otp',
            builder: (context, state) => OtpScreen(auth: authRepository),
          ),
        ],
      ),

      // Registration flow (no tab bar).
      GoRoute(
        path: '/register',
        redirect: (context, state) =>
            state.uri.path == '/register' ? AppRoutes.regAddress : null,
        routes: [
          GoRoute(
            path: 'address',
            name: 'RegAddress',
            builder: (context, state) => const RegistrationScreen(),
          ),
          _placeholder('gps', 'RegGps'),
          _placeholder('pin', 'RegPin'),
          _placeholder('review', 'RegReview'),
          _placeholder('done', 'RegDone'),
          _placeholder('gps-denied', 'GpsDenied'),
        ],
      ),

      // Citizen app with bottom tabs.
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AppShell(navigationShell: shell),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(
              path: AppRoutes.home,
              name: 'Home',
              builder: (context, state) => HomeScreen(repo: houseRepository),
              routes: [
                GoRoute(
                  path: 'notifications',
                  name: 'Notifications',
                  builder: (context, state) =>
                      NotificationsScreen(repo: houseRepository),
                ),
              ],
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: AppRoutes.houseId,
              name: 'Main',
              builder: (context, state) => HouseIdScreen(repo: houseRepository),
              routes: [
                GoRoute(
                  path: 'share',
                  name: 'Share',
                  builder: (context, state) => ShareScreen(repo: houseRepository),
                ),
                GoRoute(
                  path: 'navigate',
                  name: 'Navigate',
                  builder: (context, state) =>
                      NavigateScreen(repo: houseRepository),
                ),
                GoRoute(
                  path: 'photo',
                  name: 'Photo',
                  builder: (context, state) => PhotoScreen(repo: houseRepository),
                ),
              ],
            ),
          ]),
          StatefulShellBranch(routes: [
            _placeholder(AppRoutes.household, 'Household', routes: [
              _placeholder('member/:memberId', 'Member'),
              _placeholder('add', 'AddMember'),
              _placeholder('activity', 'Activity'),
            ]),
          ]),
          StatefulShellBranch(routes: [
            _placeholder(AppRoutes.settings, 'Settings'),
          ]),
        ],
      ),

      // Delivery partner app (separate role; no citizen tabs).
      _placeholder(AppRoutes.deliveryList, 'DeliveryList', routes: [
        _placeholder('scan', 'ScanLabel'),
        _placeholder('label', 'LabelRead'),
        _placeholder('match', 'LabelMatch'),
        _placeholder('no-match', 'NoMatch'),
        _placeholder('history', 'History'),
        _placeholder('house/:jobId', 'DeliveryHouse', routes: [
          _placeholder('proof', 'Proof'),
          _placeholder('failed', 'DeliveryFailed'),
        ]),
      ]),

      if (includeDevRoutes)
        GoRoute(
          path: AppRoutes.devScreens,
          builder: (context, state) => const DevScreenIndex(),
        ),
    ],
  );
}
