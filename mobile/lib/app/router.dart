import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';

import '../data/auth_repository.dart';
import '../data/demo_data.dart';
import '../main.dart' show RegistrationScreen;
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
/// unchanged. Sign-in uses [auth]; by default the in-memory demo.
GoRouter createRouter({
  String? initialLocation,
  bool includeDevRoutes = kDebugMode,
  AuthRepository? auth,
}) {
  final authRepository = auth ?? DemoAuthRepository();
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
            _placeholder(AppRoutes.home, 'Home', routes: [
              _placeholder('notifications', 'Notifications'),
            ]),
          ]),
          StatefulShellBranch(routes: [
            _placeholder(AppRoutes.houseId, 'Main', routes: [
              _placeholder('share', 'Share'),
              _placeholder('navigate', 'Navigate'),
              _placeholder('photo', 'Photo'),
            ]),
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
