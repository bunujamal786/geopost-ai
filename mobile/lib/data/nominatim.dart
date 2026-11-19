import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'registration_repository.dart';

/// Why a search failed (shown as "Search failed. Move the map instead.").
enum SearchFailureKind { network, timeout, blocked, rateLimited, badResponse }

class SearchFailure implements Exception {
  const SearchFailure(this.kind, [this.statusCode]);

  final SearchFailureKind kind;
  final int? statusCode;

  @override
  String toString() => 'SearchFailure(${kind.name}${statusCode == null ? '' : ', HTTP $statusCode'})';
}

/// OpenStreetMap Nominatim for road/landmark search and pin -> road lookup.
///
/// Usage policy (https://operations.osmfoundation.org/policies/nominatim/):
/// at most 1 request per second (enforced here for search and reverse
/// together), a User-Agent that identifies the app, results cached, and no
/// search-as-you-type (callers search on submit only). Free, no API key.
///
/// Privacy: the search text, or the pin position for a road lookup, is sent
/// to the OSM Foundation's server over HTTPS. Coordinates are never shown or
/// logged by the app; debug logs contain only the error type.
class NominatimClient implements AddressSearch, ReverseGeocoder {
  NominatimClient({
    http.Client? client,
    this.minInterval = const Duration(seconds: 1),
    DateTime Function()? clock,
  }) : _client = client ?? http.Client(),
       _clock = clock ?? DateTime.now;

  static const host = 'nominatim.openstreetmap.org';

  /// Identifies the app as the policy requires. A contact address can be
  /// added here once the project has a public one (not a personal email).
  static const userAgent = 'GEOPOST-AI-pilot/1.0 (Android app com.geopostai.geopost_ai)';

  /// Bias results to the Manjeri–Mongam pilot area (not a hard limit).
  static const _viewbox = '75.95,11.25,76.15,11.05';

  final http.Client _client;
  final Duration minInterval;
  final DateTime Function() _clock;
  DateTime? _last;
  Future<void> _queue = Future.value();
  final Map<String, List<PlaceResult>> _searchCache = {};
  final Map<String, PlaceAddress> _reverseCache = {};

  /// Serialises requests so they start at least [minInterval] apart.
  Future<T> _throttled<T>(Future<T> Function() request) {
    final completer = Completer<T>();
    _queue = _queue.then((_) async {
      final last = _last;
      if (last != null) {
        final wait = minInterval - _clock().difference(last);
        if (wait > Duration.zero) await Future<void>.delayed(wait);
      }
      _last = _clock();
      try {
        completer.complete(await request());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  Future<dynamic> _getJson(Uri uri) async {
    final http.Response response;
    try {
      response = await _client
          .get(uri, headers: {'User-Agent': userAgent, 'Accept': 'application/json'})
          .timeout(const Duration(seconds: 10));
    } on TimeoutException {
      throw const SearchFailure(SearchFailureKind.timeout);
    } catch (_) {
      throw const SearchFailure(SearchFailureKind.network);
    }
    if (response.statusCode == 429) {
      throw SearchFailure(SearchFailureKind.rateLimited, response.statusCode);
    }
    if (response.statusCode == 403 || response.statusCode == 418) {
      throw SearchFailure(SearchFailureKind.blocked, response.statusCode);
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

  void _logFailure(String what, Object error) {
    // Debug builds only; never the query text or coordinates.
    if (kDebugMode) debugPrint('GEOPOST $what failed: $error');
  }

  @override
  Future<List<PlaceResult>> search(String query) async {
    final q = query.trim();
    final key = q.toLowerCase();
    final cached = _searchCache[key];
    if (cached != null) return cached;
    final uri = Uri.https(host, '/search', {
      'q': q,
      'format': 'jsonv2',
      'limit': '5',
      'countrycodes': 'in',
      'viewbox': _viewbox,
      'accept-language': 'en',
    });
    try {
      final body = await _throttled(() => _getJson(uri));
      if (body is! List) throw const SearchFailure(SearchFailureKind.badResponse);
      final results = <PlaceResult>[];
      for (final r in body) {
        if (r is! Map) continue;
        final lat = double.tryParse('${r['lat']}');
        final lon = double.tryParse('${r['lon']}');
        if (lat == null || lon == null) continue;
        results.add(PlaceResult(label: shortLabel('${r['display_name'] ?? ''}'), point: LatLng(lat, lon)));
      }
      _searchCache[key] = results;
      return results;
    } on SearchFailure catch (e) {
      _logFailure('search', e);
      rethrow;
    }
  }

  @override
  Future<PlaceAddress> lookup(LatLng point) async {
    // ~11 m cache cells; the key is never logged or shown.
    final key = '${point.latitude.toStringAsFixed(4)},${point.longitude.toStringAsFixed(4)}';
    final cached = _reverseCache[key];
    if (cached != null) return cached;
    final uri = Uri.https(host, '/reverse', {
      'lat': point.latitude.toStringAsFixed(6),
      'lon': point.longitude.toStringAsFixed(6),
      'format': 'jsonv2',
      'zoom': '17',
      'addressdetails': '1',
      'accept-language': 'en',
    });
    try {
      final body = await _throttled(() => _getJson(uri));
      final address = parseReverse(body);
      _reverseCache[key] = address;
      return address;
    } catch (e) {
      _logFailure('road lookup', e);
      return PlaceAddress.empty; // never blocks registration
    }
  }

  /// First three parts of a Nominatim display name.
  static String shortLabel(String displayName) =>
      displayName.split(',').map((p) => p.trim()).where((p) => p.isNotEmpty).take(3).join(', ');

  /// Road, area and PIN from a Nominatim reverse response. Missing parts
  /// stay empty (common in Mongam, where OSM often has no road name).
  static PlaceAddress parseReverse(dynamic body) {
    if (body is! Map) return PlaceAddress.empty;
    final a = body['address'];
    if (a is! Map) return PlaceAddress.empty;
    String first(List<String> keys) {
      for (final k in keys) {
        final v = '${a[k] ?? ''}'.trim();
        if (v.isNotEmpty) return v;
      }
      return '';
    }

    final postcode = first(['postcode']).replaceAll(' ', '');
    return PlaceAddress(
      road: first(['road', 'pedestrian', 'footway', 'path', 'residential']),
      area: first(['neighbourhood', 'hamlet', 'village', 'suburb', 'town', 'city_district']),
      postcode: RegExp(r'^[1-9]\d{5}$').hasMatch(postcode) ? postcode : '',
    );
  }
}
