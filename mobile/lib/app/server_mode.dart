import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../api/api_client.dart';
import '../api/house_api.dart';
import '../data/house_repository.dart';
import '../data/server_auth_repository.dart';
import '../data/server_house_repository.dart';
import '../data/server_household_repository.dart';
import '../data/server_registration_repository.dart';
import '../photos/photo_capture.dart';
import 'server_photos.dart';
import 'session.dart';

/// Everything that talks to the server in server mode (`API_BASE_URL` set).
/// One [ApiClient], so all repositories share the one in-memory token.
///
/// - After a resident signs in, the house is loaded before the app moves on:
///   a house -> registered (Home); none -> the register flow; server not
///   reachable -> Home, which shows the network text with Try again.
/// - The session's registered flag follows the server afterwards (Try again
///   that finds no house opens the register flow).
/// - Log out first drops every house value from memory, then ends the
///   session on the server.
/// - The two choices (A2 item 5): when the house loads, the app takes
///   delivery consent and Allow calls from the server (so a resident who
///   already consented is not asked again). Any later change on the phone
///   (Settings switches, agreeing on Consent) is sent with
///   `PUT /houses/{id}/choices`; if that fails the old value comes back and
///   [choiceError] holds the text to show (no silent mismatch).
class ServerRepositories {
  ServerRepositories(this.session, {required Uri baseUri, http.Client? client})
    : api = ApiClient(baseUri: baseUri, client: client) {
    houses = ServerHouseRepository(api: HouseApi(api));
    household = ServerHouseholdRepository(api: api);
    registration = ServerRegistrationRepository(api: HouseApi(api), houses: houses, session: session);
    auth = ServerAuthRepository(
      api: api,
      onSignedIn: session.setUserName,
      onPhoneLast4: session.setPhoneLast4,
      afterSignIn: _afterSignIn,
    );
    photoSync = ServerPhotoSync(houses: houses, photos: photos);
    houses.addListener(_followHouse);
    session.addListener(_followChoices);
    session.onSignOut = signOut;
  }

  final AppSession session;
  final ApiClient api;
  late final ServerAuthRepository auth;
  late final ServerHouseRepository houses;
  late final ServerRegistrationRepository registration;
  late final ServerHouseholdRepository household;

  /// Gate and house photos, memory only, kept in step with the server.
  final photos = SessionPhotos();
  late final ServerPhotoSync photoSync;
  String? _householdFor; // the house whose members are loaded

  /// A failed choice save (Settings shows it once, then clears it).
  final choiceError = ValueNotifier<String?>(null);

  /// The choices as last agreed with the server (null: no house loaded).
  ({bool consent, bool calls})? _known;
  bool _applying = false; // the app itself is setting the session values
  bool _saving = false;

  Future<void> _afterSignIn(String role) async {
    if (role != ServerAuthRepository.residentRole) return;
    await houses.load();
    // Not reachable: open Home with Try again, never the register flow (the
    // resident may already have a house).
    if (houses.loadState == HouseLoad.failed) session.markRegistered();
  }

  void _followHouse() {
    switch (houses.loadState) {
      case HouseLoad.ready:
        _takeChoices();
        _followHousehold();
        if (!session.registered) session.markRegistered();
      case HouseLoad.none:
        _known = null;
        _householdFor = null;
        household.clear();
        session.markNotRegistered();
      case HouseLoad.loading:
        _householdFor = null; // a full (re)load reads the members again
      case HouseLoad.failed:
        break;
    }
  }

  /// Members + activity for the loaded house; any later house change
  /// (edit, landmarks, choices, photos) adds activity, so it is read again.
  void _followHousehold() {
    final house = houses.current!;
    if (house.id != _householdFor) {
      _householdFor = house.id;
      household.load(house.id, owner: house.isOwner);
    } else if (house.isOwner) {
      household.refreshActivity();
    }
  }

  /// The server's choices (owner view) become the phone's. A member gets
  /// none from the server: the phone's values are kept as they are.
  void _takeChoices() {
    final house = houses.current!;
    final consent = house.deliveryConsent;
    final calls = house.callsAllowed;
    if (consent == null || calls == null) {
      _known ??= (consent: session.consentGiven, calls: session.callsAllowed);
      return;
    }
    _known = (consent: consent, calls: calls);
    _apply(_known!);
  }

  void _apply(({bool consent, bool calls}) values) {
    _applying = true;
    try {
      if (values.consent != session.consentGiven) {
        values.consent ? session.giveConsent() : session.withdrawConsent();
      }
      session.setCallsAllowed(values.calls);
    } finally {
      _applying = false;
    }
  }

  void _followChoices() {
    if (_applying || _saving) return;
    final known = _known;
    if (known == null || houses.loadState != HouseLoad.ready) return;
    final consent = session.consentGiven;
    final calls = session.callsAllowed;
    if (consent == known.consent && calls == known.calls) return;
    _saveChoices(known, consent: consent, calls: calls);
  }

  Future<void> _saveChoices(({bool consent, bool calls}) old, {required bool consent, required bool calls}) async {
    _saving = true;
    try {
      await houses.saveChoices(
        deliveryConsent: consent == old.consent ? null : consent,
        callsAllowed: calls == old.calls ? null : calls,
      );
      if (_known == null) return; // logged out meanwhile
      _known = (consent: consent, calls: calls);
    } on HouseUnavailableException catch (e) {
      if (_known == null) return;
      _apply(old); // the screen shows the old value again
      choiceError.value = e.message;
    } finally {
      _saving = false;
    }
    _followChoices(); // a change made while saving
  }

  /// Log out (set as [AppSession.onSignOut]).
  Future<void> signOut() async {
    houses.clear();
    photoSync.clear();
    household.clear();
    registration.reset(); // the draft address and pin, too
    await auth.signOut();
  }
}
