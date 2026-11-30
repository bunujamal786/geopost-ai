import 'dart:typed_data';

import 'package:latlong2/latlong.dart';

import '../data/house_repository.dart';
import 'api_client.dart';

/// What the signed-in resident may see of a house (server `my_access`).
enum HouseAccess {
  owner,
  idAndEntrance,
  idOnly;

  static HouseAccess? parse(Object? value) => switch (value) {
    'owner' => HouseAccess.owner,
    'id_and_entrance' => HouseAccess.idAndEntrance,
    'id_only' => HouseAccess.idOnly,
    _ => null,
  };
}

/// One item of `GET /houses` (no points in the list).
class HouseListItem {
  const HouseListItem({required this.id, required this.houseCode, required this.access});

  /// The server's id (a UUID): used only in API paths, never shown.
  final String id;
  final String houseCode;
  final HouseAccess access;
}

/// One house as the server returned it (`GET /houses/{id}`, also the answer
/// of register, edit, landmarks and choices). Memory only: never written to
/// a file, shared_preferences or a log.
class ServerHouse {
  const ServerHouse({
    required this.id,
    required this.access,
    required this.summary,
    this.landmarks = const [],
    this.gatePhoto = false,
    this.housePhoto = false,
    this.deliveryConsent,
    this.callsAllowed,
  });

  final String id;
  final HouseAccess access;
  final HouseSummary summary;
  final List<String> landmarks;
  final bool gatePhoto;
  final bool housePhoto;

  /// Owner view only (null for members).
  final bool? deliveryConsent;
  final bool? callsAllowed;

  bool get isOwner => access == HouseAccess.owner;

  ServerHouse copyWith({
    HouseSummary? summary,
    List<String>? landmarks,
    bool? gatePhoto,
    bool? housePhoto,
    bool? callsAllowed,
  }) => ServerHouse(
    id: id,
    access: access,
    summary: summary ?? this.summary,
    landmarks: landmarks ?? this.landmarks,
    gatePhoto: gatePhoto ?? this.gatePhoto,
    housePhoto: housePhoto ?? this.housePhoto,
    deliveryConsent: deliveryConsent,
    callsAllowed: callsAllowed ?? this.callsAllowed,
  );

  /// Maps the server's JSON. Throws `ApiException('bad_response')` when a
  /// needed field is missing (nothing of the body is kept in the error).
  factory ServerHouse.fromJson(Map<String, dynamic> json, {int householdCount = 1}) {
    final id = json['id'];
    final code = json['house_code'];
    final name = json['house_name'];
    final access = HouseAccess.parse(json['my_access']);
    final address = json['address'];
    if (id is! String || code is! String || name is! String || access == null || address is! Map) {
      throw const ApiException('bad_response');
    }
    final road = _text(address['road']);
    final area = _text(address['area']);
    final pin = _text(address['pin']);
    final line = addressLine(road, area, pin);

    final entrance = json['entrance'];
    LatLng? point;
    if (entrance is Map && entrance['lat'] is num && entrance['lon'] is num) {
      point = LatLng((entrance['lat'] as num).toDouble(), (entrance['lon'] as num).toDouble());
    }
    final photos = json['photos'];
    return ServerHouse(
      id: id,
      access: access,
      summary: HouseSummary(
        name: name,
        shortAddress: line,
        fullAddress: line,
        houseId: code,
        // Owner view only; members never get the QR token.
        qrToken: _text(json['qr_token']),
        reviewedByPilotTeam: json['verification_status'] == 'verified',
        entranceSource: json['entrance_source'] == 'gps_reading'
            ? EntranceSource.gpsReading
            : EntranceSource.residentConfirmed,
        // id_only: no entrance from the server; the placeholder is never
        // drawn (showsEntrance is false).
        entrance: point ?? const LatLng(0, 0),
        showsEntrance: point != null,
        householdCount: householdCount,
        activeLinks: 0, // share links are not on the server yet
        road: road,
        area: area,
        pinCode: pin,
      ),
      landmarks: [
        if (json['landmarks'] is List)
          for (final l in json['landmarks'] as List)
            if (l is String) l,
      ],
      gatePhoto: photos is Map && photos['gate'] == true,
      housePhoto: photos is Map && photos['house'] == true,
      deliveryConsent: json['delivery_consent'] is bool ? json['delivery_consent'] as bool : null,
      callsAllowed: json['calls_allowed'] is bool ? json['calls_allowed'] as bool : null,
    );
  }

