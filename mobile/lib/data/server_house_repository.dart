import 'package:latlong2/latlong.dart';

import '../api/api_client.dart';
import '../api/house_api.dart';
import 'auth_repository.dart';
import 'house_repository.dart';
import 'registration_repository.dart';

/// The resident's house from the real server (A2, backend B3).
///
/// - Memory only: the house (address, pin, note, landmarks) is never written
///   to a file, shared_preferences or a log, and [clear] drops it all on
///   Log out (shared phones). Nothing is cached, so offline shows the A1
///   network text with Try again, never an old copy.
/// - Which house: after sign-in [load] reads `GET /houses`; none -> the
///   register flow; one or more -> the most recently created one (the server
///   lists them oldest first).
/// - Not on the server yet (no fake success): notifications (empty list),
///   share links ([HouseUnavailableException]).
class ServerHouseRepository extends HouseRepository {
  ServerHouseRepository({required this.api});

  final HouseApi api;

  /// Share links are not on the server yet (A2 owner decision).
  static const shareNotOnServer = 'No link was created. Secure sharing is not on the server yet.';

  /// Shown until a house is loaded; never drawn (showsEntrance false).
  static const _noHouse = HouseSummary(
    name: '',
    shortAddress: '',
    fullAddress: '',
    houseId: '',
    qrToken: '',
    reviewedByPilotTeam: false,
    entranceSource: EntranceSource.residentConfirmed,
    entrance: LatLng(0, 0),
    showsEntrance: false,
    householdCount: 1,
    activeLinks: 0,
  );

  ServerHouse? _current;
  HouseLoad _load = HouseLoad.none;
  String? _error;
  int _generation = 0; // a newer load or clear wins over an older answer

  @override
  bool get isDemo => false;

  @override
  HouseLoad get loadState => _load;

  @override
  String? get loadError => _load == HouseLoad.failed ? _error : null;

  /// The loaded house (server id and access), or null.
  ServerHouse? get current => _current;

  @override
  HouseSummary get house => _current?.summary ?? _noHouse;

  @override
  bool get viewerIsOwner => _current?.isOwner ?? false;

  /// Loads the resident's house. Never throws: the result is [loadState].
  Future<void> load() async {
    final generation = ++_generation;
    _load = HouseLoad.loading;
    notifyListeners();
    try {
      final houses = await api.list();
      if (generation != _generation) return;
      if (houses.isEmpty) {
        _set(null, HouseLoad.none);
        return;
      }
      final house = await api.get(houses.last.id);
      if (generation != _generation) return;
      _set(house, HouseLoad.ready);
    } on ApiException catch (e) {
      if (generation != _generation) return;
      if (e.code == 'not_found') {
        _set(null, HouseLoad.none); // removed meanwhile: register again
      } else {
        _error = e.isNetwork ? AuthCopy.network : AuthCopy.somethingWrong;
        _set(null, HouseLoad.failed);
      }
    }
  }

  @override
  Future<void> reload() => load();

  /// Log out: forget everything about the house.
  void clear() {
    _generation++;
    _error = null;
    _set(null, HouseLoad.none);
  }

  /// A fresh server answer (register, edit, landmarks, choices).
  void setHouse(ServerHouse house) => _set(house, HouseLoad.ready);

  void _set(ServerHouse? house, HouseLoad load) {
    _current = house;
    _load = load;
    notifyListeners();
  }

  @override
  void registerHouse(HouseSummary house) {
    final current = _current;
    if (current != null) _set(current.copyWith(summary: house), HouseLoad.ready);
  }

  @override
  bool get hasEntrancePhoto => _current?.gatePhoto ?? false;

  @override
  List<String> get landmarks => List.unmodifiable(_current?.landmarks ?? const <String>[]);

  /// `PUT /houses/{id}/landmarks`. On failure the old list stays and
  /// [HouseUnavailableException] carries the app's text.
  @override
  Future<void> saveLandmarks(List<String> landmarks) async {
    final current = _current;
    if (current == null) throw const HouseUnavailableException(AuthCopy.somethingWrong);
    try {
      setHouse(await api.setLandmarks(current.id, List.of(landmarks)));
    } on ApiException catch (e) {
      throw HouseUnavailableException(
        e.code == 'invalid_request' ? landmarkText(landmarks) : _text(e),
      );
    }
  }

  /// The server refused the list: the same text the app's [LandmarkRules]
  /// would show.
  static String landmarkText(List<String> landmarks) {
    final seen = <String>[];
    for (final l in landmarks) {
      final error = LandmarkRules.validate(l, seen);
      if (error != null) return error;
      seen.add(l.trim());
    }
    return RegistrationException.checkFields(const ['landmarks']);
  }

  /// `PUT /houses/{id}/choices` (owner only). Throws
  /// [HouseUnavailableException] with the app's text; nothing changes then.
  Future<void> saveChoices({bool? deliveryConsent, bool? callsAllowed}) async {
    final current = _current;
    if (current == null) throw const HouseUnavailableException(AuthCopy.somethingWrong);
    try {
      setHouse(await api.setChoices(current.id, deliveryConsent: deliveryConsent, callsAllowed: callsAllowed));
    } on ApiException catch (e) {
      throw HouseUnavailableException(_text(e));
    }
  }

  static String _text(ApiException e) => switch (e.code) {
    'owner_only' => RegistrationException.ownerOnly,
    'network' => AuthCopy.network,
    'not_signed_in' => AuthCopy.signInAgain,
    _ => AuthCopy.somethingWrong,
  };

  @override
  List<HouseNotification> get notifications => const [];

  @override
  Future<void> markAllNotificationsRead() async {}

  @override
  Future<void> createShareLink(ShareRequest request) async {
    throw const HouseUnavailableException(shareNotOnServer);
  }
}
