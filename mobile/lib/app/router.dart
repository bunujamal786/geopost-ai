import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart' as geolocator;
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;

import '../api/api_client.dart';
import '../api/api_config.dart';
import '../data/auth_repository.dart';
import '../data/server_auth_repository.dart';
import '../data/admin_repository.dart';
import '../data/delivery_repository.dart';
import '../screens/admin/admin_screens.dart';
import '../data/demo_data.dart';
import '../delivery/maps_handoff.dart';
import '../delivery/parcel_search.dart';
import '../photos/photo_capture.dart';
import '../screens/delivery/delivery_house_screens.dart';
import '../screens/delivery/delivery_search_screen.dart';
import '../screens/delivery/last_fifty_screen.dart';
import '../screens/delivery/delivery_screens.dart';
import '../data/google_maps_services.dart';
import '../maps/photon_client.dart';
import '../maps/map_provider.dart';
import '../data/nominatim.dart';
import '../screens/register/google_pin_screen.dart';
import '../data/house_repository.dart';
import '../data/household_repository.dart';
import '../screens/household/activity_screen.dart';
import '../screens/household/household_screens.dart';
import '../screens/settings/settings_screens.dart';
import '../data/registration_repository.dart';
import '../location/location_capture.dart';
import '../screens/register/gps_denied_screen.dart';
import '../screens/register/reg_address_screen.dart';
import '../screens/register/reg_done_screen.dart';
import '../screens/register/reg_gps_screen.dart';
import '../screens/register/reg_pin_screen.dart';
import '../screens/register/reg_review_screen.dart';
import '../screens/start/consent_screen.dart';
import '../screens/start/home_new_screen.dart';
import 'server_mode.dart';
import 'session.dart';
import '../screens/home/home_screen.dart';
import '../screens/home/house_id_screen.dart';
import '../screens/home/navigate_screen.dart';
import '../screens/home/notifications_screen.dart';
import '../screens/home/photo_screen.dart';
import '../screens/home/share_screen.dart';
import '../screens/start/login_screen.dart';
import '../screens/start/otp_screen.dart';
import '../screens/start/password_screens.dart';
import '../screens/start/welcome_screen.dart';
import '../widgets/notice_listener.dart';
import 'app_shell.dart';
import 'placeholder_screen.dart';
import 'routes.dart';


bool _isTabRoute(String path) {
  bool under(String root) => path == root || path.startsWith('$root/');
  return under(AppRoutes.home) ||
      under(AppRoutes.houseId) ||
      under(AppRoutes.household) ||
      under(AppRoutes.settings);
}

/// Sign-in for this app instance (A1): the server's (B2) when [baseUri] is
/// set (`--dart-define=API_BASE_URL=...`), the demo otherwise. In server mode
/// the account's name from the server becomes the Profile name, and Log out
/// also ends the session on the server. Every other repository stays demo
/// until A2 / A3.
AuthRepository authRepositoryFor(AppSession session, {Uri? baseUri, http.Client? client}) {
  if (baseUri == null) return DemoAuthRepository();
  final auth = ServerAuthRepository(
    api: ApiClient(baseUri: baseUri, client: client),
    onSignedIn: session.setUserName,
  );
  session.onSignOut = auth.signOut;
  return auth;
}

