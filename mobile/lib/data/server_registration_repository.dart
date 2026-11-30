import '../api/api_client.dart';
import '../api/house_api.dart';
import '../app/session.dart';
import '../location/location_capture.dart';
import 'auth_repository.dart';
import 'house_repository.dart';
import 'registration_repository.dart';
import 'server_house_repository.dart';

/// Registration and the owner's house edit on the real server (A2, B3).
///
/// - The three location values stay separate in the JSON: `entrance` is the
///   pin the resident placed (no `entrance_source` sent, so the server keeps
///   "resident_confirmed"; a hand-placed pin is never a GPS fix);
///   `inside_reading` and `entrance_reading` are the phone's GPS readings,
///   sent only when the app has them (all four values or none). They are
///   never shown: the server never returns them.
/// - The draft lives in memory only and is dropped after saving, on reset
///   and on Log out.
/// - Errors become [RegistrationException] with the app's own text; a
///   refused field is named, its value never repeated.
class ServerRegistrationRepository extends RegistrationRepository {
  ServerRegistrationRepository({
    required this.api,
    required this.houses,
    required this.session,
  });

  final HouseApi api;
  final ServerHouseRepository houses;

  /// Delivery consent (Consent screen) and the calls choice (About your
  /// house) are sent with a new house.
  final AppSession session;

  /// The server's limit for one reading (B3 rules).
  static const maxAccuracyMeters = 1000.0;

  RegistrationDraft _draft = RegistrationDraft();

  @override
  bool get isDemo => false;

  @override
  RegistrationDraft get draft => _draft;

  @override
  void update(void Function(RegistrationDraft draft) change) {
    change(_draft);
    notifyListeners();
  }

  @override
  void reset() {
    _draft = RegistrationDraft();
    notifyListeners();
  }

  @override
  void startHouseEdit(HouseSummary house) {
    _draft = RegistrationDraft()
      ..confirmedEntrance = house.entrance
      ..houseName = house.name
      ..road = house.road
      ..area = house.area
      ..pinCode = house.pinCode;
    notifyListeners();
  }

  @override
  Future<HouseSummary> submit() async {
    final d = _draft;
    if (!d.hasEntrance || !d.hasDetails) {
      throw StateError('Entrance pin and house name are required.');
    }
    final landmark = d.landmark.trim();
    final body = <String, Object?>{
      ..._details(d),
      'entrance': _point(d.confirmedEntrance!.latitude, d.confirmedEntrance!.longitude),
      'inside_reading': ?reading(d.insideReading),
      'entrance_reading': ?reading(d.entranceReading),
      'landmarks': [if (landmark.isNotEmpty) landmark],
      'delivery_consent': session.consentGiven,
      'calls_allowed': session.callsAllowed,
    };
    final house = await _send(() => api.register(body));
    houses.setHouse(house);
    _draft = RegistrationDraft();
    notifyListeners();
    return house.summary;
  }

  @override
  Future<HouseSummary> saveHouseEdit() async {
    final d = _draft;
    final current = houses.current;
    if (!d.hasEntrance || !d.hasDetails) {
      throw StateError('Entrance pin and house name are required.');
    }
    if (current == null) throw const RegistrationException(AuthCopy.somethingWrong);
    final moved = d.confirmedEntrance != current.summary.entrance;
    final body = <String, Object?>{
      ..._details(d),
      // Only a moved pin is sent; the readings stay as they are.
      if (moved) 'entrance': _point(d.confirmedEntrance!.latitude, d.confirmedEntrance!.longitude),
    };
    try {
      final house = await _send(() => api.edit(current.id, body));
      houses.setHouse(house);
      return house.summary;
    } finally {
      _draft = RegistrationDraft();
      notifyListeners();
    }
  }

  static Map<String, Object?> _details(RegistrationDraft d) => {
    'house_name': d.houseName.trim(),
    'road': d.road.trim(),
    'area': d.area.trim(),
    'pin_code': d.pinCode.trim(),
  };

  static Map<String, double> _point(double lat, double lon) => {'lat': lat, 'lon': lon};

  /// A GPS reading as the server takes it (all four values), or null when
  /// the app has none or it is too rough for the server's rule.
  static Map<String, Object>? reading(LocationReading? r) {
    if (r == null || r.accuracyMeters.isNaN || r.accuracyMeters < 0 || r.accuracyMeters > maxAccuracyMeters) {
      return null;
    }
    return {
      'lat': r.latitude,
      'lon': r.longitude,
      'accuracy_m': r.accuracyMeters,
      'captured_at': r.capturedAt.toUtc().toIso8601String(),
    };
  }

  static Future<ServerHouse> _send(Future<ServerHouse> Function() call) async {
    try {
      return await call();
    } on ApiException catch (e) {
      throw RegistrationException.from(e);
    }
  }
}
