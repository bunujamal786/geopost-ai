import 'package:flutter/material.dart';

import '../../location/location_capture.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';

/// Registration has 4 steps (FLOW.md): GPS, entrance pin, details, review.
const registrationStepCount = 4;

/// "STEP 2 OF 4 · ENTRANCE" eyebrow with an accessible "Step 2 of 4" label
/// and a thin progress bar.
class StepEyebrow extends StatelessWidget {
  const StepEyebrow({super.key, required this.step, required this.name});

  final int step;
  final String name;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Step $step of $registrationStepCount, $name',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              for (var i = 1; i <= registrationStepCount; i++) ...[
                if (i > 1) const SizedBox(width: 4),
                Expanded(
                  child: Container(
                    height: 3,
                    decoration: BoxDecoration(
                      color: i <= step ? GeoColors.ink : GeoColors.stone,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'STEP $step OF $registrationStepCount · ${name.toUpperCase()}',
            style: GeoText.eyebrow,
          ),
        ],
      ),
    );
  }
}

/// "Captured 10:52 · ±6 m" for a reading (no coordinates).
String capturedLine(LocationReading reading) {
  final t = reading.capturedAt.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return 'Captured ${two(t.hour)}:${two(t.minute)} · '
      '±${reading.accuracyMeters.toStringAsFixed(0)} m';
}

/// Short accuracy for summaries: "±6 m".
String accuracyShort(LocationReading? reading) => reading == null
    ? 'Not taken'
    : '±${reading.accuracyMeters.toStringAsFixed(0)} m';

/// Accuracy band chip with signal bars (4 = Excellent ... 1 = Poor).
class AccuracyChip extends StatelessWidget {
  const AccuracyChip({super.key, required this.reading});

  final LocationReading reading;

  @override
  Widget build(BuildContext context) {
    final band = gpsAccuracyStatus(reading.accuracyMeters);
    final bars = switch (band) {
      GpsAccuracyStatus.excellent => 4,
      GpsAccuracyStatus.good => 3,
      GpsAccuracyStatus.moderate => 2,
      GpsAccuracyStatus.poor => 1,
    };
    final poor = band == GpsAccuracyStatus.poor;
    return Semantics(
      label: '${band.label}. Signal quality: $bars of 4',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 4, 10, 4),
        decoration: BoxDecoration(
          color: poor ? const Color(0xFFFFF4E5) : GeoColors.verifiedBg,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 1; i <= 4; i++) ...[
              Container(
                width: 3,
                height: 4.0 + i * 2.5,
                margin: const EdgeInsets.only(right: 2),
                color: i <= bars
                    ? (poor ? const Color(0xFF6B4A1F) : GeoColors.verifiedFg)
                    : GeoColors.stone,
              ),
            ],
            const SizedBox(width: 4),
            Text(
              band.label,
              style: GeoText.chip.copyWith(
                color: poor ? const Color(0xFF6B4A1F) : GeoColors.verifiedFg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
