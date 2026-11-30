import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../app/routes.dart';
import '../../data/house_repository.dart';
import '../../data/registration_repository.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';
import '../../widgets/geopost_widgets.dart';
import 'home_widgets.dart';
import 'house_load_view.dart';

/// Digital House ID card (docs/design/screens/Main.dc.html).
///
/// The QR encodes [HouseSummary.qrToken] only: no coordinates, address,
/// name or House ID.
class HouseIdScreen extends StatelessWidget {
  const HouseIdScreen({super.key, required this.repo, required this.registration});

  final HouseRepository repo;

  /// Used for the owner's "Edit house details" and "Move entrance pin".
  final RegistrationRepository registration;

  static const editSaved =
      'Changes saved. Your house is pending verification again.';

  static const qrSemanticLabel =
      'QR code for this house. It holds a secure token only.';

  Future<void> _copyId(BuildContext context, String id) async {
    await Clipboard.setData(ClipboardData(text: id));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('House ID copied.')));
  }

  /// Owner only. Opens the registration screen in edit mode with the
  /// current values; on save the house goes back to pending verification.
  Future<void> _editHouse(BuildContext context, String route) async {
    registration.startHouseEdit(repo.house);
    final saved = await context.push<bool>('$route?edit=house');
    if (saved != true) {
      registration.reset(); // cancelled: nothing changes
      return;
    }
    String message = editSaved;
    try {
      await registration.saveHouseEdit();
    } on RegistrationException catch (e) {
      message = e.message; // server mode (A2): nothing changed on the server
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _moreOptions(BuildContext context, String id) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: GeoColors.card,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (repo.viewerIsOwner) ...[
              ListTile(
                minTileHeight: 56,
                leading: const Icon(Icons.edit_outlined),
                title: Text('Edit house details', style: GeoText.button),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _editHouse(context, AppRoutes.regAddress);
                },
              ),
              ListTile(
                minTileHeight: 56,
                leading: const Icon(Icons.edit_location_alt_outlined),
                title: Text('Move entrance pin', style: GeoText.button),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _editHouse(context, AppRoutes.regPin);
                },
              ),
            ],
            if (repo.house.showsEntrance)
              ListTile(
                minTileHeight: 56,
                leading: const Icon(Icons.photo_camera_outlined),
                title: Text('Photo and landmarks', style: GeoText.button),
                onTap: () {
                  Navigator.pop(sheetContext);
                  context.go(AppRoutes.photo);
                },
              ),
            ListTile(
              minTileHeight: 56,
              leading: const Icon(Icons.report_outlined),
              title: Text('Report a wrong location', style: GeoText.button),
              onTap: () {
                Navigator.pop(sheetContext);
                context.go(AppRoutes.reportWrong);
              },
            ),
            ListTile(
              minTileHeight: 56,
              leading: const Icon(Icons.copy),
              title: Text('Copy House ID', style: GeoText.button),
              onTap: () {
                Navigator.pop(sheetContext);
                _copyId(context, id);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Server mode (A2): loading / Try again until the house is here.
    return HouseLoadGate(repo: repo, builder: _houseId);
  }

  Widget _houseId(BuildContext context) {
    return ListenableBuilder(
      listenable: repo,
      builder: (context, _) {
        final house = repo.house;
        return Scaffold(
          backgroundColor: GeoColors.paper,
          body: SafeArea(
            child: FillViewportScroll(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      _HouseholdPill(
                        onPressed: () => context.go(AppRoutes.household),
                      ),
                      const Spacer(),
                      RoundIconButton(
                        icon: Icons.more_horiz,
                        label: 'More options',
                        onPressed: () => _moreOptions(context, house.houseId),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _IdCard(house: house, onCopy: () => _copyId(context, house.houseId)),
                  const Spacer(),
                  const SizedBox(height: 20),
                  PrimaryPillButton(
                    label: 'Share securely',
                    icon: Icons.ios_share,
                    onPressed: () => context.go(AppRoutes.share),
                  ),
                  if (house.showsEntrance) ...[
                    const SizedBox(height: 12),
                    OutlinePillButton(
                      label: 'Navigate',
                      icon: Icons.navigation_outlined,
                      onPressed: () => context.go(AppRoutes.navigate),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _HouseholdPill extends StatelessWidget {
  const _HouseholdPill({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: const Icon(Icons.group_outlined, size: 18),
      label: const Text('Household'),
      style: OutlinedButton.styleFrom(
        backgroundColor: GeoColors.card,
        foregroundColor: GeoColors.text,
        minimumSize: const Size(GeoSizes.minTouchTarget, GeoSizes.minTouchTarget),
        padding: const EdgeInsets.fromLTRB(14, 0, 16, 0),
        side: const BorderSide(color: GeoColors.stone),
        textStyle: GeoText.label,
      ),
    );
  }
}

class _IdCard extends StatelessWidget {
  const _IdCard({required this.house, required this.onCopy});

  final HouseSummary house;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    return GeoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: WordmarkDot(),
                ),
              ),
              house.reviewedByPilotTeam ? const VerifiedChip() : const PendingChip(),
            ],
          ),
          const SizedBox(height: 24),
          Text('DIGITAL HOUSE ID', style: GeoText.eyebrow),
          const SizedBox(height: 8),
          Semantics(
            header: true,
            child: Text(
              house.name,
              style: GeoText.display.copyWith(fontSize: 44, height: 1.05),
            ),
          ),
          const SizedBox(height: 10),
          Text(house.fullAddress, style: GeoText.bodyGrey.copyWith(height: 1.45)),
          const SizedBox(height: 22),
          const DashedDivider(),
          const SizedBox(height: 22),
          // Members get no QR token from the server (owner view only).
          if (house.qrToken.isNotEmpty)
          Center(
            child: Builder(
              builder: (context) {
                // Screen gutter (20) + card padding (24) + border, each side.
                // (A LayoutBuilder can't sit inside the IntrinsicHeight of
                // FillViewportScroll.)
                final available = MediaQuery.sizeOf(context).width - 2 * (20 + 24 + 1);
                final tile = math.min(188.0, math.max(120.0, available));
                return Container(
                  width: tile,
                  height: tile,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: GeoColors.card,
                    borderRadius: BorderRadius.circular(GeoRadii.tile),
                    border: Border.all(color: GeoColors.stone),
                  ),
                  child: HouseQr(token: house.qrToken),
                );
              },
            ),
          ),
          const SizedBox(height: 10),
          Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    house.houseId,
                    style: GeoText.houseId,
                    semanticsLabel: 'House ID ${house.houseId}',
                  ),
                ),
                IconButton(
                  onPressed: onCopy,
                  tooltip: 'Copy Digital House ID',
                  icon: const Icon(Icons.copy, size: 18),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 280),
              child: const LockNote(
                'QR holds a secure token only. Coordinates are never in the code.',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The House ID QR. It only ever receives the opaque token.
class HouseQr extends StatelessWidget {
  const HouseQr({super.key, required this.token});

  /// Opaque token from the repository: no coordinates, address, name or ID.
  final String token;

  @override
  Widget build(BuildContext context) {
    return QrImageView(
      data: token,
      padding: EdgeInsets.zero,
      errorCorrectionLevel: QrErrorCorrectLevel.M,
      semanticsLabel: HouseIdScreen.qrSemanticLabel,
      eyeStyle: const QrEyeStyle(
        eyeShape: QrEyeShape.square,
        color: GeoColors.ink,
      ),
      dataModuleStyle: const QrDataModuleStyle(
        dataModuleShape: QrDataModuleShape.square,
        color: GeoColors.ink,
      ),
    );
  }
}
