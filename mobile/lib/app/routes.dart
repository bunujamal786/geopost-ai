import '../data/auth_repository.dart';

/// Route paths for the citizen and delivery apps.
///
/// Path parameters carry opaque demo IDs only. Never put names, phone
/// numbers, addresses or coordinates in a route.
abstract final class AppRoutes {
  // Start
  static const welcome = '/';
  static const login = '/login';
  static const otp = '/login/otp';

  /// r8: "Create account" (mobile + Send code), then Otp, then details.
  static const signup = '/signup';

  /// r8: "Create your account" (name + password) after the sign-up code.
  static const signupDetails = '/signup/details';

  /// r8: "Reset password" (mobile + Send code), then Otp, then new password.
  static const resetPassword = '/login/reset';

  /// r8: first-time delivery partner, "Set your password" (mobile + Send
  /// code), then Otp, then "Set your password". Always partner mode.
  static const partnerSetup = '/login/setup';

  /// r8: "Set a new password" after a reset code (`?for=reset`), or "Set your
  /// password" for a first-time partner (`?for=setup&as=partner`).
  static const newPassword = '/login/new-password';
  static String newPasswordFor(AuthPurpose purpose, {bool partner = false}) =>
      '$newPassword?for=${purpose.name}${partner ? '&as=partner' : ''}';

  /// Otp for a purpose; only the purpose word goes in the route.
  static String otpFor(AuthPurpose purpose, {bool partner = false}) =>
      '$otp?for=${purpose.name}${partner ? '&as=partner' : ''}';
  static const consent = '/consent';

  /// Home before the house is registered (HomeNew): no tab bar.
  static const homeNew = '/start';

  /// Settings opened from the HomeNew avatar (no tab bar, before registering).
  static const account = '/account';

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
  static String editMember(String memberId) => '/household/member/$memberId/edit';
  static const settings = '/settings';
  static const settingsLanguage = '/settings/language';
  static const settingsProfile = '/settings/profile';
  static const accountProfile = '/account/profile';

  /// r8: Settings > Change password (with tabs, and from the HomeNew avatar).
  static const settingsPassword = '/settings/password';
  static const accountPassword = '/account/password';
  static const accountLanguage = '/account/language';
  static const reportWrong = '/id/report';

  // Registration (no tab bar). FLOW.md order: GPS -> entrance pin ->
  // house details -> review -> done.
  static const regGps = '/register/gps';
  static const regStart = regGps;
  static const regPin = '/register/pin';
  static const regAddress = '/register/details';
  static const regReview = '/register/review';
  static const regDone = '/register/done';
  static const gpsDenied = '/register/gps-denied';

  // Delivery partner app (no citizen tab bar)
  static const deliveryList = '/delivery';
  static const scanLabel = '/delivery/scan';
  static const deliverySearch = '/delivery/search';
  static const labelRead = '/delivery/label';
  static const labelMatch = '/delivery/match';
  static const noMatch = '/delivery/no-match';
  static const history = '/delivery/history';
  static const offline = '/delivery/offline';
  static String deliveryHouse(String jobId) => '/delivery/house/$jobId';
  static String proof(String jobId) => '/delivery/house/$jobId/proof';
  static String lastFifty(String jobId) => '/delivery/house/$jobId/arrive';
  static String deliveryFailed(String jobId) => '/delivery/house/$jobId/failed';

