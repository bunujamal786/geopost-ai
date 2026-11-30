import 'package:http/http.dart' as http;

import '../api/api_client.dart';
import '../api/house_api.dart';
import '../data/house_repository.dart';
import '../data/server_auth_repository.dart';
import '../data/server_house_repository.dart';
import '../data/server_registration_repository.dart';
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
class ServerRepositories {
  ServerRepositories(this.session, {required Uri baseUri, http.Client? client})
    : api = ApiClient(baseUri: baseUri, client: client) {
    houses = ServerHouseRepository(api: HouseApi(api));
    registration = ServerRegistrationRepository(api: HouseApi(api), houses: houses, session: session);
    auth = ServerAuthRepository(
      api: api,
      onSignedIn: session.setUserName,
      afterSignIn: _afterSignIn,
    );
    houses.addListener(_followHouse);
    session.onSignOut = signOut;
  }

  final AppSession session;
  final ApiClient api;
  late final ServerAuthRepository auth;
  late final ServerHouseRepository houses;
  late final ServerRegistrationRepository registration;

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
        if (!session.registered) session.markRegistered();
      case HouseLoad.none:
        session.markNotRegistered();
      case HouseLoad.loading || HouseLoad.failed:
        break;
    }
  }

  /// Log out (set as [AppSession.onSignOut]).
  Future<void> signOut() async {
    houses.clear();
    registration.reset(); // the draft address and pin, too
    await auth.signOut();
  }
}
