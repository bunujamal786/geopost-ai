import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'registration_repository.dart';

/// Local FastAPI backend (same base URL as the existing address search).
String get backendBaseUrl =>
    Platform.isAndroid ? 'http://10.0.2.2:8000' : 'http://127.0.0.1:8000';

/// Forward search through the existing backend endpoint
/// `/api/v1/geocoding/search` (response: `results` with `formatted`, `lat`,
/// `lon`). Callers search on submit or after a 600 ms pause, never per key.
class BackendAddressSearch implements AddressSearch {
  BackendAddressSearch({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  @override
  Future<List<PlaceResult>> search(String query) async {
    final uri = Uri.parse('$backendBaseUrl/api/v1/geocoding/search')
        .replace(queryParameters: {'q': query, 'limit': '5'});
    final response = await _client.get(uri).timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) {
      throw Exception('Search failed (HTTP ${response.statusCode}).');
    }
    final body = jsonDecode(response.body);
    final results = body is Map ? body['results'] : null;
    if (results is! List) return const [];
    return [
      for (final r in results)
        if (r is Map && r['lat'] is num && r['lon'] is num)
          PlaceResult(
            label: (r['formatted'] ?? '').toString(),
            point: LatLng((r['lat'] as num).toDouble(), (r['lon'] as num).toDouble()),
          ),
    ];
  }
}

/// Reverse lookup through `/api/v1/geocoding/reverse` (expected response:
/// `road`, `area`, `postcode`). That backend endpoint is NOT implemented yet
/// (API work is pending), so today this returns empty fields and the resident
/// types the address. It never throws.
class BackendReverseGeocoder implements ReverseGeocoder {
  BackendReverseGeocoder({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  @override
  Future<PlaceAddress> lookup(LatLng point) async {
    try {
      final uri = Uri.parse('$backendBaseUrl/api/v1/geocoding/reverse').replace(
        queryParameters: {
          'lat': point.latitude.toStringAsFixed(6),
          'lon': point.longitude.toStringAsFixed(6),
        },
      );
      final response = await _client.get(uri).timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return PlaceAddress.empty;
      final body = jsonDecode(response.body);
      if (body is! Map) return PlaceAddress.empty;
      String field(String key) => (body[key] ?? '').toString().trim();
      return PlaceAddress(
        road: field('road'),
        area: field('area'),
        postcode: field('postcode'),
      );
    } catch (_) {
      return PlaceAddress.empty;
    }
  }
}
