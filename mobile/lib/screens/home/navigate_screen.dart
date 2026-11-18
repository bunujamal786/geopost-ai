import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../app/routes.dart';
import '../../data/demo_data.dart';
import '../../data/house_repository.dart';
import '../../maps/kml_pilot_loader.dart';
import '../../maps/osm_tiles.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';
import '../../widgets/geopost_widgets.dart';

/// Navigate to the entrance (docs/design/screens/Navigate.dc.html).
///
/// Uses the same OpenStreetMap tiles and pilot KML as the entrance picker,
/// kept light: one view, zoom 15–18, no rotation, no prefetch or offline
/// caching. Coordinates are never shown as text.
class NavigateScreen extends StatefulWidget {
  const NavigateScreen({super.key, required this.repo, this.pilotDataFuture});

  final HouseRepository repo;

  /// Injected in tests; defaults to the bundled pilot KML.
  final Future<KmlPilotData>? pilotDataFuture;

  static const mapSemanticLabel =
      'Map of the pilot area with the entrance pin of your house';

  @override
  State<NavigateScreen> createState() => _NavigateScreenState();
}

class _NavigateScreenState extends State<NavigateScreen> {
  late final Future<KmlPilotData> _pilot =
      widget.pilotDataFuture ?? KmlPilotLoader.loadAsset();

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.houseId);
    }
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
                    child: _EntranceMap(entrance: house.entrance, pilot: _pilot),
                  ),
                ),
                Positioned(
                  left: 20,
                  top: MediaQuery.paddingOf(context).top + 20,
                  child: GeoBackButton(onPressed: _back, label: 'Back to House ID'),
                ),
                Positioned(
                  left: 12,
                  bottom: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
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
          _EntranceSheet(
            house: house,
            nearLandmark: landmarks.isEmpty ? null : landmarks.first,
            onStart: () => ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(
                const SnackBar(content: Text(DemoCopy.navigationUnavailable)),
              ),
            onBack: _back,
          ),
        ],
      ),
    );
  }
}

class _EntranceMap extends StatelessWidget {
  const _EntranceMap({required this.entrance, required this.pilot});

  final LatLng entrance;
  final Future<KmlPilotData> pilot;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<KmlPilotData>(
      future: pilot,
      builder: (context, snapshot) {
        final boundary = snapshot.data?.polygons ?? const [];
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
              urlTemplate: OsmTiles.urlTemplate,
              userAgentPackageName: OsmTiles.userAgentPackageName,
            ),
            if (boundary.isNotEmpty)
              PolygonLayer(
                polygons: [
                  for (final p in boundary)
                    Polygon(
                      points: [
                        for (final c in p.outerBoundary)
                          LatLng(c.latitude, c.longitude),
                      ],
                      color: Colors.white.withValues(alpha: 0.18),
                      borderColor: const Color(0xFFA8A298),
                      borderStrokeWidth: 1.5,
                      pattern: StrokePattern.dashed(segments: const [6, 6]),
                    ),
                ],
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
      },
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
                style: GeoText.chip.copyWith(fontSize: 11, color: GeoColors.text),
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
        borderRadius: BorderRadius.vertical(top: Radius.circular(GeoRadii.card)),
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
