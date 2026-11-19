import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../data/house_repository.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';
import '../../widgets/geopost_widgets.dart';
import '../home/home_widgets.dart';

/// House ID issued (docs/design/screens/RegDone.dc.html). The new ID is
/// pending verification by the pilot team; it is not "Verified" yet.
class RegDoneScreen extends StatelessWidget {
  const RegDoneScreen({super.key, required this.houses});

  final HouseRepository houses;

  static const nextSteps = [
    'The pilot team reviews your registration.',
    'Your card gets its Verified badge.',
    'Share your ID with delivery partners, only when you choose.',
  ];

  @override
  Widget build(BuildContext context) {
    final house = houses.house;
    return PopScope(
      canPop: false,
      child: ScreenScaffold(
        fillViewport: true,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 8),
            Container(
              width: 56,
              height: 56,
              decoration: const BoxDecoration(color: GeoColors.verifiedBg, shape: BoxShape.circle),
              child: const Icon(Icons.check, color: GeoColors.verifiedFg, size: 30),
            ),
            const SizedBox(height: 16),
            Semantics(
              header: true,
              child: Text('Your House ID is ready', style: GeoText.headline.copyWith(fontSize: 36)),
            ),
            const SizedBox(height: 6),
            Text('${house.name} now has a Digital House ID.', style: GeoText.bodyGrey),
            const SizedBox(height: 18),
            GeoCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('DIGITAL HOUSE ID', style: GeoText.eyebrow),
                  const SizedBox(height: 8),
                  Text(house.houseId, style: GeoText.houseId),
                  const SizedBox(height: 12),
                  const PendingChip(),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Text('WHAT HAPPENS NEXT', style: GeoText.eyebrow),
            const SizedBox(height: 10),
            for (var i = 0; i < nextSteps.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              MergeSemantics(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${i + 1}', style: GeoText.label.copyWith(fontSize: 15)),
                    const SizedBox(width: 12),
                    Expanded(child: Text(nextSteps[i], style: GeoText.body.copyWith(fontSize: 14.5))),
                  ],
                ),
              ),
            ],
            const Spacer(),
            const SizedBox(height: 20),
            PrimaryPillButton(
              label: 'View my ID card',
              onPressed: () => context.go(AppRoutes.houseId),
            ),
            const SizedBox(height: 12),
            OutlinePillButton(
              label: 'Add household members',
              onPressed: () => context.go(AppRoutes.household),
            ),
          ],
        ),
      ),
    );
  }
}
