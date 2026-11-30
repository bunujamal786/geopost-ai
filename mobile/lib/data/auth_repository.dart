/// Sign-in boundary for the citizen app. The demo implementation lives in
/// demo_data.dart; the server one (A1, B2 API) in server_auth_repository.dart.
abstract interface class AuthRepository {
  /// True only for the demo implementation. Screens use it to show the
  /// "Demo sign-in" notice.
  bool get isDemo;

  /// Masked form of the number a code was last requested for, e.g.
  /// "+91 98•••• 4521", or null if none. The full number is never exposed.
  String? get pendingMaskedMobile;

  /// Log in with mobile + password (r8). Throws [AuthException] with
  /// [AuthCopy.wrongLogin] on failure (never says which part was wrong).
  /// The password is never logged, stored or put in a route.
  /// [partner]: the delivery-partner sign-in; the server account must then be
  /// a delivery partner (and a resident's otherwise), or it fails the same way.
  Future<void> signInWithPassword({
    required String mobile,
    required String password,
    bool partner = false,
  });

  /// Requests a one-time code for [mobile] (10 digits, no country code).
  /// [purpose] and [partner] are remembered for [verifyOtp] and the password
  /// step that follows.
  Future<void> requestOtp(
    String mobile, {
    AuthPurpose purpose = AuthPurpose.login,
    bool partner = false,
  });

  /// Sends a new code to the pending number (OTP screen "Resend code").
  Future<void> resendOtp();

  /// Verifies a 6-digit code for the pending number.
  Future<void> verifyOtp(String code);

  /// After a sign-up code: creates the account with a name and a password
  /// that meets [PasswordRules]. The password is never logged or stored by
  /// the app (the server will keep only a hash).
  Future<void> createAccount({required String name, required String password});

  /// After a reset (or first-time partner) code: sets a new password that
  /// meets [PasswordRules] and signs in.
  Future<void> setNewPassword(String password);

  /// Settings > Change password (r8): checks [current] and sets [newPassword]
  /// (must meet [PasswordRules]). Throws [AuthException] with
  /// [AuthCopy.wrongCurrent] if the current password is wrong. Neither
  /// password is logged or stored by the app.
  Future<void> changePassword({required String current, required String newPassword});

  Future<void> signOut();
}

/// Why a one-time code is sent (r8). Only this word goes in the route
/// (`?for=`), never the number or a password.
enum AuthPurpose {
  /// Log in with OTP instead of the password.
  login,

  /// New account: code, then "Create your account".
  signup,

  /// Forgot password: code, then "Set a new password".
  reset,

  /// First-time delivery partner: code, then "Set your password".
  setup;

  static AuthPurpose parse(String? value) =>
      AuthPurpose.values.firstWhere((p) => p.name == value, orElse: () => AuthPurpose.login);
}

/// Password rules (r8), shown as a live checklist under the field.
abstract final class PasswordRules {
  static const minLength = 8;

  /// (label, passes) for each rule, in display order.
  static List<(String, bool)> check(String password) => [
    ('At least $minLength characters', password.length >= minLength),
    ('At least one letter', RegExp(r'[A-Za-z]').hasMatch(password)),
    ('At least one number', RegExp(r'[0-9]').hasMatch(password)),
  ];

  static bool ok(String password) => check(password).every((r) => r.$2);
}

abstract final class AuthCopy {
  static const mismatch = "Passwords don't match";
  static const wrongLogin = 'Wrong mobile number or password.';
  static const enterPassword = 'Enter your password.';
  static const wrongCurrent = 'Your current password is not right.';
  static const enterCurrent = 'Enter your current password.';
  static const weakPassword = 'Choose a password that meets the rules.';
  static const enterName = 'Enter your name.';
  static const enterCode = 'Enter all 6 digits of the code.';

  // A1: server answers (shown instead of any server text).
  static const network = "Can't reach the server. Check your connection and try again.";
  static const wrongCode = 'That code is wrong or has expired.';
  static const accountExists = 'This number already has an account. Log in instead.';
  static const smsNotSetUp = "Codes can't be sent right now. Try again later.";
  static const signInAgain = 'Please log in again.';
  static const somethingWrong = 'Something went wrong. Try again.';
  static const codeResent = 'We sent a new code.';

  /// "Too many tries. Try again in 15 minutes." ([seconds] from the server).
  static String tooManyTries(int? seconds) {
    if (seconds == null || seconds <= 0) return 'Too many tries. Try again later.';
    if (seconds < 60) return 'Too many tries. Try again in $seconds ${seconds == 1 ? 'second' : 'seconds'}.';
    final minutes = (seconds / 60).ceil();
    return 'Too many tries. Try again in $minutes ${minutes == 1 ? 'minute' : 'minutes'}.';
  }
}

class AuthException implements Exception {
  const AuthException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Same rule as the registration form: a 10-digit Indian mobile number.
final indianMobilePattern = RegExp(r'^[6-9][0-9]{9}$');

/// Returns digits only, so "98765 43210" validates.
String normaliseMobile(String input) => input.replaceAll(RegExp(r'\D'), '');

String? validateIndianMobile(String? input) {
  final digits = normaliseMobile(input ?? '');
  if (digits.isEmpty) return 'Enter your mobile number.';
  if (!indianMobilePattern.hasMatch(digits)) {
    return 'Enter a valid 10-digit Indian mobile number.';
  }
  return null;
}

/// "+91 98•••• 4521": first two and last four digits only.
String maskIndianMobile(String mobile) {
  final digits = normaliseMobile(mobile);
  if (digits.length != 10) return '+91 ••••••••••';
  return '+91 ${digits.substring(0, 2)}•••• ${digits.substring(6)}';
}
