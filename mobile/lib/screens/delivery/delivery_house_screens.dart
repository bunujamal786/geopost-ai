import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../app/session.dart';
import '../../data/delivery_repository.dart';
import '../../data/demo_data.dart';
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
    this.googleMapBuilder = buildGoogleMarkersMap,
    this.clock = DateTime.now,
  });

  final String jobId;
  final DeliveryRepository delivery;
  final HouseholdRepository household;
  final AppSession session;
  final UrlOpener openUrl;
  final MapProvider mapProvider;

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
                            'DELIVERY $position OF ${jobs.length} · ${job.kind.toUpperCase()}',
                            style: GeoText.eyebrow,
                          ),
                        ),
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
                      '${job.houseId} · ${roundedDistance(meters)} away · ${etaMinutes(meters)}',
                      style: GeoText.bodyGrey.copyWith(fontSize: 14),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        const Icon(Icons.place_outlined, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Near ${job.landmark}',
                            style: GeoText.body.copyWith(fontSize: 14),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const Icon(Icons.check_circle_outline, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Entrance confirmed by the resident',
                            style: GeoText.body.copyWith(fontSize: 14),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (allowed)
                      PrimaryPillButton(
                        label: 'Start navigation',
                        icon: Icons.navigation_outlined,
                        loading: _opening,
                        onPressed: () => _startNavigation(job),
                      )
                    else ...[
                      PrimaryPillButton(
                        label: 'Show on map',
                        icon: Icons.map_outlined,
                        onPressed: () => _fitBoth(job),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'The resident has not allowed directions in a maps app. Use the map here.',
                        style: GeoText.note,
                      ),
                    ],
                    const SizedBox(height: 12),
                    OutlinePillButton(
                      label: 'Mark delivered',
                      onPressed: () => context.push(AppRoutes.proof(job.id)),
                    ),
                    Center(
                      child: TextButton(
                        onPressed: () =>
                            context.push(AppRoutes.deliveryFailed(job.id)),
                        child: const Text('Report a problem'),
                      ),
                    ),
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

/// Confirm the handover (docs/design/screens/Proof.dc.html).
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

  /// Proof photo: phone camera, kept in memory for this session only.
  final PhotoCapture camera;
  final SessionPhotos photos;

  @override
  State<ProofScreen> createState() => _ProofScreenState();
}

class _ProofScreenState extends State<ProofScreen> {
  HandoverMethod _method = HandoverMethod.code;
  final _code = TextEditingController();
  final _neighbour = TextEditingController();

  @override
  void initState() {
    super.initState();
    _code.addListener(() => setState(() {}));
    _neighbour.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _code.dispose();
    _neighbour.dispose();
    super.dispose();
  }

  bool get _ready => switch (_method) {
    HandoverMethod.code => _code.text.length == 4,
    HandoverMethod.photo => true,
    HandoverMethod.neighbour => _neighbour.text.trim().isNotEmpty,
  };

  bool _taking = false;

  Future<void> _takePhoto() async {
    if (_taking) return;
    setState(() => _taking = true);
    try {
      final result = await widget.camera.take();
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
      switch (result) {
        case PhotoTaken(:final bytes):
          setState(() => widget.photos.setProof(widget.jobId, bytes));
        case PhotoCancelled():
          messenger.showSnackBar(
            const SnackBar(content: Text(PhotoCopy.cancelled)),
          );
        case PhotoFailed():
          messenger.showSnackBar(
            const SnackBar(content: Text(PhotoCopy.failed)),
          );
        case PhotoUnsupported():
          messenger.showSnackBar(
            const SnackBar(content: Text(PhotoCopy.unsupported)),
          );
      }
    } finally {
      if (mounted) setState(() => _taking = false);
    }
  }

  Future<void> _complete() async {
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
          Text(
            'Choose how you handed over the parcel.',
            style: GeoText.bodyGrey.copyWith(fontSize: 14.5),
          ),
          const SizedBox(height: 14),
          Semantics(
            label: 'Handover method',
            container: true,
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final m in HandoverMethod.values) ...[
                    if (m != HandoverMethod.code) const SizedBox(width: 8),
                    Expanded(
                      child: ChoicePill(
                        label: switch (m) {
                          HandoverMethod.code => 'Code',
                          HandoverMethod.photo => 'Photo',
                          HandoverMethod.neighbour => 'Neighbour',
                        },
                        selected: _method == m,
                        onSelected: () => setState(() => _method = m),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          switch (_method) {
            HandoverMethod.code => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Ask for the 4-digit code',
                  style: GeoText.label.copyWith(fontSize: 15),
                ),
                Text(
                  'The recipient sees it in their GEOPOST app or by text. (Demo: any 4 digits.)',
                  style: GeoText.note,
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _code,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(4),
                  ],
                  style: GeoText.input.copyWith(fontSize: 22, letterSpacing: 8),
                  decoration: const InputDecoration(
                    labelText: '4-digit delivery code',
                  ),
                ),
              ],
            ),
            HandoverMethod.photo => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Photograph the parcel at the door',
                  style: GeoText.label.copyWith(fontSize: 15),
                ),
                Text(
                  'Show the parcel only. Keep people and number plates out of the frame.',
                  style: GeoText.note,
                ),
                const SizedBox(height: 8),
                if (widget.photos.proofFor(widget.jobId) case final proof?) ...[
                  ExcludeSemantics(
                    child: ClipRRect(
                      key: const ValueKey('proof-photo'),
                      borderRadius: BorderRadius.circular(12),
                      child: Image.memory(
                        proof,
                        height: 120,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(PhotoCopy.sessionOnly, style: GeoText.note),
                  const SizedBox(height: 8),
                ],
                SmallOutlinePill(
                  label: widget.photos.proofFor(widget.jobId) == null
                      ? 'Take a photo'
                      : 'Retake photo',
                  icon: Icons.photo_camera_outlined,
                  onPressed: _taking ? null : _takePhoto,
                ),
              ],
            ),
            HandoverMethod.neighbour => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Left with a neighbour',
                  style: GeoText.label.copyWith(fontSize: 15),
                ),
                Text(
                  'We tell the resident where the parcel is, so nothing is lost.',
                  style: GeoText.note,
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _neighbour,
                  style: GeoText.input,
                  decoration: const InputDecoration(
                    labelText: "Neighbour's house name",
                    hintText: 'For example, Blue gate house',
                  ),
                ),
              ],
            ),
          },
          const SizedBox(height: 14),
          const LockNote(
            'Your access to this entrance ends as soon as you complete the delivery.',
          ),
          const Spacer(),
          const SizedBox(height: 16),
          PrimaryPillButton(
            label: 'Complete delivery',
            onPressed: _ready ? _complete : null,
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
