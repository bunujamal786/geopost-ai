import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../app/session.dart';
import '../../data/demo_data.dart';
import '../../data/house_repository.dart';
import '../../data/household_repository.dart';
import '../../photos/photo_capture.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';
import '../../widgets/geopost_widgets.dart';
import 'home_widgets.dart';
import 'house_load_view.dart';
import 'house_pin_animation.dart';

/// One house per account in the pilot (owner decision, r4). When false,
/// Home hides "Register another house"; the code and the route
/// (`/register/gps?new=1`) stay so it can be turned back on.
const kAllowMultipleHouses = false;

/// Home (docs/design/screens/Home.dc.html).
class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.repo,
    this.household,
    this.session,
    this.photos,
    this.clock = DateTime.now,
    this.allowMultipleHouses = kAllowMultipleHouses,
  });

  /// Shows "Register another house" (see [kAllowMultipleHouses]).
  final bool allowMultipleHouses;

  final HouseRepository repo;

  /// Optional: gives the live member count for the Household tile.
  final HouseholdRepository? household;

  /// Optional: the signed-in person's name (Settings > Profile details).
  final AppSession? session;

  /// Optional: this session's house photos ("Add gate photo" when none).
  final SessionPhotos? photos;
  final DateTime Function() clock;

  static const addGatePhoto = 'Add gate photo';
  static const photoRow = 'Gate photo & landmarks';

  static const _weekdays = [
    'MONDAY', 'TUESDAY', 'WEDNESDAY', 'THURSDAY', 'FRIDAY', 'SATURDAY', 'SUNDAY',
  ];
  static const _months = [
    'JANUARY', 'FEBRUARY', 'MARCH', 'APRIL', 'MAY', 'JUNE', 'JULY', 'AUGUST',
    'SEPTEMBER', 'OCTOBER', 'NOVEMBER', 'DECEMBER',
  ];

  /// "TUESDAY, 17 NOVEMBER"
  static String dateLine(DateTime d) =>
      '${_weekdays[d.weekday - 1]}, ${d.day} ${_months[d.month - 1]}';

  static String _people(int n) => n == 1 ? 'Only you' : '$n people';

  static String greeting(DateTime d) => d.hour < 12
      ? 'Good morning'
      : d.hour < 17
      ? 'Good afternoon'
      : 'Good evening';

  @override
  Widget build(BuildContext context) {
    // Server mode (A2): loading / Try again until the house is here.
    return HouseLoadGate(repo: repo, builder: _home);
  }

  Widget _home(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([repo, ?household, ?session, ?photos]),
      builder: (context, _) {
        final now = clock();
        final house = repo.house;
        final unread = repo.unreadCount;
        return ScreenScaffold(
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              RoundIconButton(
                icon: Icons.notifications_none,
                label: unread == 0
                    ? 'Notifications'
                    : 'Notifications, $unread unread',
                badge: unread > 0,
                onPressed: () => context.go(AppRoutes.notifications),
              ),
              const SizedBox(width: 8),
              _AccountAvatar(
                initials: session?.userInitials ?? DemoResident.initials,
                onPressed: () => context.go(AppRoutes.settings),
              ),
            ],
          ),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(dateLine(now), style: GeoText.eyebrow),
              const SizedBox(height: 8),
              Semantics(
                header: true,
                child: Text(
                  '${greeting(now)}, ${session?.userFirstName ?? DemoResident.firstName}',
                  style: GeoText.headline,
                ),
              ),
              const SizedBox(height: 20),
              _HouseCard(
                house: house,
                onOpen: () => context.go(AppRoutes.houseId),
                hasGatePhoto: photos?.gate != null,
                onPhotos: () => context.go(AppRoutes.photo),
              ),
              const SizedBox(height: 12),
              _TileGrid(
                tiles: [
                  _TileData(
                    icon: Icons.ios_share,
                    label: 'Share ID',
                    sub: 'Temporary access',
                    onTap: () => context.go(AppRoutes.share),
                  ),
                  _TileData(
                    icon: Icons.group_outlined,
                    label: 'Household',
                    sub: _people(household?.members.length ?? house.householdCount),
                    onTap: () => context.go(AppRoutes.household),
                  ),
                  _TileData(
                    icon: Icons.schedule,
                    label: 'Activity',
                    sub: house.activeLinks == 1
                        ? '1 active link'
                        : '${house.activeLinks} active links',
                    onTap: () => context.go(AppRoutes.activity),
                  ),
                  // A member with "ID only" access has no entrance to show.
                  if (house.showsEntrance)
                    _TileData(
                      icon: Icons.navigation_outlined,
                      label: 'Navigate',
                      sub: 'To your entrance',
                      onTap: () => context.go(AppRoutes.navigate),
                    ),
                ],
              ),
              if (allowMultipleHouses) ...[
                const SizedBox(height: 12),
                _RegisterAnotherHouse(
                  onPressed: () => context.push('${AppRoutes.regGps}?new=1'),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _AccountAvatar extends StatelessWidget {
  const _AccountAvatar({required this.initials, required this.onPressed});

  final String initials;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Your account',
      excludeSemantics: true,
      onTap: onPressed,
      child: Material(
        color: GeoColors.sand,
        shape: const CircleBorder(side: BorderSide(color: GeoColors.stone)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox.square(
            dimension: GeoSizes.minTouchTarget,
            child: Center(
              child: Text(initials, style: GeoText.serifSmall),
            ),
          ),
        ),
      ),
    );
  }
}

class _HouseCard extends StatelessWidget {
  const _HouseCard({
    required this.house,
    required this.onOpen,
    required this.hasGatePhoto,
    required this.onPhotos,
  });

  final HouseSummary house;
  final VoidCallback onOpen;

  /// r7: "Add gate photo" shows until the house has a gate photo.
  final bool hasGatePhoto;
  final VoidCallback onPhotos;

  @override
  Widget build(BuildContext context) {
    // One card: the house part opens the ID card; below it, separate 48 px
    // buttons for Photo and landmarks (r7: easy to find, not only under
    // More options).
    return Material(
      color: GeoColors.card,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(GeoRadii.card),
        side: const BorderSide(color: GeoColors.stone),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _houseSection(),
          // A member with "ID only" access sees no photos.
          if (house.showsEntrance) ...[
          const Divider(height: 1, color: GeoColors.stone),
          if (!hasGatePhoto)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: OutlinePillButton(
                key: const ValueKey('home-add-gate-photo'),
                label: HomeScreen.addGatePhoto,
                icon: Icons.add_a_photo_outlined,
                onPressed: onPhotos,
              ),
            ),
          InkWell(
            key: const ValueKey('home-photo-row'),
            onTap: onPhotos,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: GeoSizes.minTouchTarget),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                child: Row(
                  children: [
                    const Icon(Icons.photo_camera_outlined, size: 20, color: GeoColors.text),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(HomeScreen.photoRow, style: GeoText.label.copyWith(fontSize: 14.5)),
                    ),
                    const Icon(Icons.chevron_right, color: GeoColors.grey),
                  ],
                ),
              ),
            ),
          ),
          ],
        ],
      ),
    );
  }

  Widget _houseSection() {
    return GeoCard(
      padding: const EdgeInsets.all(20),
      onTap: onOpen,
      flat: true,
      semanticLabel:
          'Your house, ${house.name}, ${house.shortAddress}. '
          '${house.reviewedByPilotTeam ? 'Verified: reviewed by the pilot team, not proof of ownership. ' : ''}'
          'House ID ${house.houseId}. Open ID card',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('YOUR HOUSE', style: GeoText.eyebrow),
              const SizedBox(width: 8),
              // The badge may wrap on a small phone instead of overflowing.
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: house.reviewedByPilotTeam
                      ? const VerifiedChip()
                      : const PendingChip(),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(house.name, style: GeoText.title),
                    const SizedBox(height: 4),
                    Text(
                      house.shortAddress,
                      style: GeoText.bodyGrey.copyWith(fontSize: 14, height: 1.4),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              // Decorative; beside the text so it never covers the name or
              // the badge, even on a small phone.
              const HousePinAnimation(key: ValueKey('house-pin-animation')),
            ],
          ),
          const SizedBox(height: 16),
          const DashedDivider(),
          const SizedBox(height: 14),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Text(house.houseId, style: GeoText.houseId.copyWith(fontSize: 15)),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Open ID card',
                    style: GeoText.label.copyWith(fontSize: 13.5),
                  ),
                  const SizedBox(width: 6),
                  const Icon(Icons.arrow_forward, size: 16, color: GeoColors.text),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TileData {
  const _TileData({
    required this.icon,
    required this.label,
    required this.sub,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String sub;
  final VoidCallback onTap;
}

class _TileGrid extends StatelessWidget {
  const _TileGrid({required this.tiles});

  final List<_TileData> tiles;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < tiles.length; i += 2) {
      if (i > 0) rows.add(const SizedBox(height: 12));
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _Tile(tiles[i])),
              const SizedBox(width: 12),
              Expanded(
                child: i + 1 < tiles.length
                    ? _Tile(tiles[i + 1])
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      );
    }
    return Column(children: rows);
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.data);

  final _TileData data;

  @override
  Widget build(BuildContext context) {
    return GeoCard(
      radius: GeoRadii.tile,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      onTap: data.onTap,
      semanticLabel: '${data.label}. ${data.sub}',
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 62),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Icon(data.icon, size: 20, color: GeoColors.text),
            const SizedBox(height: 10),
            Text(data.label, style: GeoText.label.copyWith(fontSize: 14.5)),
            const SizedBox(height: 1),
            Text(data.sub, style: GeoText.note.copyWith(fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

class _RegisterAnotherHouse extends StatelessWidget {
  const _RegisterAnotherHouse({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Register another house',
      excludeSemantics: true,
      onTap: onPressed,
      child: DashedBorder(
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(GeoRadii.tile),
            onTap: onPressed,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: GeoSizes.buttonHeight),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.add, size: 16, color: GeoColors.dashedText),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'Register another house',
                      style: GeoText.label.copyWith(
                        fontSize: 14,
                        color: GeoColors.dashedText,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
