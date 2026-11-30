import 'dart:ui' show Locale, PlatformDispatcher;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'session_store.dart';

enum AppLanguage { english, malayalam }

/// Pre-selects the phone's language on first launch (FLOW.md): Malayalam if
/// the device locale is Malayalam, otherwise English.
AppLanguage languageForLocale(Locale locale) =>
    locale.languageCode == 'ml' ? AppLanguage.malayalam : AppLanguage.english;

AppLanguage deviceLanguage() =>
    languageForLocale(PlatformDispatcher.instance.locale);

/// In-memory app session (demo; no backend). Drives the FLOW.md order:
/// Welcome -> Login/Otp -> Consent -> HomeNew (not registered, no tabs)
/// -> registration -> tabs (registered).
class AppSession extends ChangeNotifier {
  AppSession({
    this._consentGiven = false,
    this._registered = false,
    this._language = AppLanguage.english,
    this._deliveryMode = false,
    this._callsAllowed = false,
    this.store,
    this._userName = 'Rashid Ali',
    this._maskedMobile = '+91 98•••• 4521',
  });

  /// A session that has already consented and registered (tests, demos of
  /// the registered tabs).
  factory AppSession.registeredDemo() =>
      AppSession(consentGiven: true, registered: true);

  bool _consentGiven;
  bool _registered;
  AppLanguage _language;
  bool _deliveryMode;
  bool _callsAllowed;
  String _userName;

  /// The signed-in person's name (Settings > Profile details; demo: kept in
  /// memory). Shown on Home and Settings.
  String get userName => _userName;
  String get userFirstName => _userName.split(RegExp(r'\s+')).first;
  String get userInitials => _userName
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty)
      .take(2)
      .map((p) => p[0].toUpperCase())
      .join();

  /// Only the masked mobile is ever held ("+91 98•••• 4521"). Not editable
  /// by the person; server mode (A2) sets it from `GET /me` (last 4 only).
  String get maskedMobile => _maskedMobile;
  String _maskedMobile;

  /// Server mode: "+91 •••••• 3210" from the account's last 4 digits.
  void setPhoneLast4(String last4) {
    if (!RegExp(r'^\d{4}$').hasMatch(last4)) return;
    final masked = '+91 •••••• $last4';
    if (masked == _maskedMobile) return;
    _maskedMobile = masked;
    notifyListeners();
  }

  void setUserName(String name) {
    final n = name.trim();
    if (n.isEmpty || n == _userName) return;
    _userName = n;
    notifyListeners();
  }

  /// Persists delivery-partner mode across app starts (null in most tests).
  final SessionStore? store;

  /// Signed in as a delivery partner: the app opens DeliveryList until
  /// "Log out" (remembered on this phone via [store]).
  bool get deliveryMode => _deliveryMode;

  void startDeliveryPartner() {
    _deliveryMode = true;
    store?.saveDeliveryMode(true);
    notifyListeners();
    routeRefresh.value++;
  }

  /// Fires only when routing-relevant state changes (registered / signed
  /// out). The router listens to this, not to the whole session, so a
  /// language change does not re-run redirects mid-navigation.
  final ValueNotifier<int> routeRefresh = ValueNotifier(0);

  /// The single consent (Consent screen): store the house location and let
  /// an assigned delivery partner see the entrance and open directions.
  /// Withdrawable later in Settings > Privacy.
  bool get consentGiven => _consentGiven;

  /// True once a House ID has been issued.
  bool get registered => _registered;

  AppLanguage get language => _language;

  /// r7: "Delivery partners may call me about a parcel. My number stays
  /// hidden." Off until the resident ticks it (About your house) or turns
  /// on Settings > Delivery partner access > Allow calls; withdrawable any
  /// time. Calls go through a masked-calling service (server, later).
  bool get callsAllowed => _callsAllowed;

  void setCallsAllowed(bool allowed) {
    if (allowed == _callsAllowed) return;
    _callsAllowed = allowed;
    notifyListeners();
  }

  void giveConsent() {
    _consentGiven = true;
    notifyListeners();
  }

  void withdrawConsent() {
    _consentGiven = false;
    notifyListeners();
  }

  void markRegistered() {
    _registered = true;
    notifyListeners();
    routeRefresh.value++;
  }

  /// Server mode (A2): the server says this account has no house (any
  /// more), so the register flow opens.
  void markNotRegistered() {
    if (!_registered) return;
    _registered = false;
    notifyListeners();
    routeRefresh.value++;
  }

  void setLanguage(AppLanguage language) {
    if (language == _language) return;
    _language = language;
    notifyListeners();
  }

  /// Server mode (A1): also ends the session on the server. Set by the router.
  Future<void> Function()? onSignOut;

  void signOut() {
    final serverSignOut = onSignOut;
    if (serverSignOut != null) unawaited(serverSignOut());
    _consentGiven = false;
    _callsAllowed = false;
    _registered = false;
    if (_deliveryMode) {
      _deliveryMode = false;
      store?.saveDeliveryMode(false);
    }
    notifyListeners();
    routeRefresh.value++;
  }

  @override
  void dispose() {
    routeRefresh.dispose();
    super.dispose();
  }
}
