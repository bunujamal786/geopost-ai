import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../data/household_repository.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';
import '../../widgets/geopost_widgets.dart';
import '../home/home_widgets.dart';

/// Access activity (docs/design/screens/Activity.dc.html): who opened the
/// House ID or entrance, including "Navigation started" hand-offs, and a way
/// to revoke links. Coordinates are never shown.
class ActivityScreen extends StatelessWidget {
  const ActivityScreen({super.key, required this.household});

  final HouseholdRepository household;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: household,
      builder: (context, _) {
        final links = household.activeLinks;
        final events = household.events;
        final days = <String>{for (final e in events) e.day}.toList();
        return ScreenScaffold(
          onBack: () => context.canPop() ? context.pop() : context.go(AppRoutes.household),
          backLabel: 'Back to household',
          fillViewport: true,
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(header: true, child: Text('Access activity', style: GeoText.headline.copyWith(fontSize: 36))),
              const SizedBox(height: 6),
              Text(
                'See who opened your house ID or entrance, and cut off access any time.',
                style: GeoText.bodyGrey.copyWith(fontSize: 14.5),
              ),
              const SizedBox(height: 16),
              GeoCard(
                radius: GeoRadii.tile,
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        liveRegion: true,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              links.isEmpty ? 'No active links' : '${links.length} active link${links.length == 1 ? '' : 's'}',
                              style: GeoText.label.copyWith(fontSize: 15),
                            ),
                            if (links.isNotEmpty) Text(links.first, style: GeoText.note),
                          ],
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: links.isEmpty ? null : household.revokeAllLinks,
                      child: Text(links.isEmpty ? 'Revoked' : 'Revoke all'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              if (events.isEmpty)
                Text('Nothing yet. When someone opens your House ID or entrance, it shows here.', style: GeoText.note),
              for (final day in days) ...[
                Text(day, style: GeoText.eyebrow),
                const SizedBox(height: 8),
                GeoCard(
                  radius: GeoRadii.tile,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                  child: Column(
                    children: [
                      for (final (i, e) in events.where((e) => e.day == day).indexed) ...[
                        if (i > 0) const Divider(color: Color(0xFFEEE9DF)),
                        _EventRow(event: e),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],
              const LockNote('Every view of your entrance is logged. Coordinates are never shown in this list.'),
              const Spacer(),
            ],
          ),
        );
      },
    );
  }
}

class _EventRow extends StatelessWidget {
  const _EventRow({required this.event});

  final AccessEvent event;

  @override
  Widget build(BuildContext context) {
    final highlight = event.kind == AccessEventKind.entranceOpened ||
        event.kind == AccessEventKind.navigationStarted ||
        event.kind == AccessEventKind.callRequested;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 8,
              height: 8,
              margin: const EdgeInsets.only(top: 6, right: 12),
              decoration: BoxDecoration(
                color: highlight ? GeoColors.verifiedFg : GeoColors.dashed,
                shape: BoxShape.circle,
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(event.title, style: GeoText.label.copyWith(fontSize: 14.5)),
                  Text('${event.time} · ${event.detail}', style: GeoText.note),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
