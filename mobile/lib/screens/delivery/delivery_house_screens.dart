import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../app/session.dart';
import '../../data/delivery_repository.dart';
import '../../data/demo_data.dart';
import '../../data/house_repository.dart';
import '../../data/household_repository.dart';
import '../../delivery/maps_handoff.dart';
import '../../maps/google_map_views.dart';
import '../../maps/map_provider.dart';
import '../../maps/osm_tiles.dart';
import '../../photos/photo_capture.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';
import '../../widgets/geopost_widgets.dart';
import '../home/home_widgets.dart';
import 'last_fifty_screen.dart';
import 'delivery_widgets.dart';

/// Whether "Start navigation" may hand off to the maps app: the job must be
/// assigned to this partner (every job in the list is) and still open, and
/// the resident must have consented. In the demo, the resident's own house
/// (Rose Cottage) also follows this device's Settings > Delivery partner
/// access while that resident is signed in; the backend links them later.
bool navigationAllowed(DeliveryJob job, AppSession session) {
  if (job.status == JobStatus.done || !job.residentConsented) return false;
  if (job.houseId == demoHouse.houseId &&
      session.registered &&
      !session.consentGiven) {
    return false;
  }
  return true;
}

/// Delivery house (docs/design/screens/DeliveryHouse.dc.html): map with the
/// partner position and the entrance pin, rounded distance and ETA, and the
/// maps-app hand-off for an assigned parcel with resident consent.
class DeliveryHouseScreen extends StatefulWidget {
  const DeliveryHouseScreen({
    super.key,
    required this.jobId,
    required this.delivery,
    required this.household,
    required this.session,
    required this.openUrl,
    required this.mapProvider,
    this.photos,
    this.residentHouse,
    this.googleMapBuilder = buildGoogleMarkersMap,
    this.clock = DateTime.now,
  });

  final String jobId;
  final DeliveryRepository delivery;
  final HouseholdRepository household;
  final AppSession session;
  final UrlOpener openUrl;
  final MapProvider mapProvider;

  /// The resident's gate/house photos (demo: same phone, this session).
  final SessionPhotos? photos;

  /// The resident's live landmarks for the demo house (same phone).
  final HouseRepository? residentHouse;

  static const callLater = 'Coming later';

  /// Real Google map by default; a fake in tests (no network).
  final GoogleMarkersMapBuilder googleMapBuilder;
  final DateTime Function() clock;

  @override
  State<DeliveryHouseScreen> createState() => _DeliveryHouseScreenState();
}

class _DeliveryHouseScreenState extends State<DeliveryHouseScreen> {
  final _map = MapController();
  MapMover? _mover;
  bool _tilesFailing = false;
  int _tileGeneration = 0;
  bool _opening = false;

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  void _fitBoth(DeliveryJob job) {
    if (widget.mapProvider.useGoogle) {
      _mover?.fitPoints([job.entrance, widget.delivery.partnerPosition]);
      return;
    }
    _map.fitCamera(
      CameraFit.coordinates(
        coordinates: [job.entrance, widget.delivery.partnerPosition],
        padding: const EdgeInsets.all(48),
        maxZoom: 18,
      ),
    );
  }

