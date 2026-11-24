/// Sign-in boundary for the citizen app. The demo implementation lives in
/// demo_data.dart; a real API client replaces it in Stage 6 (authentication).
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
  Future<void> signInWithPassword({required String mobile, required String password});

  /// Requests a one-time code for [mobile] (10 digits, no country code).
  Future<void> requestOtp(String mobile);

  /// Verifies a 6-digit code for the pending number.
  Future<void> verifyOtp(String code);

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

abstract final class AuthCopy {
  static const wrongLogin = 'Wrong mobile number or password.';
  static const enterPassword = 'Enter your password.';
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
