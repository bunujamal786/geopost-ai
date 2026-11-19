import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';
import '../../widgets/geopost_widgets.dart';
import '../home/home_widgets.dart';

/// Location blocked (docs/design/screens/GpsDenied.dc.html). Offers phone
/// settings or a hand-placed pin, which is marked resident-placed.
class GpsDeniedScreen extends StatelessWidget {
  const GpsDeniedScreen({super.key, required this.openSettings});

  /// Opens the app's system settings page (geolocator in the app; fake in tests).
  final Future<void> Function() openSettings;

  static const steps = [
    'Open your phone Settings, then GEOPOST.',
    'Tap Location and choose “While using the app”.',
    'Turn on Precise location, then come back and retry.',
  ];

  @override
  Widget build(BuildContext context) {
    return ScreenScaffold(
      onBack: () =>
          context.canPop() ? context.pop() : context.go(AppRoutes.regGps),
      fillViewport: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Icon(Icons.location_off_outlined, size: 36, color: GeoColors.text),
          const SizedBox(height: 14),
          Semantics(
            header: true,
            child: Text(
              'Location is turned off',
              style: GeoText.headline.copyWith(fontSize: 34),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            "GEOPOST needs your phone's location only while you register, to "
            'take a GPS reading at your entrance.',
            style: GeoText.bodyGrey.copyWith(fontSize: 14.5),
          ),
          const SizedBox(height: 18),
          GeoCard(
            radius: GeoRadii.tile,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Column(
              children: [
                for (var i = 0; i < steps.length; i++) ...[
                  if (i > 0) const Divider(color: Color(0xFFEEE9DF)),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: MergeSemantics(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${i + 1}', style: GeoText.label.copyWith(fontSize: 15)),
                          const SizedBox(width: 12),
                          Expanded(child: Text(steps[i], style: GeoText.body.copyWith(fontSize: 14.5))),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          const LockNote(
            'Prefer not to share GPS? You can place the entrance pin by hand. '
            'It will be marked as resident-placed.',
          ),
          const Spacer(),
          const SizedBox(height: 16),
          PrimaryPillButton(
            label: 'Open phone settings',
            onPressed: () => openSettings(),
          ),
          const SizedBox(height: 12),
          OutlinePillButton(
            label: 'Place pin manually',
            onPressed: () => context.push(AppRoutes.regPin),
          ),
        ],
      ),
    );
  }
}
