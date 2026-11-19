import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../app/routes.dart';
import '../../data/house_repository.dart';
import '../../delivery/maps_handoff.dart';
import '../../maps/google_map_views.dart';
import '../../maps/map_provider.dart';
import '../../maps/osm_tiles.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';
import '../../widgets/geopost_widgets.dart';

/// Navigate to the entrance (docs/design/screens/Navigate.dc.html).
///
/// Map: Google Maps (entrance marker) when the app-wide provider is Google;
/// otherwise OpenStreetMap tiles, kept light: one view, zoom 15–18, no
/// rotation, no prefetch or offline caching. One provider per screen.
/// The pilot KML is not loaded (not required; owner decision 2026-11-18).
/// Coordinates are never shown as text.
class NavigateScreen extends StatefulWidget {
  const NavigateScreen({
    super.key,
    required this.repo,
    required this.mapProvider,
    this.googleMapBuilder = buildGoogleMarkersMap,
    this.openUrl = defaultUrlOpener,
  });

  final HouseRepository repo;
  final MapProvider mapProvider;

  /// Real Google map by default; a fake in tests (no network).
  final GoogleMarkersMapBuilder googleMapBuilder;

  /// Opens the phone's maps app (same hand-off as the delivery partner).
  final UrlOpener openUrl;

  static const noMapsApp =
      'No maps app found. Use the map here to reach the entrance.';

  static const mapSemanticLabel =
      'Map of the pilot area with the entrance pin of your house';

  @override
  State<NavigateScreen> createState() => _NavigateScreenState();
}

class _NavigateScreenState extends State<NavigateScreen> {
  bool _tilesFailing = false;
  int _tileGeneration = 0;

  void _onTileError(TileImage tile, Object error, StackTrace? stackTrace) {
    if (_tilesFailing || !mounted) return;
    setState(() => _tilesFailing = true);
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.houseId);
    }
  }

  /// Hands the entrance to the phone's maps app. The point travels only in
  /// the hand-off URI; it is never shown or logged.
  Future<void> _startNavigation() async {
    final opened = await openDirections(
      widget.repo.house.entrance,
      widget.openUrl,
    );
    if (opened || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text(NavigateScreen.noMapsApp)));
  }

  @override
  Widget build(BuildContext context) {
    final house = widget.repo.house;
    final landmarks = widget.repo.landmarks;

    return Scaffold(
      backgroundColor: const Color(0xFFEFEBE3),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: Semantics(
                    label: NavigateScreen.mapSemanticLabel,
                    child: MapProviderSwitch(
                      provider: widget.mapProvider,
                      google: (_) => widget.googleMapBuilder(
                        markers: [
                          MapMarkerSpec(
                            id: 'entrance',
                            point: house.entrance,
                            kind: MarkerKind.entrance,
                            title: 'Entrance',
                          ),
                        ],
                        onReady: (_) {},
                      ),
                      osm: (_) => Stack(
                        children: [
                          Positioned.fill(
                            child: _EntranceMap(
                              entrance: house.entrance,
                              tileGeneration: _tileGeneration,
                              onTileError: _onTileError,
                            ),
                          ),
                          if (_tilesFailing)
                            Positioned(
                              left: 80,
                              right: 16,
                              top: MediaQuery.paddingOf(context).top + 20,
                              child: TileErrorBanner(
                                onRetry: () => setState(() {
                                  _tilesFailing = false;
                                  _tileGeneration++;
                                }),
                              ),
                            ),
                          Positioned(
                            left: 12,
                            bottom: 12,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.85),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                OsmTiles.attribution,
                                style: GeoText.note.copyWith(
                                  fontSize: 10.5,
                                  color: const Color(0xFF4F4B44),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 20,
                  top: MediaQuery.paddingOf(context).top + 20,
                  child: GeoBackButton(
                    onPressed: _back,
                    label: 'Back to House ID',
                  ),
                ),
              ],
            ),
          ),
          _EntranceSheet(
            house: house,
            nearLandmark: landmarks.isEmpty ? null : landmarks.first,
            onStart: _startNavigation,
            onBack: _back,
          ),
        ],
      ),
    );
  }
}

