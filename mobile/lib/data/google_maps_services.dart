import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'registration_repository.dart';

/// Optional Google Maps Platform setup for the entrance picker (owner
/// decision 2026-11-19: picker only; store resident-confirmed data only).
///
/// The key comes only from the build environment:
///   flutter run --dart-define-from-file=.env   (mobile/.env, git-ignored)
/// with `GOOGLE_MAPS_API_KEY=...`. Android reads the same file in Gradle for
/// the Maps SDK. Without a key the app uses the OSM picker.
///
/// APIs used (enable only these): Maps SDK for Android, Places API (New),
/// Geocoding API.
abstract final class GoogleMapsConfig {
  static const apiKey = String.fromEnvironment('GOOGLE_MAPS_API_KEY');

  /// Optional, for keys restricted to this Android app: the signing
  /// certificate SHA-1 (no colons). Also from .env, never in source.
  static const androidCertSha1 = String.fromEnvironment('GOOGLE_ANDROID_CERT_SHA1');
  static const androidPackage = 'com.geopostai.geopost_ai';
}

enum GoogleFailureKind { network, timeout, denied, quota, badResponse }

/// A Google request failed. Never contains the request URL or the key.
class GoogleApiFailure implements Exception {
  const GoogleApiFailure(this.kind, [this.status = '']);

  final GoogleFailureKind kind;
  final String status;

  /// The key is missing, invalid or not allowed for this API: fall back to OSM.
  bool get keyRejected => kind == GoogleFailureKind.denied;

  @override
  String toString() => 'GoogleApiFailure(${kind.name}${status.isEmpty ? '' : ', $status'})';
}

@immutable
class PlaceSuggestion {
  const PlaceSuggestion({required this.placeId, required this.label});

  final String placeId;
  final String label;
}

/// Places Autocomplete (New) with session tokens, Place Details (location
/// only, to move the camera — never stored), and Geocoding for the address
/// chip. Google data is used only on the Google map (no mixing with OSM).
class GoogleMapsServices {
  GoogleMapsServices({required this.apiKey, http.Client? client, Random? random})
    : _client = client ?? http.Client(),
      _random = random ?? Random.secure();

  final String apiKey;
  final http.Client _client;
  final Random _random;

  /// Pilot-area bias (Mongam), not a hard limit.
  static const _biasCentre = (lat: 11.1477, lng: 76.0447);

  Map<String, String> get _headers => {
    'X-Goog-Api-Key': apiKey,
    'X-Android-Package': GoogleMapsConfig.androidPackage,
    if (GoogleMapsConfig.androidCertSha1.isNotEmpty) 'X-Android-Cert': GoogleMapsConfig.androidCertSha1,
  };

