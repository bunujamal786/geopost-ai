import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../data/registration_repository.dart';
import '../../location/location_capture.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';
import '../../widgets/geopost_widgets.dart';
import '../home/home_widgets.dart';
import 'reg_widgets.dart';

/// Step 1 of 4: GPS readings (docs/design/screens/RegGps.dc.html). Uses the
/// existing LocationCaptureService (best reading from a 15 s stream). The
/// inside reading and the entrance reading are kept separately.
class RegGpsScreen extends StatefulWidget {
  const RegGpsScreen({
    super.key,
    required this.registration,
    required this.locationService,
    this.startNew = false,
    this.editing = false,
  });

  final RegistrationRepository registration;
  final LocationCaptureService locationService;

  /// Start a fresh draft (from HomeNew / "Register another house").
  final bool startNew;

  /// Opened from Review: Continue returns to Review.
  final bool editing;

  @override
  State<RegGpsScreen> createState() => _RegGpsScreenState();
}

enum _Kind { inside, entrance }

class _RegGpsScreenState extends State<RegGpsScreen> {
  _Kind? _busy;
  String? _error;

  RegistrationDraft get _draft => widget.registration.draft;

  @override
  void initState() {
    super.initState();
    if (widget.startNew) widget.registration.reset();
  }

  Future<void> _capture(_Kind kind) async {
    if (_busy != null) return;
    setState(() {
      _busy = kind;
      _error = null;
    });
    try {
      final reading = await widget.locationService.capture();
      widget.registration.update((d) {
        if (kind == _Kind.inside) {
          d.insideReading = reading;
        } else {
          d.entranceReading = reading;
        }
      });
    } on LocationCaptureException catch (e) {
      if (!mounted) return;
      final blocked = switch (e.failure) {
        LocationCaptureFailure.serviceDisabled ||
        LocationCaptureFailure.permissionDenied ||
        LocationCaptureFailure.permissionDeniedForever ||
        LocationCaptureFailure.approximateOnly => true,
        _ => false,
      };
      if (blocked) {
        context.push(AppRoutes.gpsDenied);
      } else {
        setState(() => _error = e.message);
      }
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  void _continue() {
    if (widget.editing && context.canPop()) {
      context.pop();
    } else {
      context.push(AppRoutes.regPin);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.registration,
      builder: (context, _) => ScreenScaffold(
        onBack: () => context.canPop()
            ? context.pop()
            : context.go(AppRoutes.homeNew),
        backLabel: 'Back',
        fillViewport: true,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const StepEyebrow(step: 1, name: 'GPS'),
            const SizedBox(height: 8),
            Semantics(
              header: true,
              child: Text(
                'Take two GPS readings',
                style: GeoText.headline.copyWith(fontSize: 34),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'One inside the house, one at your entrance. Phone GPS is less '
              'accurate indoors.',
              style: GeoText.bodyGrey.copyWith(fontSize: 14.5),
            ),
            const SizedBox(height: 18),
            _ReadingCard(
              title: 'Inside the house',
              idle: 'Stand inside, near a window',
              reading: _draft.insideReading,
              busy: _busy == _Kind.inside,
              enabled: _busy == null,
              captureLabel: 'Capture inside reading',
              onCapture: () => _capture(_Kind.inside),
            ),
            const SizedBox(height: 12),
            _ReadingCard(
              title: 'At the entrance',
              idle: 'Stand at your gate, outdoors',
              reading: _draft.entranceReading,
              busy: _busy == _Kind.entrance,
              enabled: _busy == null,
              captureLabel: 'Capture entrance reading',
              onCapture: () => _capture(_Kind.entrance),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: GeoText.note.copyWith(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => context.push(AppRoutes.regPin),
                  child: const Text('Place the pin by hand instead'),
                ),
              ),
            ],
            const SizedBox(height: 14),
            Text(
              'Accuracy: ≤5 m Excellent · ≤10 m Good · ≤20 m Moderate · '
              'over 20 m Poor',
              style: GeoText.note.copyWith(fontSize: 12),
            ),
            const SizedBox(height: 12),
            const LockNote(
              'Readings only help place your pin. You confirm the final '
              'entrance yourself on the next step.',
            ),
            const Spacer(),
            const SizedBox(height: 16),
            PrimaryPillButton(
              label: 'Continue',
              onPressed: _draft.entranceReading == null || _busy != null
                  ? null
                  : _continue,
            ),
          ],
        ),
      ),
    );
  }
}

class _ReadingCard extends StatelessWidget {
  const _ReadingCard({
    required this.title,
    required this.idle,
    required this.reading,
    required this.busy,
    required this.enabled,
    required this.captureLabel,
    required this.onCapture,
  });

  final String title;
  final String idle;
  final LocationReading? reading;
  final bool busy;
  final bool enabled;
  final String captureLabel;
  final VoidCallback onCapture;

  @override
  Widget build(BuildContext context) {
    final r = reading;
    final poor =
        r != null && gpsAccuracyStatus(r.accuracyMeters) == GpsAccuracyStatus.poor;
    final status = busy
        ? 'Reading GPS… keep still (up to 15 s)'
        : r == null
        ? idle
        : capturedLine(r);
    final button = r == null
        ? captureLabel
        : poor
        ? 'Retry for better accuracy (over 20 m)'
        : 'Retry reading';
    return GeoCard(
      radius: GeoRadii.tile,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(title, style: GeoText.label.copyWith(fontSize: 15)),
              ),
              if (r != null && !busy) AccuracyChip(reading: r),
            ],
          ),
          const SizedBox(height: 4),
          Semantics(
            liveRegion: true,
            child: Text(status, style: GeoText.note.copyWith(fontSize: 13)),
          ),
          if (poor && !busy) ...[
            const SizedBox(height: 4),
            Text(
              'Poor: over 20 m. Move to an open spot and retry.',
              style: GeoText.note.copyWith(color: const Color(0xFF6B4A1F)),
            ),
          ],
          const SizedBox(height: 10),
          OutlinePillButton(
            label: busy ? 'Reading GPS…' : button,
            loading: busy,
            icon: Icons.gps_fixed,
            onPressed: enabled ? onCapture : null,
          ),
        ],
      ),
    );
  }
}
