import 'package:flutter_map/flutter_map.dart';

/// Optional Esri World Imagery for the entrance picker (owner approved,
/// 2026-11-19; key-optional). OSM stays the default map.
///
/// The key comes ONLY from the build environment, never from source:
///   flutter run --dart-define-from-file=.env     (mobile/.env, gitignored)
/// with a line `ESRI_API_KEY=...` from a free ArcGIS Location Platform
/// account (no card; free tier ~2M tiles per billing cycle; key privilege
/// "Basemaps > Static basemap tiles"). Without a key the toggle is hidden.
///
/// The key is sent in the `X-Esri-Authorization` header, not in the tile
/// URL, so it never appears in tile URLs or error messages. It is never
/// logged. Note: any key used by a mobile app ships inside the app, so
/// restrict it in the Esri dashboard.
abstract final class EsriImagery {
  static const apiKey = String.fromEnvironment('ESRI_API_KEY');

  static const urlTemplate =
      'https://ibasemaps-api.arcgis.com/arcgis/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}';

  /// Shown on the map while satellite is on. Confirm against the Credits on
  /// the World Imagery item once the account exists.
  static const attribution =
      'Powered by Esri · Esri, Maxar, Earthstar Geographics, and the GIS User Community';

  static TileProvider tileProvider(String key) =>
      NetworkTileProvider(headers: {'X-Esri-Authorization': 'Bearer $key'});
}