  Future<void> _startNavigation(DeliveryJob job) async {
    if (_opening) return;
    setState(() => _opening = true);
    final opened = await openDirections(job.entrance, widget.openUrl);
    if (!mounted) return;
    setState(() => _opening = false);
    if (opened) {
      final t = widget.clock();
      String two(int n) => n.toString().padLeft(2, '0');
      // Logged without coordinates; the resident sees it in Access activity.
      widget.household.logNavigationStarted(
        partner: 'Delivery partner',
        time: '${two(t.hour)}:${two(t.minute)}',
      );
      // Back from the maps app, the partner lands on the last 50 metres.
      context.push(AppRoutes.lastFifty(job.id));
    } else {
      _fitBoth(job);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No maps app found. Use the map here to reach the entrance.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final job = widget.delivery.job(widget.jobId);
    void back() =>
        context.canPop() ? context.pop() : context.go(AppRoutes.deliveryList);
    if (job == null) {
      return ScreenScaffold(
        onBack: back,
        backLabel: 'Back to deliveries',
        body: Text(
          'This delivery is not on your list.',
          style: GeoText.bodyGrey,
        ),
      );
    }
    final jobs = widget.delivery.jobs;
    final position = jobs.indexOf(job) + 1;
    final meters = metersBetween(widget.delivery.partnerPosition, job.entrance);
    final allowed = navigationAllowed(job, widget.session);
    final sessionPhotos = widget.photos;
    final photos = sessionPhotos == null ? (gate: null, house: null) : partnerPhotos(job, sessionPhotos);
    final resident = widget.residentHouse;
    final landmarks = resident != null && job.houseId == demoHouse.houseId ? resident.landmarks : job.landmarks;
    return Scaffold(
      backgroundColor: const Color(0xFFEFEBE3),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: Semantics(
                    label: 'Map with your position and the entrance pin',
                    child: MapProviderSwitch(
                      provider: widget.mapProvider,
                      google: (_) => widget.googleMapBuilder(
                        markers: [
                          MapMarkerSpec(
                            id: 'partner',
                            point: widget.delivery.partnerPosition,
                            kind: MarkerKind.partner,
                            title: 'You',
                          ),
                          MapMarkerSpec(
                            id: 'entrance',
                            point: job.entrance,
                            kind: MarkerKind.entrance,
                            title: 'Entrance',
                          ),
                        ],
                        onReady: (m) => _mover = m,
                      ),
                      osm: (_) => Stack(
                        children: [
                          Positioned.fill(
                            child: FlutterMap(
                              mapController: _map,
                              options: MapOptions(
                                initialCameraFit: CameraFit.coordinates(
                                  coordinates: [
                                    job.entrance,
                                    widget.delivery.partnerPosition,
                                  ],
                                  padding: const EdgeInsets.all(48),
                                  maxZoom: 18,
                                ),
                                minZoom: 13,
                                maxZoom: 18,
                                backgroundColor: const Color(0xFFEFEBE3),
                                interactionOptions: const InteractionOptions(
                                  flags:
                                      InteractiveFlag.all &
                                      ~InteractiveFlag.rotate,
                                ),
                              ),
                              children: [
                                TileLayer(
                                  key: ValueKey<int>(_tileGeneration),
                                  urlTemplate: OsmTiles.urlTemplate,
                                  userAgentPackageName:
                                      OsmTiles.userAgentPackageName,
                                  errorTileCallback: (tile, error, stack) {
                                    if (!_tilesFailing && mounted) {
                                      setState(() => _tilesFailing = true);
                                    }
                                  },
                                  evictErrorTileStrategy: EvictErrorTileStrategy
                                      .notVisibleRespectMargin,
                                ),
                                // Straight guide line, not a road route
                                  // (turn-by-turn is the maps app's job).
                                PolylineLayer(
                                  polylines: [
                                    Polyline(
                                      points: [widget.delivery.partnerPosition, job.entrance],
                                      strokeWidth: 4,
                                      color: GeoColors.ink.withValues(alpha: 0.7),
                                      pattern: StrokePattern.dashed(segments: const [10, 8]),
                                    ),
                                  ],
                                ),
                                MarkerLayer(
                                  markers: [
                                    Marker(
                                      point: widget.delivery.partnerPosition,
                                      width: 24,
                                      height: 24,
                                      child: const ExcludeSemantics(
                                        child: _PartnerDot(),
                                      ),
                                    ),
                                    Marker(
                                      point: job.entrance,
                                      width: 44,
                                      height: 44,
                                      child: ExcludeSemantics(
                                        child: Container(
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: GeoColors.coral.withValues(
                                              alpha: 0.16,
                                            ),
                                            shape: BoxShape.circle,
                                          ),
                                          child: Container(
                                            width: 20,
                                            height: 20,
                                            decoration: BoxDecoration(
                                              color: GeoColors.coral,
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                color: GeoColors.card,
                                                width: 3,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          if (_tilesFailing)
                            Positioned(
                              left: 80,
                              right: 16,
                              top: MediaQuery.paddingOf(context).top + 16,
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
                  top: MediaQuery.paddingOf(context).top + 16,
                  child: GeoBackButton(
                    label: 'Back to deliveries',
                    onPressed: back,
                  ),
                ),
                Positioned(
                  right: 20,
                  top: MediaQuery.paddingOf(context).top + 22,
                  child: Container(
                    key: const ValueKey('distance-chip'),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: GeoColors.ink,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Text(
                      '${roundedDistance(meters)} · ${etaMinutes(meters)}',
                      style: GeoText.label.copyWith(color: GeoColors.card, fontSize: 15),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Container(
            width: double.infinity,
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.6,
            ),
            decoration: const BoxDecoration(
              color: GeoColors.card,
              border: Border(top: BorderSide(color: GeoColors.stone)),
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(GeoRadii.card),
              ),
            ),
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${job.kind.toUpperCase()} · RESIDENT-CONFIRMED ENTRANCE',
                            style: GeoText.eyebrow,
                          ),
                        ),
                        const SizedBox(width: 8),
                        job.reviewedByPilotTeam
                            ? const VerifiedChip()
                            : const PendingChip(),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Semantics(
                      header: true,
                      child: Text(job.houseName, style: GeoText.title),
                    ),
                    Text(
                      'Delivery $position of ${jobs.length} · ${job.houseId}',
                      style: GeoText.bodyGrey.copyWith(fontSize: 14),
                    ),
                    if (widget.delivery.isLabelChecked(job.id)) ...[
                      const SizedBox(height: 6),
                      const Align(alignment: Alignment.centerLeft, child: LabelCheckedChip()),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.door_front_door_outlined, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            job.entranceNotes.isEmpty ? 'Entrance confirmed by the resident' : job.entranceNotes.first,
                            style: GeoText.body.copyWith(fontSize: 15),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _PhotoStrip(gate: photos.gate, house: photos.house),
                    if (landmarks.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final l in landmarks)
                            ToneChip(label: l, tone: ChipTone.neutral, icon: Icons.place_outlined),
                        ],
                      ),
                    ],
                    const SizedBox(height: 16),
                    if (allowed)
                      PrimaryPillButton(
                        label: 'Start navigation',
                        icon: Icons.navigation_outlined,
                        height: GeoSizes.mainButtonHeight,
                        loading: _opening,
                        onPressed: () => _startNavigation(job),
                      )
                    else ...[
                      PrimaryPillButton(
                        label: 'Show on map',
                        icon: Icons.map_outlined,
                        height: GeoSizes.mainButtonHeight,
                        onPressed: () => _fitBoth(job),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'The resident has not allowed directions in a maps app. Use the map here.',
                        style: GeoText.note,
                      ),
                    ],
                    Center(
                      child: TextButton.icon(
                        style: TextButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: GeoColors.ink),
                        onPressed: () => context.push(AppRoutes.lastFifty(job.id)),
                        icon: const Icon(Icons.flag_outlined),
                        label: const Text("I've arrived"),
                      ),
                    ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Semantics(
                            button: true,
                            enabled: false,
                            label: 'Call resident. ${DeliveryHouseScreen.callLater}',
                            excludeSemantics: true,
                            child: Column(
                              children: [
                                OutlinedButton.icon(
                                  key: const ValueKey('call-resident'),
                                  // Needs the backend; the app never dials a
                                  // number and never shows one.
                                  onPressed: null,
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size.fromHeight(52),
                                    shape: const StadiumBorder(),
                                  ),
                                  icon: const Icon(Icons.call_outlined),
                                  label: const Text('Call resident'),
                                ),
                                const SizedBox(height: 4),
                                Text(DeliveryHouseScreen.callLater, style: GeoText.note),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => context.push(AppRoutes.deliveryFailed(job.id)),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(52),
                              shape: const StadiumBorder(),
                              foregroundColor: GeoColors.ink,
                              side: const BorderSide(color: GeoColors.ink, width: 1.5),
                            ),
                            icon: const Icon(Icons.report_problem_outlined),
                            label: const Text('Problem'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    const LockNote(
                      'Start navigation opens your maps app. Coordinates are never shown, and your view of this entrance is logged.',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Gate photo first (large), then the house photo (if any).
class _PhotoStrip extends StatelessWidget {
  const _PhotoStrip({required this.gate, required this.house});

  final Uint8List? gate;
  final Uint8List? house;

  @override
  Widget build(BuildContext context) {
    if (gate == null && house == null) {
      return Container(
        height: 64,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: GeoColors.sand, borderRadius: BorderRadius.circular(14)),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.door_front_door_outlined, color: GeoColors.grey),
            const SizedBox(width: 8),
            Flexible(child: Text(LastFiftyScreen.noGatePhoto, style: GeoText.note)),
          ],
        ),
      );
    }
    Widget photo(Uint8List bytes, String label, Key key) => Semantics(
      image: true,
      label: label,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Image.memory(bytes, key: key, height: 120, fit: BoxFit.cover, gaplessPlayback: true),
      ),
    );
    return Row(
      children: [
        if (gate case final g?) Expanded(flex: 3, child: photo(g, 'Photo of the gate', const ValueKey('house-gate-photo'))),
        if (gate != null && house != null) const SizedBox(width: 8),
        if (house case final h?) Expanded(flex: 2, child: photo(h, 'Photo of the house', const ValueKey('house-house-photo'))),
      ],
    );
  }
}

class _PartnerDot extends StatelessWidget {
  const _PartnerDot();

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: const Color(0xFF2F6FE4),
      shape: BoxShape.circle,
      border: Border.all(color: GeoColors.card, width: 3),
    ),
  );
}

/// Proof of delivery (r5 item 8). A photo of the parcel at the gate is
/// REQUIRED (owner decision); then who took it. Complete ends the partner's
/// access to this entrance and moves the parcel to Done.
class ProofScreen extends StatefulWidget {
  const ProofScreen({
    super.key,
    required this.jobId,
    required this.delivery,
    required this.camera,
    required this.photos,
  });

  final String jobId;
  final DeliveryRepository delivery;

  /// Camera; metadata is removed and the photo stays in memory (session).
  final PhotoCapture camera;
  final SessionPhotos photos;

  static const photoFirst = 'Take the photo first.';

  @override
  State<ProofScreen> createState() => _ProofScreenState();
}

class _ProofScreenState extends State<ProofScreen> {
  HandoverMethod _method = HandoverMethod.resident;
  bool _taking = false;
  bool _completing = false;

  Future<void> _takePhoto() async {
    if (_taking) return;
    setState(() => _taking = true);
    try {
      final result = await widget.camera.take();
      if (!mounted) return;
      if (result case PhotoTaken(:final bytes)) {
        setState(() => widget.photos.setProof(widget.jobId, bytes));
      } else {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(PhotoCopy.messageFor(result)!)));
      }
    } finally {
      if (mounted) setState(() => _taking = false);
    }
  }

  Future<void> _complete() async {
    if (_completing) return;
    setState(() => _completing = true);
    await widget.delivery.complete(widget.jobId, _method);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Delivery completed. Your access to this entrance has ended.',
        ),
      ),
    );
    context.go(AppRoutes.deliveryList);
  }

  @override
  Widget build(BuildContext context) {
    final job = widget.delivery.job(widget.jobId);
    final photo = widget.photos.proofFor(widget.jobId);
    return ScreenScaffold(
      onBack: () =>
          context.canPop() ? context.pop() : context.go(AppRoutes.deliveryList),
      backLabel: 'Back to house',
      fillViewport: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${(job?.houseName ?? '').toUpperCase()} · ${(job?.kind ?? '').toUpperCase()}',
            style: GeoText.eyebrow,
          ),
          const SizedBox(height: 6),
          Semantics(
            header: true,
            child: Text(
              'Confirm the handover',
              style: GeoText.headline.copyWith(fontSize: 34),
            ),
          ),
          const SizedBox(height: 16),
          Text('1. Photo of the parcel at the gate', style: GeoText.label.copyWith(fontSize: 16)),
          Text(
            'Show the parcel only. Keep people and number plates out of the frame.',
            style: GeoText.note,
          ),
          const SizedBox(height: 10),
          if (photo != null) ...[
            ExcludeSemantics(
              child: ClipRRect(
                key: const ValueKey('proof-photo'),
                borderRadius: BorderRadius.circular(16),
                child: Image.memory(photo, height: 160, width: double.infinity, fit: BoxFit.cover, gaplessPlayback: true),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                const Icon(Icons.check_circle, size: 16, color: GeoColors.verifiedFg),
                const SizedBox(width: 6),
                Expanded(child: Text('Photo taken. ${PhotoCopy.sessionOnly}', style: GeoText.note)),
              ],
            ),
            const SizedBox(height: 8),
          ],
          OutlinePillButton(
            label: photo == null ? 'Take photo' : 'Retake photo',
            icon: Icons.photo_camera_outlined,
            loading: _taking,
            onPressed: _takePhoto,
          ),
          const SizedBox(height: 20),
          Text('2. Handed to', style: GeoText.label.copyWith(fontSize: 16)),
          const SizedBox(height: 10),
          Semantics(
            container: true,
            label: 'Handed to',
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final m in HandoverMethod.values)
                  SelectChip(label: m.label, selected: _method == m, onSelected: () => setState(() => _method = m)),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const LockNote(
            'Your access to this entrance ends as soon as you complete the delivery.',
          ),
          const Spacer(),
          const SizedBox(height: 16),
          if (photo == null) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.info_outline, size: 16, color: GeoColors.amberFg),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(ProofScreen.photoFirst, style: GeoText.label.copyWith(color: GeoColors.amberFg, fontSize: 14)),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          PrimaryPillButton(
            label: 'Complete delivery',
            height: GeoSizes.mainButtonHeight,
            loading: _completing,
            onPressed: photo == null ? null : _complete,
          ),
        ],
      ),
    );
  }
}

/// What went wrong? (docs/design/screens/DeliveryFailed.dc.html)
class DeliveryFailedScreen extends StatefulWidget {
  const DeliveryFailedScreen({
    super.key,
    required this.jobId,
    required this.delivery,
  });

  final String jobId;
  final DeliveryRepository delivery;

  @override
  State<DeliveryFailedScreen> createState() => _DeliveryFailedScreenState();
}

class _DeliveryFailedScreenState extends State<DeliveryFailedScreen> {
  String? _reason;

  Future<void> _submit() async {
    await widget.delivery.reportProblem(widget.jobId, _reason!);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Report sent. Your access to this entrance has ended.'),
      ),
    );
    context.go(AppRoutes.deliveryList);
  }

