// =====================================================================
// DEMO DATA — NOT REAL.
//
// Every piece of placeholder data the UI shows before the backend exists
// (Stage 5+) belongs in this file, so it is easy to find and remove.
// Nothing here is sent anywhere, stored on disk or logged.
// =====================================================================

import 'auth_repository.dart';

/// Demo sign-in. Accepts any valid-format mobile number, any non-empty
/// password and any 6-digit code. No account is checked and no SMS is sent.
/// State is in memory only and is lost when the app closes.
class DemoAuthRepository implements AuthRepository {
  String? _pendingMobile;
  bool _signedIn = false;

  bool get isSignedIn => _signedIn;

  @override
  bool get isDemo => true;

  @override
  String? get pendingMaskedMobile =>
      _pendingMobile == null ? null : maskIndianMobile(_pendingMobile!);

  @override
  Future<void> signInWithPassword({
    required String mobile,
    required String password,
  }) async {
    _checkMobile(mobile);
    if (password.isEmpty) throw const AuthException('Enter your password.');
    _signedIn = true;
  }

  @override
  Future<void> requestOtp(String mobile) async {
    _checkMobile(mobile);
    _pendingMobile = normaliseMobile(mobile);
  }

  @override
  Future<void> verifyOtp(String code) async {
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      throw const AuthException('Enter all 6 digits of the code.');
    }
    _signedIn = true;
    _pendingMobile = null;
  }

  @override
  Future<void> signOut() async {
    _signedIn = false;
    _pendingMobile = null;
  }

  void _checkMobile(String mobile) {
    final error = validateIndianMobile(mobile);
    if (error != null) throw AuthException(error);
  }
}

/// Wording for the visible demo notices.
abstract final class DemoCopy {
  static const signInNotice =
      'No account is checked and no code is sent. '
      'Any valid mobile number, any password and any 6 digits will work.';
  static const unavailable = 'Not available in the demo.';
}