/// Builds the app router. Create one per app instance (see GeoPostApp).
/// [apiBaseUri] (tests) overrides `API_BASE_URL`; both null = demo sign-in.
///
/// FLOW.md: before the house is registered there is no tab bar (HomeNew,
/// `/start`); tab routes redirect there. After registering, `/start`
/// redirects to Home. Everything uses in-memory demo repositories unless
/// injected (lib/data/demo_data.dart).
GoRouter createRouter({
  String? initialLocation,
  bool includeDevRoutes = kDebugMode,
  AppSession? session,
  AuthRepository? auth,
  HouseRepository? house,
  HouseholdRepository? household,
  DeliveryRepository? delivery,
  AdminRepository? admin,
  UrlOpener? openUrl,
  PhotoCapture? camera,
  SessionPhotos? photos,
  CallService? calls,
  RegistrationRepository? registration,
  LocationCaptureService? locationService,
  AddressSearch? search,
  ReverseGeocoder? reverse,
  AddressSuggest? suggest,
  Future<void> Function()? openAppSettings,
  String googleMapsKey = GoogleMapsConfig.apiKey,
  MapProvider? mapProvider,
  Uri? apiBaseUri,
  ServerRepositories? server,
}) {
  // App-wide map provider, decided once for this session (Google when a key
  // is configured, OSM otherwise; OSM for the rest of the session if Google
  // rejects the key).
  final maps = mapProvider ?? MapProvider(googleKey: googleMapsKey);
  final appSession = session ?? AppSession();
  // [server] (A2): the server's repositories; the rest stays demo.
  // Server mode (A2): `API_BASE_URL` (or [apiBaseUri] in tests) set ->
  // sign-in, house, registration, household and photos use the server;
  // delivery and admin stay demo (A3 / B5).
  final serverBase = apiBaseUri ?? ApiConfig.baseUri;
  final serverRepos = server ??
      (auth == null && serverBase != null ? ServerRepositories(appSession, baseUri: serverBase) : null);
  final authRepository = auth ?? serverRepos?.auth ?? DemoAuthRepository();
  final houseRepository = house ?? serverRepos?.houses ?? DemoHouseRepository();
  // A session that is already registered shows the design's demo household;
  // a house registered in this session starts with "Only you so far".
  final householdRepository = household ??
      serverRepos?.household ??
      DemoHouseholdRepository(fullDemo: appSession.registered);
  final deliveryRepository = delivery ?? DemoDeliveryRepository();
  final urlOpener = openUrl ?? defaultUrlOpener;
  // Masked calls: demo until the server's masked-calling service exists.
  final callService = calls ?? DemoCallService(household: householdRepository);
  final photoCamera = camera ?? const ImagePickerCapture();
  // In memory, this session only (server mode: also kept on the server).
  final sessionPhotos = photos ?? serverRepos?.photos ?? SessionPhotos();
  final adminRepository = admin ?? DemoAdminRepository();
  final registrationRepository = registration ??
      serverRepos?.registration ??
      DemoRegistrationRepository(houses: houseRepository);
  final location = locationService ?? LocationCaptureService.device();
  // One shared Nominatim client so search and road lookups together stay
  // within 1 request per second.
  final nominatim = (search == null || reverse == null) ? NominatimClient() : null;
  final addressSearch = search ?? nominatim!;
  final reverseGeocoder = reverse ?? nominatim!;
  // Suggestions while typing come from Photon (Nominatim forbids it).
  final addressSuggest = suggest ?? PhotonClient();
  final openSettings =
      openAppSettings ?? () async => geolocator.Geolocator.openAppSettings();
  // edit=1: from Review (back to Review). edit=house: owner edit from
  // House ID (saved by HouseIdScreen, status back to pending).
  bool editing(GoRouterState state) =>
      const {'1', 'house'}.contains(state.uri.queryParameters['edit']);

  return GoRouter(
    initialLocation: initialLocation,
    refreshListenable: appSession.routeRefresh,
    redirect: (context, state) {
      final path = state.matchedLocation;
      // Delivery-partner mode: the app opens DeliveryList until "Log out".
      if (appSession.deliveryMode && path == AppRoutes.welcome) {
        return AppRoutes.deliveryList;
      }
      if (!appSession.registered && _isTabRoute(path)) {
        return path.startsWith(AppRoutes.settings)
            ? AppRoutes.account
            : AppRoutes.homeNew;
      }
      if (appSession.registered && path == AppRoutes.homeNew) {
        return AppRoutes.home;
      }
      return null;
    },
    errorBuilder: (context, state) =>
        RouteNotFoundScreen(onHome: () => context.go(AppRoutes.welcome)),
    routes: [
      GoRoute(
        path: AppRoutes.welcome,
        name: 'Welcome',
        builder: (context, state) => WelcomeScreen(session: appSession),
      ),
      GoRoute(
        path: AppRoutes.login,
        name: 'Login',
        builder: (context, state) =>
            LoginScreen(
              auth: authRepository,
              session: appSession,
              partner: state.uri.queryParameters['as'] == 'partner',
            ),
        routes: [
          GoRoute(
            path: 'otp',
            name: 'Otp',
            builder: (context, state) => OtpScreen(
              auth: authRepository,
              session: appSession,
              partner: state.uri.queryParameters['as'] == 'partner',
              purpose: AuthPurpose.parse(state.uri.queryParameters['for']),
            ),
          ),
          GoRoute(
            path: 'new-password',
            name: 'NewPassword',
            builder: (context, state) => NewPasswordScreen(
              auth: authRepository,
              session: appSession,
              purpose: AuthPurpose.parse(state.uri.queryParameters['for']),
              partner: state.uri.queryParameters['as'] == 'partner',
            ),
          ),
          GoRoute(
            // Partners never sign up themselves; the server will later allow
            // this only for numbers on the hub's approved list.
            path: 'setup',
            name: 'PartnerSetup',
            builder: (context, state) => SendCodeScreen(
              auth: authRepository,
              purpose: AuthPurpose.setup,
              partner: true,
            ),
          ),
          GoRoute(
            path: 'reset',
            name: 'ResetPassword',
            builder: (context, state) => SendCodeScreen(
              auth: authRepository,
              purpose: AuthPurpose.reset,
              partner: state.uri.queryParameters['as'] == 'partner',
            ),
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.signup,
        name: 'CreateAccount',
        builder: (context, state) => SendCodeScreen(auth: authRepository, purpose: AuthPurpose.signup),
        routes: [
          GoRoute(
            path: 'details',
            name: 'CreateDetails',
            builder: (context, state) => CreateAccountDetailsScreen(
              auth: authRepository,
              session: appSession,
              household: householdRepository,
            ),
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.consent,
        name: 'Consent',
        builder: (context, state) => ConsentScreen(session: appSession),
      ),
      GoRoute(
        path: AppRoutes.homeNew,
        name: 'HomeNew',
        builder: (context, state) => const HomeNewScreen(),
      ),
      // Settings before registering (no tab bar). Built in Part C.
      GoRoute(
        path: AppRoutes.account,
        builder: (context, state) => SettingsScreen(
          session: appSession,
          languagePath: AppRoutes.accountLanguage,
          profilePath: AppRoutes.accountProfile,
          passwordPath: AppRoutes.accountPassword,
          choiceError: serverRepos?.choiceError,
        ),
        routes: [
          GoRoute(
            path: 'language',
            builder: (context, state) => LanguageScreen(session: appSession),
          ),
          GoRoute(
            path: 'profile',
            builder: (context, state) => ProfileScreen(session: appSession, household: householdRepository),
          ),
          GoRoute(
            path: 'password',
            builder: (context, state) => ChangePasswordScreen(auth: authRepository),
          ),
        ],
      ),

      // Registration flow (no tab bar), FLOW.md order.
      GoRoute(
        path: '/register',
        redirect: (context, state) =>
            state.uri.path == '/register' ? AppRoutes.regGps : null,
        routes: [
          GoRoute(
            path: 'gps',
            name: 'RegGps',
            builder: (context, state) => RegGpsScreen(
              registration: registrationRepository,
              locationService: location,
              startNew: state.uri.queryParameters['new'] == '1',
              editing: editing(state),
            ),
          ),
          GoRoute(
            path: 'gps-denied',
            name: 'GpsDenied',
            builder: (context, state) =>
                GpsDeniedScreen(openSettings: openSettings),
          ),
          GoRoute(
            path: 'pin',
            name: 'RegPin',
            // Google picker only with a key (from .env at build time);
            // otherwise, or if Google rejects the key, the OSM picker.
            builder: (context, state) => MapProviderSwitch(
              provider: maps,
              osm: (_) => RegPinScreen(
                registration: registrationRepository,
                locationService: location,
                search: addressSearch,
                reverse: reverseGeocoder,
                suggest: addressSuggest,
                editing: editing(state),
              ),
              google: (_) => GooglePinScreen(
                registration: registrationRepository,
                locationService: location,
                google: maps.google!,
                onUnavailable: maps.reject,
                editing: editing(state),
              ),
            ),
          ),
          GoRoute(
            path: 'details',
            name: 'RegAddress',
            builder: (context, state) => NoticeListener(
              notice: serverRepos?.photoSync.error,
              child: RegAddressScreen(
                registration: registrationRepository,
                reverse: reverseGeocoder,
                editing: editing(state),
                editingHouse: state.uri.queryParameters['edit'] == 'house',
                camera: photoCamera,
                photos: sessionPhotos,
                session: appSession,
              ),
            ),
          ),
          GoRoute(
            path: 'review',
            name: 'RegReview',
            builder: (context, state) => RegReviewScreen(
              registration: registrationRepository,
              session: appSession,
            ),
          ),
          GoRoute(
            path: 'done',
            name: 'RegDone',
            builder: (context, state) => RegDoneScreen(houses: houseRepository),
          ),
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
              builder: (context, state) => HomeScreen(
                repo: houseRepository,
                household: householdRepository,
                session: appSession,
                photos: sessionPhotos,
              ),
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
              builder: (context, state) => HouseIdScreen(
                repo: houseRepository,
                registration: registrationRepository,
              ),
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
                      NavigateScreen(
                        repo: houseRepository,
                        mapProvider: maps,
                        openUrl: urlOpener,
                      ),
                ),
                GoRoute(
                  path: 'photo',
                  name: 'Photo',
                  builder: (context, state) => NoticeListener(
                    notice: serverRepos?.photoSync.error,
                    child: PhotoScreen(
                      repo: houseRepository,
                      camera: photoCamera,
                      photos: sessionPhotos,
                    ),
                  ),
                ),
                GoRoute(
                  path: 'report',
                  name: 'ReportWrong',
                  builder: (context, state) => ReportWrongScreen(
                    household: householdRepository,
                    houses: houseRepository,
                  ),
                ),
              ],
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: AppRoutes.household,
              name: 'Household',
              builder: (context, state) => HouseholdScreen(
                household: householdRepository,
                houses: houseRepository,
              ),
              routes: [
                GoRoute(
                  path: 'member/:memberId',
                  name: 'Member',
                  builder: (context, state) => MemberScreen(
                    household: householdRepository,
                    memberId: state.pathParameters['memberId']!,
                  ),
                  routes: [
                    GoRoute(
                      path: 'edit',
                      name: 'EditMember',
                      builder: (context, state) => EditMemberScreen(
                        household: householdRepository,
                        memberId: state.pathParameters['memberId']!,
                      ),
                    ),
                  ],
                ),
                GoRoute(
                  path: 'add',
                  name: 'AddMember',
                  builder: (context, state) => AddMemberScreen(
                    household: householdRepository,
                    houses: houseRepository,
                  ),
                ),
                GoRoute(
                  path: 'activity',
                  name: 'Activity',
                  builder: (context, state) =>
                      ActivityScreen(household: householdRepository),
                ),
              ],
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: AppRoutes.settings,
              name: 'Settings',
              builder: (context, state) => SettingsScreen(
                session: appSession,
                languagePath: AppRoutes.settingsLanguage,
                profilePath: AppRoutes.settingsProfile,
                passwordPath: AppRoutes.settingsPassword,
                choiceError: serverRepos?.choiceError,
              ),
              routes: [
                GoRoute(
                  path: 'language',
                  name: 'Language',
                  builder: (context, state) => LanguageScreen(session: appSession),
                ),
                GoRoute(
                  path: 'profile',
                  name: 'Profile',
                  builder: (context, state) => ProfileScreen(session: appSession, household: householdRepository),
                ),
                GoRoute(
                  path: 'password',
                  name: 'ChangePassword',
                  builder: (context, state) => ChangePasswordScreen(auth: authRepository),
                ),
              ],
            ),
          ]),
        ],
      ),

      // Delivery partner app (separate mode; no citizen tabs).
      GoRoute(
        path: AppRoutes.deliveryList,
        name: 'DeliveryList',
        builder: (context, state) => DeliveryListScreen(
          delivery: deliveryRepository,
          session: appSession,
        ),
        routes: [
          GoRoute(
            path: 'search',
            name: 'DeliverySearch',
            builder: (context, state) => DeliverySearchScreen(
              delivery: deliveryRepository,
              initialScope: state.uri.queryParameters['in'] == 'id' ? SearchIn.houseId : SearchIn.all,
            ),
          ),
          GoRoute(
            path: 'scan',
            name: 'ScanLabel',
            builder: (context, state) => ScanLabelScreen(delivery: deliveryRepository),
          ),
          GoRoute(
            path: 'label',
            name: 'LabelRead',
            builder: (context, state) => LabelReadScreen(delivery: deliveryRepository),
          ),
          GoRoute(
            path: 'match',
            name: 'LabelMatch',
            builder: (context, state) => LabelMatchScreen(delivery: deliveryRepository),
          ),
          GoRoute(
            path: 'no-match',
            name: 'NoMatch',
            builder: (context, state) => NoMatchScreen(delivery: deliveryRepository),
          ),
          GoRoute(
            path: 'history',
            name: 'History',
            builder: (context, state) => HistoryScreen(delivery: deliveryRepository),
          ),
          GoRoute(
            path: 'offline',
            name: 'Offline',
            builder: (context, state) => OfflineScreen(delivery: deliveryRepository),
          ),
          GoRoute(
            path: 'house/:jobId',
            name: 'DeliveryHouse',
            builder: (context, state) => DeliveryHouseScreen(
              jobId: state.pathParameters['jobId']!,
              delivery: deliveryRepository,
              household: householdRepository,
              session: appSession,
              openUrl: urlOpener,
              mapProvider: maps,
              calls: callService,
              photos: sessionPhotos,
              residentHouse: houseRepository,
            ),
            routes: [
              GoRoute(
                path: 'arrive',
                name: 'LastFifty',
                builder: (context, state) => LastFiftyScreen(
                  jobId: state.pathParameters['jobId']!,
                  delivery: deliveryRepository,
                  photos: sessionPhotos,
                  session: appSession,
                  calls: callService,
                ),
              ),
              GoRoute(
                path: 'proof',
                name: 'Proof',
                builder: (context, state) => ProofScreen(
                  jobId: state.pathParameters['jobId']!,
                  delivery: deliveryRepository,
                  camera: photoCamera,
                  photos: sessionPhotos,
                ),
              ),
              GoRoute(
                path: 'failed',
                name: 'DeliveryFailed',
                builder: (context, state) => DeliveryFailedScreen(
                  jobId: state.pathParameters['jobId']!,
                  delivery: deliveryRepository,
                ),
              ),
            ],
          ),
        ],
      ),

      // Pilot-team admin, clearly marked; a separate web build comes later.
      GoRoute(
        path: AppRoutes.admin,
        name: 'Admin',
        builder: (context, state) => AdminQueueScreen(repo: adminRepository),
        routes: [
          GoRoute(
            path: 'audit',
            name: 'AdminAudit',
            builder: (context, state) => AdminAuditScreen(repo: adminRepository),
          ),
        ],
      ),

      if (includeDevRoutes)
        GoRoute(
          path: AppRoutes.devScreens,
          builder: (context, state) => const DevScreenIndex(),
        ),
    ],
  );
}
