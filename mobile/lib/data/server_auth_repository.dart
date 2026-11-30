import '../api/api_client.dart';
import 'auth_repository.dart';

/// Sign-in on the real server (A1, backend B2 `/api/v1/auth`).
///
/// - Mobile numbers: the app's 10 digits become `+91…` in the JSON body only
///   (never in a URL, a log or an error text).
/// - The pending number, the OTP ticket and the session token live in memory
///   only. A ticket is sent at most once, then dropped; it is also dropped
///   after 10 minutes (the server's limit), on a new code request, on sign-in
///   and on sign-out.
/// - Errors become the app's own texts ([AuthCopy]); no server text is shown.
/// - Role check: the delivery-partner sign-in accepts only a partner account,
///   the resident sign-in only a resident. Otherwise the new session is ended
///   again and the normal failed text is shown (never which part was wrong).
class ServerAuthRepository implements AuthRepository {
  ServerAuthRepository({
    required this._api,
    this.onSignedIn,
    this.afterSignIn,
    this.onPhoneLast4,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  static const ticketLife = Duration(minutes: 10);
  static const residentRole = 'resident';
  static const partnerRole = 'delivery_partner';

  final ApiClient _api;
  final DateTime Function() _clock;

  /// Called after every sign-in with the account's name from `GET /me`.
  final void Function(String displayName)? onSignedIn;

  /// Awaited at the end of every sign-in with the role (A2: a resident's
  /// house is loaded before the app moves on). Must not throw.
  final Future<void> Function(String role)? afterSignIn;

  /// Called after every sign-in with the account's last 4 digits from
  /// `GET /me` (A2: Settings shows "+91 •••••• 1234"; never the full number).
  final void Function(String last4)? onPhoneLast4;

  String? _pendingMobile; // 10 digits, only until the code is checked
  AuthPurpose _purpose = AuthPurpose.login;
  bool _partner = false;
  String? _ticket;
  DateTime? _ticketAt;
  String? _role;

  @override
  bool get isDemo => false;

  bool get isSignedIn => _api.token.isSet;

  /// 'resident' or 'delivery_partner' while signed in.
  String? get role => _api.token.isSet ? _role : null;

  /// True while an unused ticket is held (tests).
  bool get hasTicket => _validTicket() != null;

  @override
  String? get pendingMaskedMobile =>
      _pendingMobile == null ? null : maskIndianMobile(_pendingMobile!);

  static String _e164(String mobile) => '+91${normaliseMobile(mobile)}';

  // --- password log-in ---------------------------------------------------------

  @override
  Future<void> signInWithPassword({
    required String mobile,
    required String password,
    bool partner = false,
  }) async {
    _dropFlow();
    if (validateIndianMobile(mobile) != null || password.isEmpty) {
      throw const AuthException(AuthCopy.wrongLogin);
    }
    final Map<String, dynamic> body;
    try {
      body = await _api.post('/auth/login', {'phone': _e164(mobile), 'password': password});
    } on ApiException catch (e) {
      throw AuthException(e.status == 401 ? AuthCopy.wrongLogin : messageFor(e));
    }
    await _startSession(body, partner: partner, failText: AuthCopy.wrongLogin);
  }

  // --- one-time codes ----------------------------------------------------------

  @override
  Future<void> requestOtp(
    String mobile, {
    AuthPurpose purpose = AuthPurpose.login,
    bool partner = false,
  }) async {
    final invalid = validateIndianMobile(mobile);
    if (invalid != null) throw AuthException(invalid);
    _dropFlow();
    await _sendCode(normaliseMobile(mobile), purpose);
    _pendingMobile = normaliseMobile(mobile);
    _purpose = purpose;
    _partner = partner || purpose == AuthPurpose.setup;
  }

  @override
  Future<void> resendOtp() async {
    final mobile = _pendingMobile;
    if (mobile == null) throw const AuthException(AuthCopy.wrongCode);
    await _sendCode(mobile, _purpose);
  }

  Future<void> _sendCode(String mobile, AuthPurpose purpose) async {
    try {
      await _api.post('/auth/otp/request', {'phone': _e164(mobile), 'purpose': purpose.name});
    } on ApiException catch (e) {
      throw AuthException(messageFor(e));
    }
  }

  @override
  Future<void> verifyOtp(String code) async {
    if (!RegExp(r'^\d{6}$').hasMatch(code)) throw const AuthException(AuthCopy.enterCode);
    final mobile = _pendingMobile;
    if (mobile == null) throw const AuthException(AuthCopy.wrongCode);
    final Map<String, dynamic> body;
    try {
      body = await _api.post('/auth/otp/verify', {
        'phone': _e164(mobile),
        'purpose': _purpose.name,
        'code': code,
      });
    } on ApiException catch (e) {
      throw AuthException(messageFor(e));
    }
    _pendingMobile = null;
    if (_purpose == AuthPurpose.login) {
      await _startSession(body, partner: _partner, failText: AuthCopy.wrongCode);
      return;
    }
    final ticket = body['ticket'];
    if (ticket is! String || ticket.isEmpty) throw const AuthException(AuthCopy.somethingWrong);
    _ticket = ticket;
    _ticketAt = _clock();
  }

  // --- password steps after a code ------------------------------------------------

  @override
  Future<void> createAccount({required String name, required String password}) async {
    if (name.trim().isEmpty) throw const AuthException(AuthCopy.enterName);
    if (!PasswordRules.ok(password)) throw const AuthException(AuthCopy.weakPassword);
    final ticket = _takeTicket(AuthPurpose.signup);
    final body = await _call('/auth/signup', {'ticket': ticket, 'name': name.trim(), 'password': password});
    await _startSession(body, partner: false, failText: AuthCopy.wrongCode);
  }

  @override
  Future<void> setNewPassword(String password) async {
    if (!PasswordRules.ok(password)) throw const AuthException(AuthCopy.weakPassword);
    final setup = _purpose == AuthPurpose.setup;
    final ticket = _takeTicket(setup ? AuthPurpose.setup : AuthPurpose.reset);
    final body = setup
        ? await _call('/auth/partner/setup', {'ticket': ticket, 'password': password})
        : await _call('/auth/password/reset', {'ticket': ticket, 'new_password': password});
    await _startSession(body, partner: _partner, failText: AuthCopy.wrongCode);
  }

  /// The held ticket for [purpose], removed so it is never sent twice.
  String _takeTicket(AuthPurpose purpose) {
    final ticket = _purpose == purpose ? _validTicket() : null;
    _ticket = null;
    _ticketAt = null;
    if (ticket == null) throw const AuthException(AuthCopy.wrongCode);
    return ticket;
  }

  String? _validTicket() {
    final at = _ticketAt;
    if (_ticket == null || at == null) return null;
    if (_clock().difference(at) >= ticketLife) {
      _ticket = null;
      _ticketAt = null;
      return null;
    }
    return _ticket;
  }

  // --- signed in ---------------------------------------------------------------

  @override
  Future<void> changePassword({required String current, required String newPassword}) async {
    if (current.isEmpty) throw const AuthException(AuthCopy.wrongCurrent);
    if (!PasswordRules.ok(newPassword)) throw const AuthException(AuthCopy.weakPassword);
    await _call('/auth/password/change', {'current_password': current, 'new_password': newPassword});
  }

  @override
  Future<void> signOut() async {
    _dropFlow();
    if (_api.token.isSet) {
      try {
        await _api.post('/auth/logout');
      } on ApiException {
        // Offline or already ended: the token is dropped here anyway.
      }
    }
    _api.token.clear();
    _role = null;
  }

  // --- helpers -----------------------------------------------------------------

  Future<Map<String, dynamic>> _call(String path, Map<String, Object?> body) async {
    try {
      return await _api.post(path, body);
    } on ApiException catch (e) {
      throw AuthException(messageFor(e));
    }
  }

  /// Keeps the token only if the account has the right role for this sign-in.
  Future<void> _startSession(
    Map<String, dynamic> body, {
    required bool partner,
    required String failText,
  }) async {
    final token = body['token'];
    final role = body['role'];
    if (token is! String || token.isEmpty || role is! String) {
      throw const AuthException(AuthCopy.somethingWrong);
    }
    _dropFlow();
    _api.token.set(token);
    if (role != (partner ? partnerRole : residentRole)) {
      await signOut(); // ends that session on the server too
      throw AuthException(failText);
    }
    _role = role;
    try {
      final me = await _api.get('/me');
      final name = me['display_name'];
      if (me['role'] == role && name is String && name.trim().isNotEmpty) {
        onSignedIn?.call(name.trim());
      }
      final last4 = me['phone_last4'];
      if (me['role'] == role && last4 is String) onPhoneLast4?.call(last4);
    } on ApiException {
      // Signed in; the name stays as it was. A 401 already cleared the token.
      if (!_api.token.isSet) throw const AuthException(AuthCopy.signInAgain);
    }
    await afterSignIn?.call(role);
  }

  void _dropFlow() {
    _pendingMobile = null;
    _ticket = null;
    _ticketAt = null;
  }

  /// The app's text for a server answer. Never the server's own text.
  static String messageFor(ApiException e) => switch (e.code) {
    'network' => AuthCopy.network,
    'wrong_mobile_or_password' => AuthCopy.wrongLogin,
    'wrong_or_expired_code' || 'invalid_or_expired_ticket' => AuthCopy.wrongCode,
    'too_many_tries' => AuthCopy.tooManyTries(e.retryAfter),
    'weak_password' => AuthCopy.weakPassword,
    'account_exists' => AuthCopy.accountExists,
    'wrong_current_password' => AuthCopy.wrongCurrent,
    'invalid_mobile' => 'Enter a valid 10-digit Indian mobile number.',
    'invalid_name' => AuthCopy.enterName,
    'sms_not_set_up' => AuthCopy.smsNotSetUp,
    'not_signed_in' => AuthCopy.signInAgain,
    _ => AuthCopy.somethingWrong,
  };
}
