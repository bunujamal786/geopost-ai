import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../data/demo_data.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';
import '../../widgets/geopost_widgets.dart';
import '../home/home_screen.dart';
import '../home/home_widgets.dart';

/// Home before the house is registered (docs/design/screens/HomeNew.dc.html).
/// No bottom tab bar (FLOW.md); Settings opens from the avatar.
class HomeNewScreen extends StatelessWidget {
  const HomeNewScreen({super.key, this.clock = DateTime.now});

  final DateTime Function() clock;

  /// FLOW.md order: GPS -> entrance pin -> details and House ID.
  static const steps = [
    'Take a GPS reading at your gate',
    'Place the entrance pin on the map',
    'Add house details and get your House ID',
  ];

  @override
  Widget build(BuildContext context) {
    final now = clock();
    return ScreenScaffold(
      fillViewport: true,
      trailing: Semantics(
        button: true,
        label: 'Your account',
        excludeSemantics: true,
        onTap: () => context.push(AppRoutes.account),
        child: Material(
          color: GeoColors.sand,
          shape: const CircleBorder(side: BorderSide(color: GeoColors.stone)),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => context.push(AppRoutes.account),
            child: SizedBox.square(
              dimension: GeoSizes.minTouchTarget,
              child: Center(
                child: Text(DemoResident.initials, style: GeoText.serifSmall),
              ),
            ),
          ),
        ),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(HomeScreen.dateLine(now), style: GeoText.eyebrow),
          const SizedBox(height: 8),
          Semantics(
            header: true,
            child: Text(
              'Welcome, ${DemoResident.firstName}',
              style: GeoText.headline,
            ),
          ),
          const SizedBox(height: 20),
          GeoCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('STEP 1 OF 2', style: GeoText.eyebrow),
                const SizedBox(height: 8),
                Text('Register your home first', style: GeoText.title.copyWith(fontSize: 28)),
                const SizedBox(height: 8),
                Text(
                  'You get a House ID. After that you can add your family and '
                  'share the ID.',
                  style: GeoText.bodyGrey.copyWith(fontSize: 14.5),
                ),
                const SizedBox(height: 16),
                const DashedDivider(),
                const SizedBox(height: 14),
                for (var i = 0; i < steps.length; i++) ...[
                  if (i > 0) const SizedBox(height: 10),
                  MergeSemantics(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 26,
                          height: 26,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: GeoColors.ink, width: 1.5),
                          ),
                          child: Text('${i + 1}', style: GeoText.label),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(steps[i], style: GeoText.body.copyWith(fontSize: 14.5)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const Spacer(),
          const SizedBox(height: 20),
          PrimaryPillButton(
            label: 'Register your home',
            onPressed: () => context.push('${AppRoutes.regGps}?new=1'),
          ),
        ],
      ),
    );
  }
}
