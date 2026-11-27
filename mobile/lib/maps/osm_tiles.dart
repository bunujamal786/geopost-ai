import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:http/retry.dart';
import 'package:latlong2/latlong.dart';

/// OpenStreetMap tile settings for every map view. The entrance picker
/// (lib/maps/house_map_screen.dart) and Navigate use the same values.
///
/// OSM's public tile service is donation-funded and best-effort: follow its
/// tile usage policy (https://operations.osmfoundation.org/policies/tiles/).
/// Keep attribution visible, identify the app, stay within modest zoom
/// ranges, and never bulk-download or prefetch tiles for offline use.
abstract final class OsmTiles {
  static const urlTemplate = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  static const userAgentPackageName = 'com.geopostai.geopost_ai';
  static const attribution = '© OpenStreetMap contributors';

  /// Zoom limits for the entrance picker (street to house level).
  static const pickerMinZoom = 8.0;
  static const maxZoom = 19.0;

  /// Where the picker opens when there is no GPS reading yet: the centre of
  /// the Mongam pilot area (rounded). Replaces the old central-Kerala
  /// fallback (10.8505, 76.2711), which opened the map ~35 km away.
  /// Not a house; never stored as a reading.
  static const pilotAreaCentre = LatLng(11.1477, 76.0447);

  static const tilesFailedMessage =
      'Map tiles could not load. Check your internet connection. '
      'You can still place and confirm the pin.';
}

/// Friendly, visible notice shown over a map when tiles fail to load
/// (offline, blocked, rate-limited). Without it, failed tiles just stay
/// blank and the map looks broken.
class TileErrorBanner extends StatelessWidget {
  const TileErrorBanner({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Material(
        color: const Color(0xFFFFF4E5),
        elevation: 2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFE8C9A0)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
          child: Row(
            children: [
              const Icon(Icons.wifi_off, size: 20, color: Color(0xFF6B4A1F)),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  OsmTiles.tilesFailedMessage,
                  style: TextStyle(fontSize: 13, color: Color(0xFF3F2E14)),
                ),
              ),
              TextButton(
                onPressed: onRetry,
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  foregroundColor: const Color(0xFF3F2E14),
                ),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}


/// Watches OSM tile loading for one map screen (r9, S23 offline test) and
/// says when to show [TileErrorBanner]. Shared by the entrance pin, Navigate
/// and Delivery house.
///
/// flutter_map alone was not enough offline: its tile requests have no time
/// limit, so with no DNS a request can hang and no error ever arrives; and
/// it turns some network errors ("connection closed") into blank tiles
/// without calling `errorTileCallback`. So this wraps the tile client:
/// - [failing] turns true when a tile request fails (any error or a non-OK
///   answer), or when a request has waited [slow] and no tile loaded in
///   that time (also when no tile ever loaded);
/// - it turns false again as soon as a tile loads;
/// - a request still hanging after [giveUp] is stopped as a failure.
/// Requests that flutter_map cancels itself (the map moved on) do not count.
/// Map use (pan, zoom, the drag pin, Confirm) is never blocked.
class OsmTileWatch extends ChangeNotifier {
  OsmTileWatch({
    http.Client? client,
    this.slow = const Duration(seconds: 5),
    this.giveUp = const Duration(seconds: 20),
    MapCachingProvider? cachingProvider,
  }) : cachingProvider = cachingProvider ?? debugCachingProvider,
       _inner = client ?? debugClientFactory?.call() ?? RetryClient(http.Client());

  /// Tests only: the HTTP client a new watch uses when none is passed.
  @visibleForTesting
  static http.Client Function()? debugClientFactory;

  /// Tests only: the tile cache a new watch uses when none is passed (the
  /// built-in cache does real file work that fake-time tests cannot wait for).
  @visibleForTesting
  static MapCachingProvider? debugCachingProvider;

  final Duration slow;
  final Duration giveUp;

  /// Null: flutter_map's built-in tile cache (the default).
  final MapCachingProvider? cachingProvider;

  final http.Client _inner;
  late final http.Client _client = _WatchedTileClient(_inner, this);
  bool _failing = false;
  bool _disposed = false;
  int _loaded = 0;
  int _generation = 0;
  TileProvider? _provider;

  /// Whether the "Map tiles could not load" banner should show.
  bool get failing => _failing;

  /// Changes on [retry]; use it in the TileLayer key so tiles load again.
  int get generation => _generation;

  /// The tile provider for this screen's OSM TileLayer. A new one after each
  /// [retry] (TileLayer disposes its provider with the layer).
  TileProvider get provider => _provider ??= NetworkTileProvider(
    httpClient: _client,
    cachingProvider: cachingProvider,
  );

  /// For TileLayer.errorTileCallback (e.g. a tile that cannot be decoded).
  void onTileError(TileImage tile, Object error, StackTrace? stackTrace) =>
      _fail();

  /// The banner's Retry: hide it and load the tiles again.
  void retry() {
    if (_disposed) return;
    _failing = false;
    _generation++;
    _provider = null;
    notifyListeners();
  }

  void _fail() {
    if (_disposed || _failing) return;
    _failing = true;
    notifyListeners();
  }

  void _ok() {
    if (_disposed) return;
    _loaded++;
    if (!_failing) return;
    _failing = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _inner.close();
    super.dispose();
  }
}

class _WatchedTileClient extends http.BaseClient {
  _WatchedTileClient(this._inner, this._watch);

  final http.Client _inner;
  final OsmTileWatch _watch;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final loadedBefore = _watch._loaded;
    final slow = Timer(_watch.slow, () {
      if (_watch._loaded == loadedBefore) _watch._fail();
    });
    try {
      final response = await _inner
          .send(request)
          .timeout(
            _watch.giveUp,
            onTimeout: () =>
                throw http.ClientException('Tile request timed out'),
          );
      // 304: the cached tile is still good.
      if (response.statusCode == 200 || response.statusCode == 304) {
        _watch._ok();
      } else {
        _watch._fail();
      }
      return response;
    } on http.RequestAbortedException {
      rethrow; // the map moved on; not a failure
    } catch (_) {
      _watch._fail(); // never logs the URL (it holds the tile position)
      rethrow;
    } finally {
      slow.cancel();
    }
  }

  @override
  void close() {} // the watch closes the inner client
}
