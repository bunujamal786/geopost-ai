import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../app/session.dart';
import '../../data/delivery_repository.dart';
import '../../data/demo_data.dart';
import '../../photos/photo_capture.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';
import '../../widgets/geopost_widgets.dart';
import 'call_resident.dart';

/// The resident's photos for a parcel. In the demo only the resident's own
/// house (Rose Cottage, same phone) has photos, taken this session on Photo
/// and landmarks; the backend links them later. Never coordinates.
({Uint8List? gate, Uint8List? house}) partnerPhotos(DeliveryJob job, SessionPhotos photos) =>
    job.houseId == demoHouse.houseId ? (gate: photos.gate, house: photos.house) : (gate: null, house: null);

/// Last 50 metres (r5 item 7): black on white, very large text for sunlight.
/// Distance and gate side are DEMO values until live position is added; no
/// coordinates are ever shown.
class LastFiftyScreen extends StatelessWidget {
  const LastFiftyScreen({
    super.key,
    required this.jobId,
    required this.delivery,
    required this.photos,
    required this.session,
    required this.calls,
  });

  final String jobId;
  final DeliveryRepository delivery;
  final SessionPhotos photos;
  final AppSession session;

  /// Masked "Call resident" (r7; demo until the server exists).
  final CallService calls;

  static const demoDistance = '35 m';
  static const demoNote = 'Demo distance. The real distance comes when live position is added.';
  static const noGatePhoto = 'No gate photo from the resident';

  static String sideLine(String side) => switch (side) {
    'left' => 'Gate on your left',
    'right' => 'Gate on your right',
    _ => 'Look for the gate',
  };

  @override
  Widget build(BuildContext context) {
    final job = delivery.job(jobId);
    void back() => context.canPop() ? context.pop() : context.go(AppRoutes.deliveryList);
    if (job == null || !job.isOpen) {
      return ScreenScaffold(
        onBack: back,
        backLabel: 'Back to deliveries',
        body: Text('This delivery is not open on your list.', style: GeoText.bodyGrey),
      );
    }
    final p = partnerPhotos(job, photos);
    const black = Colors.black;
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight - 36),
              child: IntrinsicHeight(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        GeoBackButton(onPressed: back, label: 'Back to house'),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            job.houseName,
                            overflow: TextOverflow.ellipsis,
                            style: GeoText.label.copyWith(color: black, fontSize: 18),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text('LAST 50 METRES', style: GeoText.eyebrow.copyWith(color: black)),
                    const SizedBox(height: 6),
                    MergeSemantics(
                      child: Row(
                        children: [
                          Icon(
                            switch (job.gateSide) {
                              'left' => Icons.turn_left,
                              'right' => Icons.turn_right,
                              _ => Icons.straight,
                            },
                            size: 72,
                            color: black,
                            semanticLabel: 'Direction',
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  demoDistance,
                                  style: GeoText.headline.copyWith(color: black, fontSize: 64, height: 1.0),
                                ),
                                Text(
                                  sideLine(job.gateSide),
                                  style: GeoText.title.copyWith(color: black, fontSize: 28, height: 1.15),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(demoNote, style: GeoText.note.copyWith(color: const Color(0xFF3F3C36))),
                    const SizedBox(height: 14),
                    AspectRatio(
                      aspectRatio: 4 / 3,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (p.gate case final gate?)
                              Semantics(
                                image: true,
                                label: 'Photo of the gate from the resident',
                                child: Image.memory(gate, key: const ValueKey('last50-gate'), fit: BoxFit.cover, gaplessPlayback: true),
                              )
                            else
                              Container(
                                color: const Color(0xFFF1EDE5),
                                alignment: Alignment.center,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.door_front_door_outlined, size: 36, color: black),
                                    const SizedBox(height: 6),
                                    Text(noGatePhoto, style: GeoText.label.copyWith(color: black, fontSize: 16)),
                                  ],
                                ),
                              ),
                            if (p.house case final house?)
                              Positioned(
                                right: 10,
                                bottom: 10,
                                width: 96,
                                height: 72,
                                child: Semantics(
                                  image: true,
                                  label: 'Photo of the house',
                                  child: Container(
                                    decoration: BoxDecoration(
                                      border: Border.all(color: Colors.white, width: 3),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(7),
                                      child: Image.memory(house, key: const ValueKey('last50-house'), fit: BoxFit.cover, gaplessPlayback: true),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    for (final note in job.entranceNotes.take(2))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(note, style: GeoText.title.copyWith(color: black, fontSize: 24, height: 1.2)),
                      ),
                    const Spacer(),
                    const SizedBox(height: 16),
                    PrimaryPillButton(
                      label: "I'm at the gate",
                      icon: Icons.check,
                      height: GeoSizes.mainButtonHeight,
                      onPressed: () => context.push(AppRoutes.proof(job.id)),
                    ),
                    const SizedBox(height: 12),
                    OutlinePillButton(
                      label: "Can't find it",
                      icon: Icons.help_outline,
                      onPressed: () => context.push(AppRoutes.deliveryFailed(job.id)),
                    ),
                    const SizedBox(height: 12),
                    CallResidentButton(job: job, session: session, calls: calls, dark: true),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
