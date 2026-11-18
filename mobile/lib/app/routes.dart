/// Route paths for the citizen and delivery apps.
///
/// Path parameters carry opaque demo IDs only. Never put names, phone
/// numbers, addresses or coordinates in a route.
abstract final class AppRoutes {
  // Start
  static const welcome = '/';
  static const login = '/login';
  static const otp = '/login/otp';

  // Citizen tabs
  static const home = '/home';
  static const notifications = '/home/notifications';
  static const houseId = '/id';
  static const share = '/id/share';
  static const navigate = '/id/navigate';
  static const photo = '/id/photo';
  static const household = '/household';
  static const addMember = '/household/add';
  static const activity = '/household/activity';
  static String member(String memberId) => '/household/member/$memberId';
  static const settings = '/settings';

  // Registration (no tab bar)
  static const regAddress = '/register/address';
  static const regGps = '/register/gps';
  static const regPin = '/register/pin';
  static const regReview = '/register/review';
  static const regDone = '/register/done';
  static const gpsDenied = '/register/gps-denied';

  // Delivery partner app (no citizen tab bar)
  static const deliveryList = '/delivery';
  static const scanLabel = '/delivery/scan';
  static const labelRead = '/delivery/label';
  static const labelMatch = '/delivery/match';
  static const noMatch = '/delivery/no-match';
  static const history = '/delivery/history';
  static String deliveryHouse(String jobId) => '/delivery/house/$jobId';
  static String proof(String jobId) => '/delivery/house/$jobId/proof';
  static String deliveryFailed(String jobId) => '/delivery/house/$jobId/failed';

  // Debug-only index of every route.
  static const devScreens = '/dev/screens';

  /// Opaque demo IDs used until the backend exists (Stage 5+).
  static const demoMemberId = 'm-demo-01';
  static const demoJobId = 'j-demo-01';
}

/// One entry per app screen: its design file, path and the build step that
/// replaces the placeholder. Used by the placeholder screens, the debug index
/// and the route tests.
class ScreenSpec {
  const ScreenSpec({
    required this.name,
    required this.title,
    required this.path,
    required this.step,
    this.links = const [],
  });

  /// Design file name in docs/design/screens (without .dc.html).
  final String name;
  final String title;

  /// Concrete path (parameters filled with demo IDs).
  final String path;

  /// Build step from docs/design/BUILD_PROMPT.md; 0 = already built.
  final int step;

  /// Design names this screen links to (from the .dc.html hrefs).
  final List<String> links;
}

const _member = '/household/member/${AppRoutes.demoMemberId}';
const _house = '/delivery/house/${AppRoutes.demoJobId}';

/// The 29 app screens. Admin and AdminAudit are a separate web entry
/// (BUILD_PROMPT step 8, pending); Spec is a style sheet, not a screen.
const List<ScreenSpec> appScreens = [
  ScreenSpec(name: 'Welcome', title: 'Welcome', path: AppRoutes.welcome, step: 3, links: ['Login', 'RegAddress']),
  ScreenSpec(name: 'Login', title: 'Log in', path: AppRoutes.login, step: 3, links: ['Otp', 'RegAddress']),
  ScreenSpec(name: 'Otp', title: 'Verify mobile', path: AppRoutes.otp, step: 3, links: ['Home', 'Login']),
  ScreenSpec(name: 'Home', title: 'Home', path: AppRoutes.home, step: 4, links: ['Main', 'Share', 'Household', 'Activity', 'Navigate', 'RegAddress', 'Settings', 'Notifications']),
  ScreenSpec(name: 'Notifications', title: 'Notifications', path: AppRoutes.notifications, step: 4, links: ['Home']),
  ScreenSpec(name: 'Main', title: 'House ID card', path: AppRoutes.houseId, step: 4, links: ['Share', 'Navigate', 'Photo', 'Household']),
  ScreenSpec(name: 'Share', title: 'Share securely', path: AppRoutes.share, step: 4, links: ['Main']),
  ScreenSpec(name: 'Navigate', title: 'Navigate', path: AppRoutes.navigate, step: 4, links: ['Main']),
  ScreenSpec(name: 'Photo', title: 'Photo and landmarks', path: AppRoutes.photo, step: 4, links: ['Main']),
  ScreenSpec(name: 'RegAddress', title: 'Register: address', path: AppRoutes.regAddress, step: 5, links: ['RegGps']),
  ScreenSpec(name: 'RegGps', title: 'Register: GPS readings', path: AppRoutes.regGps, step: 5, links: ['RegPin', 'GpsDenied']),
  ScreenSpec(name: 'RegPin', title: 'Register: entrance pin', path: AppRoutes.regPin, step: 5, links: ['RegReview']),
  ScreenSpec(name: 'RegReview', title: 'Register: review', path: AppRoutes.regReview, step: 5, links: ['RegDone', 'RegAddress', 'RegGps', 'RegPin']),
  ScreenSpec(name: 'RegDone', title: 'Register: done', path: AppRoutes.regDone, step: 5, links: ['Home', 'Main']),
  ScreenSpec(name: 'GpsDenied', title: 'GPS permission denied', path: AppRoutes.gpsDenied, step: 5, links: ['RegGps', 'RegPin']),
  ScreenSpec(name: 'Household', title: 'Household', path: AppRoutes.household, step: 6, links: ['Member', 'AddMember', 'Activity', 'Main']),
  ScreenSpec(name: 'Member', title: 'Member detail', path: _member, step: 6, links: ['AddMember', 'Household']),
  ScreenSpec(name: 'AddMember', title: 'Add member', path: AppRoutes.addMember, step: 6, links: ['Household']),
  ScreenSpec(name: 'Activity', title: 'Access activity', path: AppRoutes.activity, step: 6, links: ['Household']),
  ScreenSpec(name: 'Settings', title: 'Settings', path: AppRoutes.settings, step: 6, links: ['Activity', 'Welcome']),
  ScreenSpec(name: 'DeliveryList', title: "Today's deliveries", path: AppRoutes.deliveryList, step: 7, links: ['ScanLabel', 'DeliveryHouse', 'History', 'Login']),
  ScreenSpec(name: 'ScanLabel', title: 'Scan label', path: AppRoutes.scanLabel, step: 7, links: ['LabelRead', 'DeliveryList']),
  ScreenSpec(name: 'LabelRead', title: 'Check label text', path: AppRoutes.labelRead, step: 7, links: ['LabelMatch', 'ScanLabel']),
  ScreenSpec(name: 'LabelMatch', title: 'House match', path: AppRoutes.labelMatch, step: 7, links: ['DeliveryHouse', 'NoMatch', 'LabelRead']),
  ScreenSpec(name: 'NoMatch', title: 'No match', path: AppRoutes.noMatch, step: 7, links: ['ScanLabel', 'LabelMatch', 'DeliveryList']),
  ScreenSpec(name: 'DeliveryHouse', title: 'House', path: _house, step: 7, links: ['Proof', 'DeliveryFailed', 'DeliveryList']),
  ScreenSpec(name: 'Proof', title: 'Proof of delivery', path: '$_house/proof', step: 7, links: ['DeliveryList', 'DeliveryHouse']),
  ScreenSpec(name: 'DeliveryFailed', title: 'Report a problem', path: '$_house/failed', step: 7, links: ['DeliveryList', 'DeliveryHouse']),
  ScreenSpec(name: 'History', title: 'Delivery history', path: AppRoutes.history, step: 7, links: ['DeliveryList']),
];

ScreenSpec screenByName(String name) =>
    appScreens.firstWhere((s) => s.name == name);
