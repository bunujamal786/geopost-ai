/// OpenStreetMap tile settings for new map views. Values match the existing
/// entrance picker (lib/maps/house_map_screen.dart), which is left unchanged.
///
/// OSM's public tile service is donation-funded and best-effort: follow its
/// tile usage policy (https://operations.osmfoundation.org/policies/tiles/).
/// Keep attribution visible, identify the app, and never bulk-download or
/// prefetch tiles for offline use.
abstract final class OsmTiles {
  static const urlTemplate = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  static const userAgentPackageName = 'com.geopostai.geopost_ai';
  static const attribution = '© OpenStreetMap contributors';
}
