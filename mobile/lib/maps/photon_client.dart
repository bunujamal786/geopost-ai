import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../data/nominatim.dart'
    show NominatimClient, SearchFailure, SearchFailureKind;
import '../data/registration_repository.dart';
import 'osm_tiles.dart';

/// Suggestions while the resident types in the entrance-pin search (r7).
abstract interface class AddressSuggest {
  /// Up to 5 places for [query]. Returns an empty list without any request
  /// for fewer than [PhotonClient.minChars] characters. Returns null when a
  /// newer query replaced this one before it was sent (ignore the reply).
  /// Throws [SearchFailure] when the server cannot be used.
  Future<List<PlaceResult>?> suggest(String query);
}

/// The public Photon server (https://photon.komoot.io, OSM data, built for
/// search-as-you-type). Nominatim's public server forbids search-as-you-type,
/// so typing uses Photon and the keyboard's Search key still uses Nominatim.
///
/// Terms: fair use, may be throttled, no availability guarantee. So this
/// client sends at most 1 request per second, never for fewer than 3
/// characters, keeps an in-memory cache for the session and drops queries
/// that a newer one replaced while waiting. The screen adds a 500 ms typing
/// pause. The public server is for development and the small pilot only;
/// later Photon is self-hosted with the backend.
///
/// Privacy: the typed text goes to Photon over HTTPS; it is never logged
/// (debug logs show only the error type). Coordinates are never shown.
class PhotonClient implements AddressSuggest {
  PhotonClient({
    http.Client? client,
    this.minInterval = const Duration(seconds: 1),
    DateTime Function()? clock,
  }) : _client = client ?? http.Client(),
       _clock = clock ?? DateTime.now;

  static const host = 'photon.komoot.io';
  static const minChars = 3;
  static const limit = 5;

  /// Kerala, India (minLon, minLat, maxLon, maxLat): results outside are
  /// not returned.
  static const bbox = '74.8,8.1,77.5,12.8';

  final http.Client _client;
  final Duration minInterval;
  final DateTime Function() _clock;
  DateTime? _last;
  int _generation = 0;
  final Map<String, List<PlaceResult>> _cache = {};

  @override
  Future<List<PlaceResult>?> suggest(String query) async {
    final q = query.trim();
    if (q.length < minChars) return const [];
    final key = q.toLowerCase();
    final cached = _cache[key];
    if (cached != null) return cached;

    final generation = ++_generation;
    final last = _last;
    if (last != null) {
      final wait = minInterval - _clock().difference(last);
      if (wait > Duration.zero) await Future<void>.delayed(wait);
    }
    // A newer query arrived while waiting: send only the newest.
    if (generation != _generation) return null;
    _last = _clock();

    final centre = OsmTiles.pilotAreaCentre;
    final uri = Uri.https(host, '/api', {
      'q': q,
      'lat': centre.latitude.toStringAsFixed(4),
      'lon': centre.longitude.toStringAsFixed(4),
      'bbox': bbox,
      'limit': '$limit',
      'lang': 'en',
    });
    try {
      final results = parse(await _getJson(uri));
      _cache[key] = results;
      return results;
    } on SearchFailure catch (e) {
      // Never the typed text or coordinates.
      if (kDebugMode) debugPrint('GEOPOST suggestions failed: $e');
      rethrow;
    }
  }

  Future<dynamic> _getJson(Uri uri) async {
    final http.Response response;
    try {
      response = await _client
          .get(
            uri,
            headers: {
              'User-Agent': NominatimClient.userAgent,
              'Accept': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 8));
    } on TimeoutException {
      throw const SearchFailure(SearchFailureKind.timeout);
    } catch (_) {
      throw const SearchFailure(SearchFailureKind.network);
    }
    if (response.statusCode == 429) {
      throw SearchFailure(SearchFailureKind.rateLimited, 429);
    }
    if (response.statusCode == 403) {
      throw SearchFailure(SearchFailureKind.blocked, 403);
    }
    if (response.statusCode != 200) {
      throw SearchFailure(SearchFailureKind.badResponse, response.statusCode);
    }
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      throw SearchFailure(SearchFailureKind.badResponse, response.statusCode);
    }
  }

  /// Places from a Photon GeoJSON reply. Label: name, then street / locality
  /// / city, at most three parts, no duplicates.
  static List<PlaceResult> parse(dynamic body) {
    if (body is! Map || body['features'] is! List) {
      throw const SearchFailure(SearchFailureKind.badResponse);
    }
    final results = <PlaceResult>[];
    for (final f in body['features'] as List) {
      if (f is! Map) continue;
      final coords = (f['geometry'] is Map)
          ? (f['geometry'] as Map)['coordinates']
          : null;
      if (coords is! List || coords.length < 2) continue;
      final lon = (coords[0] as num?)?.toDouble();
      final lat = (coords[1] as num?)?.toDouble();
      if (lat == null || lon == null) continue;
      final p = f['properties'] is Map ? f['properties'] as Map : const {};
      final parts = <String>[];
      for (final k in [
        'name',
        'street',
        'locality',
        'district',
        'city',
        'county',
      ]) {
        final v = '${p[k] ?? ''}'.trim();
        if (v.isNotEmpty && !parts.contains(v)) parts.add(v);
        if (parts.length == 3) break;
      }
      if (parts.isEmpty) continue;
      results.add(
        PlaceResult(label: parts.join(', '), point: LatLng(lat, lon)),
      );
      if (results.length == limit) break;
    }
    return results;
  }
}