  @override
  Widget build(BuildContext context) {
    final job = widget.delivery.job(widget.jobId);
    return ScreenScaffold(
      onBack: () =>
          context.canPop() ? context.pop() : context.go(AppRoutes.deliveryList),
      backLabel: 'Back to house',
      fillViewport: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${(job?.houseName ?? '').toUpperCase()} · ${job?.houseId ?? ''}',
            style: GeoText.eyebrow,
          ),
          const SizedBox(height: 6),
          Semantics(
            header: true,
            child: Text(
              'What went wrong?',
              style: GeoText.headline.copyWith(fontSize: 34),
            ),
          ),
          Text(
            'Your answer helps us fix the entrance pin if it was off.',
            style: GeoText.bodyGrey.copyWith(fontSize: 14.5),
          ),
          const SizedBox(height: 14),
          for (final (title, hint) in deliveryProblems) ...[
            GeoCard(
              radius: GeoRadii.field,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              onTap: () => setState(() => _reason = title),
              semanticLabel: '$title. $hint',
              child: Row(
                children: [
                  Icon(
                    _reason == title
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    color: _reason == title ? GeoColors.ink : GeoColors.grey,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: GeoText.label.copyWith(fontSize: 15),
                        ),
                        Text(hint, style: GeoText.note),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
          const Spacer(),
          const SizedBox(height: 12),
          PrimaryPillButton(
            label: 'Submit report',
            onPressed: _reason == null ? null : _submit,
          ),
          const SizedBox(height: 8),
          Text(
            'Your access to this entrance ends after you submit.',
            textAlign: TextAlign.center,
            style: GeoText.note,
          ),
        ],
      ),
    );
  }
}