class _EntranceMap extends StatelessWidget {
  const _EntranceMap({
    required this.entrance,
    required this.tileGeneration,
    required this.onTileError,
  });

  final LatLng entrance;
  final int tileGeneration;
  final ErrorTileCallBack onTileError;

  @override
  Widget build(BuildContext context) {
    return FlutterMap(
      options: MapOptions(
        initialCenter: entrance,
        initialZoom: 17,
        minZoom: 15,
        maxZoom: 18,
        backgroundColor: const Color(0xFFEFEBE3),
        interactionOptions: const InteractionOptions(
          flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
        ),
      ),
      children: [
        TileLayer(
          key: ValueKey<int>(tileGeneration),
          urlTemplate: OsmTiles.urlTemplate,
          userAgentPackageName: OsmTiles.userAgentPackageName,
          errorTileCallback: onTileError,
          evictErrorTileStrategy:
              EvictErrorTileStrategy.notVisibleRespectMargin,
        ),
        MarkerLayer(
          markers: [
            Marker(
              point: entrance,
              width: 48,
              height: 48,
              child: const _EntrancePin(),
            ),
          ],
        ),
      ],
    );
  }
}

/// Coral pin with an "Entrance" label (one of two coral uses on screen; the
/// other is the lock icon).
class _EntrancePin extends StatelessWidget {
  const _EntrancePin();

  @override
  Widget build(BuildContext context) {
    // The marker box is just the 48 px pin, centred on the entrance; the
    // label sits to its right without being clipped.
    return ExcludeSemantics(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: GeoColors.coral.withValues(alpha: 0.16),
              shape: BoxShape.circle,
            ),
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: GeoColors.coral,
                shape: BoxShape.circle,
                border: Border.all(color: GeoColors.card, width: 3.5),
              ),
            ),
          ),
          Positioned(
            left: 46,
            top: 0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: GeoColors.card,
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: GeoColors.stone),
              ),
              child: Text(
                'Entrance',
                maxLines: 1,
                softWrap: false,
                style: GeoText.chip.copyWith(
                  fontSize: 11,
                  color: GeoColors.text,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EntranceSheet extends StatelessWidget {
  const _EntranceSheet({
    required this.house,
    required this.nearLandmark,
    required this.onStart,
    required this.onBack,
  });

  final HouseSummary house;
  final String? nearLandmark;
  final VoidCallback onStart;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.62;
    return Container(
      width: double.infinity,
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: const BoxDecoration(
        color: GeoColors.card,
        border: Border(top: BorderSide(color: GeoColors.stone)),
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(GeoRadii.card),
        ),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('ENTRANCE', style: GeoText.eyebrow),
            const SizedBox(height: 8),
            Semantics(
              header: true,
              child: Text(
                house.name,
                style: GeoText.title.copyWith(fontSize: 34),
              ),
            ),
            const SizedBox(height: 14),
            _InfoLine(
              icon: Icons.check_circle_outline,
              text: house.entranceSource.label,
            ),
            if (nearLandmark != null) ...[
              const SizedBox(height: 8),
              _InfoLine(icon: Icons.place_outlined, text: 'Near $nearLandmark'),
            ],
            const SizedBox(height: 14),
            const LockNote(
              'Exact coordinates stay hidden. Directions open only inside your '
              'authorised session.',
            ),
            const SizedBox(height: 20),
            PrimaryPillButton(
              label: 'Start navigation',
              icon: Icons.navigation_outlined,
              onPressed: onStart,
            ),
            const SizedBox(height: 12),
            OutlinePillButton(label: 'Back to House ID', onPressed: onBack),
          ],
        ),
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: GeoColors.text),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: GeoText.body.copyWith(fontSize: 14))),
      ],
    );
  }
}
