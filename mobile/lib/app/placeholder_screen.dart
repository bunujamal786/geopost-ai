import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../theme/geopost_text.dart';
import '../theme/geopost_tokens.dart';
import '../widgets/geopost_widgets.dart';
import 'routes.dart';

/// Stand-in for a designed screen that a later build step replaces. It names
/// the design file and links to the screens the design links to, so every
/// route can be reached and checked before the real screen exists.
class PlaceholderScreen extends StatelessWidget {
  const PlaceholderScreen({super.key, required this.spec});

  final ScreenSpec spec;

  @override
  Widget build(BuildContext context) {
    final canPop = context.canPop();
    return ScreenScaffold(
      onBack: canPop ? () => context.pop() : null,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'PLACEHOLDER · BUILT IN STEP ${spec.step}',
            style: GeoText.eyebrow,
          ),
          const SizedBox(height: 8),
          Semantics(
            header: true,
            child: Text(spec.title, style: GeoText.headline),
          ),
          const SizedBox(height: 10),
          Text(
            'Design: docs/design/screens/${spec.name}.dc.html',
            style: GeoText.bodyGrey,
          ),
          if (spec.links.isNotEmpty) ...[
            const SizedBox(height: 24),
            Text('GOES TO', style: GeoText.eyebrow),
            const SizedBox(height: 12),
            for (final name in spec.links) ...[
              OutlinePillButton(
                label: screenByName(name).title,
                semanticLabel: 'Go to ${screenByName(name).title}',
                onPressed: () => context.go(screenByName(name).path),
              ),
              const SizedBox(height: 12),
            ],
          ],
        ],
      ),
    );
  }
}

/// Debug-only list of every route (not registered in release builds).
class DevScreenIndex extends StatelessWidget {
  const DevScreenIndex({super.key});

  @override
  Widget build(BuildContext context) {
    return ScreenScaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('DEBUG BUILD ONLY', style: GeoText.eyebrow),
          const SizedBox(height: 8),
          Text('All screens', style: GeoText.headline),
          const SizedBox(height: 16),
          for (final spec in appScreens)
            ListTile(
              contentPadding: EdgeInsets.zero,
              minTileHeight: GeoSizes.minTouchTarget,
              title: Text(spec.title, style: GeoText.button),
              subtitle: Text(
                '${spec.path} · step ${spec.step}',
                style: GeoText.note,
              ),
              trailing: const Icon(Icons.chevron_right, color: GeoColors.grey),
              onTap: () => context.go(spec.path),
            ),
        ],
      ),
    );
  }
}
