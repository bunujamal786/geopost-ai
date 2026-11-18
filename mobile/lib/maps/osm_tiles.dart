import 'package:flutter/material.dart';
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