  static String _text(Object? v) => v is String ? v.trim() : '';
}

/// "Road, Area 676121", built the same way as the demo registration.
String addressLine(String road, String area, String pin) {
  final parts = [road, area].where((p) => p.isNotEmpty).join(', ');
  if (parts.isEmpty) return pin.isEmpty ? 'Address not added' : pin;
  return pin.isEmpty ? parts : '$parts $pin';
}

/// The resident's house calls (backend B3). Paths only; ids never logged.
class HouseApi {
  const HouseApi(this.api);

  final ApiClient api;

  Future<List<HouseListItem>> list() async {
    final body = await api.get('/houses');
    final items = body['houses'];
    if (items is! List) throw const ApiException('bad_response');
    return [
      for (final item in items)
        if (item is Map &&
            item['id'] is String &&
            item['house_code'] is String &&
            HouseAccess.parse(item['my_access']) != null)
          HouseListItem(
            id: item['id'] as String,
            houseCode: item['house_code'] as String,
            access: HouseAccess.parse(item['my_access'])!,
          ),
    ];
  }

  Future<ServerHouse> get(String id) async => ServerHouse.fromJson(await api.get(_path(id)));

  /// `POST /houses` (201: the owner view).
  Future<ServerHouse> register(Map<String, Object?> body) async =>
      ServerHouse.fromJson(await api.post('/houses', body));

  /// `PATCH /houses/{id}`: any change -> pending; House ID and QR stay.
  Future<ServerHouse> edit(String id, Map<String, Object?> body) async =>
      ServerHouse.fromJson(await api.send('PATCH', _path(id), body: body));

  /// `PUT /houses/{id}/landmarks` (replaces the list).
  Future<ServerHouse> setLandmarks(String id, List<String> landmarks) async =>
      ServerHouse.fromJson(await api.send('PUT', _path(id, '/landmarks'), body: {'landmarks': landmarks}));

  /// `PUT /houses/{id}/choices`: only the given choices are sent.
  Future<ServerHouse> setChoices(String id, {bool? deliveryConsent, bool? callsAllowed}) async =>
      ServerHouse.fromJson(await api.send('PUT', _path(id, '/choices'), body: {
        'delivery_consent': ?deliveryConsent,
        'calls_allowed': ?callsAllowed,
      }));

  /// `PUT /houses/{id}/photos/{gate|house}`: the raw JPEG or PNG bytes.
  Future<void> uploadPhoto(String id, String kind, Uint8List bytes) =>
      api.sendBytes('PUT', _path(id, '/photos/$kind'), bytes, photoContentType(bytes));

  /// `GET /houses/{id}/photos/{kind}`: the bytes, for memory only.
  Future<Uint8List> downloadPhoto(String id, String kind) => api.getBytes(_path(id, '/photos/$kind'));

  /// `DELETE /houses/{id}/photos/{kind}`.
  Future<void> deletePhoto(String id, String kind) => api.send('DELETE', _path(id, '/photos/$kind'));

  /// PNG by its signature, otherwise JPEG (the app makes only these two;
  /// the server refuses anything else with unsupported_photo).
  static String photoContentType(Uint8List bytes) =>
      bytes.length >= 4 && bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47
          ? 'image/png'
          : 'image/jpeg';

  static String _path(String id, [String rest = '']) => '/houses/${Uri.encodeComponent(id)}$rest';
}
