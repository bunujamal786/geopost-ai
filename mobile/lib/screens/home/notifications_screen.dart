import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../data/house_repository.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';
import '../../widgets/geopost_widgets.dart';
import 'home_widgets.dart';

/// Notifications (docs/design/screens/Notifications.dc.html).
///
/// Deviation from the mock-up: unread dots are ink, not coral, so coral stays
/// limited to the wordmark dot and the lock icon on this screen.
class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key, required this.repo});

  final HouseRepository repo;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: repo,
      builder: (context, _) {
        final items = repo.notifications;
        final unread = repo.unreadCount;
        return ScreenScaffold(
          onBack: () => context.canPop()
              ? context.pop()
              : context.go(AppRoutes.home),
          backLabel: 'Back to home',
          fillViewport: true,
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.end,
                spacing: 12,
                runSpacing: 12,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      'Notifications',
                      style: GeoText.headline.copyWith(height: 1.05),
                    ),
                  ),
                  SmallOutlinePill(
                    label: 'Mark all read',
                    onPressed: unread == 0 ? null : repo.markAllNotificationsRead,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Semantics(
                liveRegion: true,
                child: Text(
                  unread == 0 ? 'You are all caught up.' : '$unread unread',
                  style: GeoText.bodyGrey.copyWith(fontSize: 14.5),
                ),
              ),
              const SizedBox(height: 18),
              GeoCard(
                radius: 24,
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (var i = 0; i < items.length; i++) ...[
                      if (i > 0) const Divider(color: Color(0xFFEEE9DF)),
                      _NotificationRow(item: items[i]),
                    ],
                  ],
                ),
              ),
              const Spacer(),
              const SizedBox(height: 16),
              const LockNote(
                'Alerts never include coordinates. Change what you get in Settings.',
              ),
            ],
          ),
        );
      },
    );
  }
}

class _NotificationRow extends StatelessWidget {
  const _NotificationRow({required this.item});

  final HouseNotification item;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label:
          '${item.unread ? 'Unread. ' : ''}${item.title}. ${item.body} ${item.when}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              key: item.unread ? ValueKey('unread-${item.id}') : null,
              width: 10,
              height: 10,
              margin: const EdgeInsets.only(top: 6),
              decoration: BoxDecoration(
                color: item.unread ? GeoColors.ink : Colors.transparent,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    style: GeoText.label
                        .withWeight(
                          item.unread ? FontWeight.w600 : FontWeight.w500,
                        )
                        .copyWith(fontSize: 14.5, height: 1.35),
                  ),
                  const SizedBox(height: 2),
                  Text(item.body, style: GeoText.note.copyWith(height: 1.4)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(item.when, style: GeoText.note.copyWith(fontSize: 12)),
          ],
        ),
      ),
    );
  }
}