  /// New session token (UUID v4). One per search session: autocomplete
  /// requests until a Place Details call ends the session.
  String newSessionToken() {
    final b = List<int>.generate(16, (_) => _random.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  Future<http.Response> _send(Future<http.Response> Function() request) async {
    try {
      return await request().timeout(const Duration(seconds: 10));
    } on TimeoutException {
      throw const GoogleApiFailure(GoogleFailureKind.timeout);
    } catch (_) {
      // Do not rethrow the original: http exceptions can include the URL.
      throw const GoogleApiFailure(GoogleFailureKind.network);
    }
  }

  dynamic _decode(http.Response r) {
    if (r.statusCode == 403 || r.statusCode == 401) {
      throw GoogleApiFailure(GoogleFailureKind.denied, 'HTTP ${r.statusCode}');
    }
    if (r.statusCode == 429) throw const GoogleApiFailure(GoogleFailureKind.quota, 'HTTP 429');
    if (r.statusCode != 200) {
      throw GoogleApiFailure(GoogleFailureKind.badResponse, 'HTTP ${r.statusCode}');
    }
    try {
      return jsonDecode(utf8.decode(r.bodyBytes));
    } catch (_) {
      throw const GoogleApiFailure(GoogleFailureKind.badResponse, 'not JSON');
    }
  }

  void _log(String what, Object e) {
    if (kDebugMode) debugPrint('GEOPOST Google $what failed: $e');
  }

  /// Places Autocomplete (New).
  Future<List<PlaceSuggestion>> autocomplete(String input, String sessionToken) async {
    try {
      final r = await _send(() => _client.post(
        Uri.https('places.googleapis.com', '/v1/places:autocomplete'),
        headers: {..._headers, 'Content-Type': 'application/json'},
        body: jsonEncode({
          'input': input,
          'sessionToken': sessionToken,
          'includedRegionCodes': ['in'],
          'languageCode': 'en',
          'locationBias': {
            'circle': {
              'center': {'latitude': _biasCentre.lat, 'longitude': _biasCentre.lng},
              'radius': 20000.0,
            },
          },
        }),
      ));
      final body = _decode(r);
      final list = body is Map ? body['suggestions'] : null;
      if (list is! List) return const [];
      return [
        for (final s in list)
          if (s is Map && s['placePrediction'] is Map)
            PlaceSuggestion(
              placeId: '${s['placePrediction']['placeId']}',
              label: '${(s['placePrediction']['text'] as Map?)?['text'] ?? ''}',
            ),
      ];
    } on GoogleApiFailure catch (e) {
      _log('autocomplete', e);
      rethrow;
    }
  }

  /// Place Details (New), location field only, ending the session. The
  /// result only moves the camera; it is never stored.
  Future<LatLng> placeLocation(String placeId, String sessionToken) async {
    try {
      final r = await _send(() => _client.get(
        Uri.https('places.googleapis.com', '/v1/places/$placeId', {'sessionToken': sessionToken}),
        headers: {..._headers, 'X-Goog-FieldMask': 'location'},
      ));
      final body = _decode(r);
      final loc = body is Map ? body['location'] : null;
      final lat = loc is Map ? (loc['latitude'] as num?)?.toDouble() : null;
      final lng = loc is Map ? (loc['longitude'] as num?)?.toDouble() : null;
      if (lat == null || lng == null) throw const GoogleApiFailure(GoogleFailureKind.badResponse, 'no location');
      return LatLng(lat, lng);
    } on GoogleApiFailure catch (e) {
      _log('place details', e);
      rethrow;
    }
  }

  /// Geocoding API reverse lookup for the address chip. Throws only
  /// [GoogleApiFailure] with [GoogleApiFailure.keyRejected]; any other
  /// failure returns empty fields so registration is never blocked.
  Future<PlaceAddress> reverse(LatLng point) async {
    try {
      final r = await _send(() => _client.get(
        Uri.https('maps.googleapis.com', '/maps/api/geocode/json', {
          'latlng': '${point.latitude.toStringAsFixed(6)},${point.longitude.toStringAsFixed(6)}',
          'language': 'en',
          'key': apiKey,
        }),
        headers: {
          'X-Android-Package': GoogleMapsConfig.androidPackage,
          if (GoogleMapsConfig.androidCertSha1.isNotEmpty) 'X-Android-Cert': GoogleMapsConfig.androidCertSha1,
        },
      ));
      final body = _decode(r);
      final status = body is Map ? '${body['status']}' : '';
      if (status == 'REQUEST_DENIED') throw const GoogleApiFailure(GoogleFailureKind.denied, 'REQUEST_DENIED');
      if (status == 'OVER_QUERY_LIMIT') throw const GoogleApiFailure(GoogleFailureKind.quota, 'OVER_QUERY_LIMIT');
      return parseGeocode(body);
    } on GoogleApiFailure catch (e) {
      _log('geocoding', e);
      if (e.keyRejected) rethrow;
      return PlaceAddress.empty;
    }
  }

  /// Road, area and PIN from a Geocoding response; missing parts stay empty.
  static PlaceAddress parseGeocode(dynamic body) {
    if (body is! Map || body['results'] is! List || (body['results'] as List).isEmpty) {
      return PlaceAddress.empty;
    }
    String road = '', area = '', pin = '';
    for (final result in body['results'] as List) {
      final comps = result is Map ? result['address_components'] : null;
      if (comps is! List) continue;
      for (final c in comps) {
        if (c is! Map) continue;
        final types = (c['types'] as List? ?? const []).map((t) => '$t').toList();
        final name = '${c['long_name'] ?? ''}'.trim();
        if (name.isEmpty) continue;
        if (road.isEmpty && types.contains('route') && name != 'Unnamed Road') road = name;
        if (area.isEmpty && (types.contains('sublocality') || types.contains('neighborhood') || types.contains('sublocality_level_1'))) area = name;
        if (pin.isEmpty && types.contains('postal_code') && RegExp(r'^[1-9]\d{5}$').hasMatch(name)) pin = name;
      }
    }
    if (area.isEmpty) {
      for (final result in body['results'] as List) {
        for (final c in (result is Map ? result['address_components'] as List? : null) ?? const []) {
          if (c is Map && (c['types'] as List? ?? const []).contains('locality')) {
            area = '${c['long_name'] ?? ''}'.trim();
            break;
          }
        }
        if (area.isNotEmpty) break;
      }
    }
    return PlaceAddress(road: road, area: area, postcode: pin);
  }
}