  // Pilot-team admin (demo; separate web build later).
  static const admin = '/admin';
  static const adminAudit = '/admin/audit';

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

/// App screens built so far or planned in this app (Part C adds Household
/// empty state, Language and Report wrong; Part D Offline; Part E Admin).
const List<ScreenSpec> appScreens = [
  ScreenSpec(name: 'Welcome', title: 'Welcome', path: AppRoutes.welcome, step: 5, links: ['Login']),
  ScreenSpec(name: 'Login', title: 'Log in', path: AppRoutes.login, step: 3, links: ['Otp', 'CreateAccount', 'ResetPassword', 'PartnerSetup']),
  ScreenSpec(name: 'CreateAccount', title: 'Create account', path: AppRoutes.signup, step: 3, links: ['Otp']),
  ScreenSpec(name: 'CreateDetails', title: 'Create your account', path: AppRoutes.signupDetails, step: 3, links: ['Consent']),
  ScreenSpec(name: 'ResetPassword', title: 'Reset password', path: AppRoutes.resetPassword, step: 3, links: ['Otp']),
  ScreenSpec(name: 'PartnerSetup', title: 'Set your password', path: AppRoutes.partnerSetup, step: 3, links: ['Otp']),
  ScreenSpec(name: 'NewPassword', title: 'Set a new password', path: AppRoutes.newPassword, step: 3, links: ['Home']),
  ScreenSpec(name: 'Otp', title: 'Verify mobile', path: AppRoutes.otp, step: 3, links: ['Consent', 'Login']),
  ScreenSpec(name: 'Consent', title: 'Your data, in plain words', path: AppRoutes.consent, step: 5, links: ['HomeNew']),
  ScreenSpec(name: 'HomeNew', title: 'Register your home first', path: AppRoutes.homeNew, step: 5, links: ['RegGps']),
  ScreenSpec(name: 'Home', title: 'Home', path: AppRoutes.home, step: 4, links: ['Main', 'Share', 'Household', 'Activity', 'Navigate', 'RegGps', 'Settings', 'Notifications']),
  ScreenSpec(name: 'Notifications', title: 'Notifications', path: AppRoutes.notifications, step: 4, links: ['Home']),
  ScreenSpec(name: 'Main', title: 'House ID card', path: AppRoutes.houseId, step: 4, links: ['Share', 'Navigate', 'Photo', 'Household']),
  ScreenSpec(name: 'Share', title: 'Share securely', path: AppRoutes.share, step: 4, links: ['Main']),
  ScreenSpec(name: 'Navigate', title: 'Navigate', path: AppRoutes.navigate, step: 4, links: ['Main']),
  ScreenSpec(name: 'Photo', title: 'Photo and landmarks', path: AppRoutes.photo, step: 4, links: ['Main']),
  ScreenSpec(name: 'RegGps', title: 'Register: GPS readings', path: AppRoutes.regGps, step: 5, links: ['RegPin', 'GpsDenied']),
  ScreenSpec(name: 'GpsDenied', title: 'Location is turned off', path: AppRoutes.gpsDenied, step: 5, links: ['RegGps', 'RegPin']),
  ScreenSpec(name: 'RegPin', title: 'Register: entrance pin', path: AppRoutes.regPin, step: 5, links: ['RegAddress']),
  ScreenSpec(name: 'RegAddress', title: 'About your house', path: AppRoutes.regAddress, step: 5, links: ['RegReview']),
  ScreenSpec(name: 'RegReview', title: 'Register: review', path: AppRoutes.regReview, step: 5, links: ['RegDone', 'RegAddress', 'RegPin', 'RegGps']),
  ScreenSpec(name: 'RegDone', title: 'Your House ID is ready', path: AppRoutes.regDone, step: 5, links: ['Main', 'Household']),
  ScreenSpec(name: 'Household', title: 'Household', path: AppRoutes.household, step: 6, links: ['Member', 'AddMember', 'Activity', 'Main']),
  ScreenSpec(name: 'Member', title: 'Member detail', path: _member, step: 6, links: ['AddMember', 'Household']),
  ScreenSpec(name: 'AddMember', title: 'Add member', path: AppRoutes.addMember, step: 6, links: ['Household']),
  ScreenSpec(name: 'Activity', title: 'Access activity', path: AppRoutes.activity, step: 6, links: ['Household']),
  ScreenSpec(name: 'Settings', title: 'Settings', path: AppRoutes.settings, step: 6, links: ['Profile', 'ChangePassword', 'Language', 'Activity', 'Welcome']),
  ScreenSpec(name: 'Profile', title: 'Profile details', path: AppRoutes.settingsProfile, step: 6, links: ['Settings']),
  ScreenSpec(name: 'ChangePassword', title: 'Change password', path: AppRoutes.settingsPassword, step: 6, links: ['Settings']),
  ScreenSpec(name: 'Language', title: 'Choose your language', path: AppRoutes.settingsLanguage, step: 6, links: ['Settings']),
  ScreenSpec(name: 'ReportWrong', title: 'Report a wrong location', path: AppRoutes.reportWrong, step: 6, links: ['Main']),
  ScreenSpec(name: 'DeliveryList', title: "Today's deliveries", path: AppRoutes.deliveryList, step: 7, links: ['ScanLabel', 'DeliverySearch', 'DeliveryHouse', 'History', 'Login']),
  ScreenSpec(name: 'DeliverySearch', title: 'Search parcels', path: AppRoutes.deliverySearch, step: 7, links: ['DeliveryHouse', 'ScanLabel', 'DeliveryList']),
  ScreenSpec(name: 'ScanLabel', title: 'Scan label', path: AppRoutes.scanLabel, step: 7, links: ['LabelRead', 'DeliveryList']),
  ScreenSpec(name: 'LabelRead', title: 'Check label text', path: AppRoutes.labelRead, step: 7, links: ['LabelMatch', 'ScanLabel']),
  ScreenSpec(name: 'LabelMatch', title: 'House match', path: AppRoutes.labelMatch, step: 7, links: ['DeliveryHouse', 'NoMatch', 'LabelRead']),
  ScreenSpec(name: 'NoMatch', title: 'No match', path: AppRoutes.noMatch, step: 7, links: ['ScanLabel', 'LabelMatch', 'DeliveryList']),
  ScreenSpec(name: 'DeliveryHouse', title: 'House', path: _house, step: 7, links: ['Proof', 'DeliveryFailed', 'DeliveryList']),
  ScreenSpec(name: 'LastFifty', title: 'Last 50 metres', path: '$_house/arrive', step: 7, links: ['Proof', 'DeliveryFailed', 'DeliveryHouse']),
  ScreenSpec(name: 'Proof', title: 'Proof of delivery', path: '$_house/proof', step: 7, links: ['DeliveryList', 'DeliveryHouse']),
  ScreenSpec(name: 'DeliveryFailed', title: 'Report a problem', path: '$_house/failed', step: 7, links: ['DeliveryList', 'DeliveryHouse']),
  ScreenSpec(name: 'History', title: 'Delivery history', path: AppRoutes.history, step: 7, links: ['DeliveryList']),
  ScreenSpec(name: 'Offline', title: 'You are offline', path: AppRoutes.offline, step: 7, links: ['DeliveryList']),
  ScreenSpec(name: 'Admin', title: 'Pending registrations', path: AppRoutes.admin, step: 8, links: ['AdminAudit']),
  ScreenSpec(name: 'AdminAudit', title: 'Who looked at what', path: AppRoutes.adminAudit, step: 8, links: ['Admin']),
];

ScreenSpec screenByName(String name) =>
    appScreens.firstWhere((s) => s.name == name);
