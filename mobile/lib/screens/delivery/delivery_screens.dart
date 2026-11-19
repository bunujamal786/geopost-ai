import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../app/session.dart';
import '../../data/delivery_repository.dart';
import '../../data/demo_data.dart';
import '../../delivery/maps_handoff.dart';
import '../../delivery/matcher.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';
import '../../widgets/geopost_widgets.dart';
import '../home/home_widgets.dart';
import 'delivery_widgets.dart';

void _snack(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

String _todayLine(DateTime d) {
  const months = ['JANUARY', 'FEBRUARY', 'MARCH', 'APRIL', 'MAY', 'JUNE', 'JULY', 'AUGUST', 'SEPTEMBER', 'OCTOBER', 'NOVEMBER', 'DECEMBER'];
  return 'TODAY · ${d.day} ${months[d.month - 1]}';
}

/// Delivery partner home, "Today" (r5 owner design): progress, the big
/// "Scan parcel label" button, a search box, filters and the parcel cards,
/// nearest first. Only parcels assigned to this partner today are listed.
class DeliveryListScreen extends StatefulWidget {
  const DeliveryListScreen({
    super.key,
    required this.delivery,
    this.session,
    this.clock = DateTime.now,
  });

  final DeliveryRepository delivery;

  /// Log out clears delivery-partner mode.
  final AppSession? session;
  final DateTime Function() clock;

  static const footer = 'Nearest first. You see only parcels assigned to you today.';

  @override
  State<DeliveryListScreen> createState() => _DeliveryListScreenState();
}

enum _Filter { toGo, done, problems }

class _DeliveryListScreenState extends State<DeliveryListScreen> {
  _Filter _filter = _Filter.toGo;

  bool _in(_Filter f, DeliveryJob j) => switch (f) {
    _Filter.toGo => j.isOpen,
    _Filter.done => j.status == JobStatus.done,
    _Filter.problems => j.status == JobStatus.problem || j.status == JobStatus.unmatched,
  };

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.delivery,
      builder: (context, _) {
        if (!widget.delivery.online) {
          return OfflineScreen(delivery: widget.delivery);
        }
        final jobs = widget.delivery.jobs;
        final done = jobs.where((j) => j.status == JobStatus.done).length;
        int count(_Filter f) => jobs.where((j) => _in(f, j)).length;
        final shown = [
          for (var i = 0; i < jobs.length; i++)
            if (_in(_filter, jobs[i])) (number: i + 1, job: jobs[i]),
        ];
        return ScreenScaffold(
          wordmarkSuffix: '· Delivery',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              RoundIconButton(icon: Icons.history, label: 'History', onPressed: () => context.push(AppRoutes.history)),
              const SizedBox(width: 8),
              RoundIconButton(
                icon: Icons.logout,
                label: 'Log out',
                onPressed: () {
                  widget.session?.signOut();
                  context.go(AppRoutes.welcome);
                },
              ),
            ],
          ),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(_todayLine(widget.clock()), style: GeoText.eyebrow),
              const SizedBox(height: 8),
              Semantics(header: true, child: Text('Your deliveries', style: GeoText.headline.copyWith(fontSize: 36))),
              const SizedBox(height: 4),
              Text('$done of ${jobs.length} done', style: GeoText.bodyGrey),
              const SizedBox(height: 8),
              ExcludeSemantics(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: jobs.isEmpty ? 0 : done / jobs.length,
                    minHeight: 8,
                    color: GeoColors.verifiedFg,
                    backgroundColor: GeoColors.stone,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              PrimaryPillButton(
                label: 'Scan parcel label',
                icon: Icons.document_scanner_outlined,
                height: GeoSizes.mainButtonHeight,
                onPressed: () => context.push(AppRoutes.scanLabel),
              ),
              const SizedBox(height: 12),
              Semantics(
                button: true,
                label: 'Search name, address, phone or ID',
                excludeSemantics: true,
                onTap: () => context.push(AppRoutes.deliverySearch),
                child: Material(
                  color: GeoColors.card,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(GeoRadii.field),
                    side: const BorderSide(color: GeoColors.stone),
                  ),
                  child: InkWell(
                    key: const ValueKey('today-search'),
                    borderRadius: BorderRadius.circular(GeoRadii.field),
                    onTap: () => context.push(AppRoutes.deliverySearch),
                    child: SizedBox(
                      height: 56,
                      child: Row(
                        children: [
                          const SizedBox(width: 16),
                          const Icon(Icons.search, color: GeoColors.grey),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Search name, address, phone or ID',
                              overflow: TextOverflow.ellipsis,
                              style: GeoText.body.copyWith(color: GeoColors.grey, fontSize: 15),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (f, label) in [
                    (_Filter.toGo, 'To go'),
                    (_Filter.done, 'Done'),
                    (_Filter.problems, 'Problems'),
                  ])
                    SelectChip(
                      label: '$label · ${count(f)}',
                      selected: _filter == f,
                      onSelected: () => setState(() => _filter = f),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              if (shown.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Text('Nothing here.', style: GeoText.bodyGrey, textAlign: TextAlign.center),
                ),
              for (final s in shown) ...[
                _JobCard(
                  number: s.number,
                  job: s.job,
                  distance: roundedDistance(widget.delivery.metersTo(s.job)),
                  onTap: s.job.isOpen ? () => context.push(AppRoutes.deliveryHouse(s.job.id)) : null,
                ),
                const SizedBox(height: 10),
              ],
              const SizedBox(height: 6),
              Text(DeliveryListScreen.footer, style: GeoText.note, textAlign: TextAlign.center),
            ],
          ),
        );
      },
    );
  }
}

class _JobCard extends StatelessWidget {
  const _JobCard({required this.number, required this.job, required this.distance, required this.onTap});

  final int number;
  final DeliveryJob job;
  final String distance;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final next = job.status == JobStatus.next;
    final sub = '${job.area} · ${job.kind}';
    return Semantics(
      button: onTap != null,
      label: '$number. ${job.houseName}. $sub. $distance. ${jobStatusLabel(job.status)}',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: GeoColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GeoRadii.tile),
          side: BorderSide(color: next ? GeoColors.clay : GeoColors.stone, width: next ? 2 : 1),
        ),
        child: InkWell(
          key: ValueKey('job-${job.id}'),
          borderRadius: BorderRadius.circular(GeoRadii.tile),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 72),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  NumberBadge(number, highlight: next),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(job.houseName, style: GeoText.label.copyWith(fontSize: 16)),
                        Text(sub, style: GeoText.note),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(distance, style: GeoText.label.copyWith(fontSize: 14)),
                      const SizedBox(height: 4),
                      JobStatusChip(job.status),
                    ],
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

/// Scan the address label (docs/design/screens/ScanLabel.dc.html).
/// The camera and on-device text reading are placeholders: ML Kit text
/// recognition does not list Malayalam; Tesseract is still to be tested.
class ScanLabelScreen extends StatelessWidget {
  const ScanLabelScreen({super.key, required this.delivery});

  final DeliveryRepository delivery;

  static const placeholderNote =
      'Camera and text reading are not connected yet. "Take photo" uses a demo '
      'label. (ML Kit has no Malayalam; Tesseract is still to be tested.)';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF141413),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  GeoBackButton(label: 'Close camera', onPressed: () => context.canPop() ? context.pop() : context.go(AppRoutes.deliveryList)),
                  const Spacer(),
                  IconButton(tooltip: 'Flash', onPressed: () => _snack(context, 'Flash: ${DemoCopy.unavailable}'), icon: const Icon(Icons.flash_off, color: Colors.white)),
                ],
              ),
              const SizedBox(height: 16),
              Text('Scan the address label', style: GeoText.title.copyWith(color: Colors.white, fontSize: 30)),
              const SizedBox(height: 6),
              Text('Fit the whole label inside the frame. Keep it flat and in light.', style: GeoText.note.copyWith(color: const Color(0xFFCFCAC0))),
              const SizedBox(height: 16),
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(GeoRadii.tile),
                    border: Border.all(color: Colors.white54, width: 2),
                  ),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.all(20),
                  child: Text(placeholderNote, textAlign: TextAlign.center, style: GeoText.note.copyWith(color: Colors.white70)),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  IconButton(tooltip: 'Choose from gallery', onPressed: () => _snack(context, 'Gallery: ${DemoCopy.unavailable}'), icon: const Icon(Icons.photo_library_outlined, color: Colors.white)),
                  Semantics(
                    button: true,
                    label: 'Take photo',
                    excludeSemantics: true,
                    onTap: () => _takeDemo(context),
                    child: InkResponse(
                      onTap: () => _takeDemo(context),
                      child: Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 4)),
                        child: const Center(child: CircleAvatar(radius: 28, backgroundColor: Colors.white)),
                      ),
                    ),
                  ),
                  IconButton(tooltip: 'Type the address instead', onPressed: () => _type(context), icon: const Icon(Icons.keyboard_outlined, color: Colors.white)),
                ],
              ),
              const SizedBox(height: 10),
              Text('The text is read on your phone. The photo is deleted after matching.', textAlign: TextAlign.center, style: GeoText.note.copyWith(color: Colors.white70)),
            ],
          ),
        ),
      ),
    );
  }

  void _takeDemo(BuildContext context) {
    delivery.lastLabel = DemoDeliveryRepository.demoLabel;
    context.push(AppRoutes.labelRead);
  }

  void _type(BuildContext context) {
    delivery.lastLabel = const LabelFields();
    context.push(AppRoutes.labelRead);
  }
}

/// Check what we read (docs/design/screens/LabelRead.dc.html).
class LabelReadScreen extends StatefulWidget {
  const LabelReadScreen({super.key, required this.delivery});

  final DeliveryRepository delivery;

  @override
  State<LabelReadScreen> createState() => _LabelReadScreenState();
}

class _LabelReadScreenState extends State<LabelReadScreen> {
  late final LabelFields _read = widget.delivery.lastLabel ?? const LabelFields();
  late final _recipient = TextEditingController(text: _read.recipient);
  late final _house = TextEditingController(text: _read.houseName);
  late final _road = TextEditingController(text: _read.road);
  late final _area = TextEditingController(text: _read.areaAndPin);

  @override
  void dispose() {
    for (final c in [_recipient, _house, _road, _area]) {
      c.dispose();
    }
    super.dispose();
  }

  void _find() {
    final label = LabelFields(
      recipient: _recipient.text,
      houseName: _house.text,
      road: _road.text,
      areaAndPin: _area.text,
      maskedPhone: _read.maskedPhone,
    );
    widget.delivery.lastLabel = label;
    final r = widget.delivery.match(label);
    context.push(r.band == MatchBand.none ? AppRoutes.noMatch : AppRoutes.labelMatch);
  }

  Widget _field(String label, TextEditingController c, String hint) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: GeoText.label),
        const SizedBox(height: 6),
        TextField(controller: c, style: GeoText.input, decoration: InputDecoration(hintText: hint)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final scanned = !_read.isEmpty;
    return ScreenScaffold(
      onBack: () => context.canPop() ? context.pop() : context.go(AppRoutes.scanLabel),
      backLabel: 'Back to camera',
      fillViewport: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(header: true, child: Text('Check what we read', style: GeoText.headline.copyWith(fontSize: 34))),
          const SizedBox(height: 6),
          Text('Fix any mistakes, then we search the registered houses.', style: GeoText.bodyGrey.copyWith(fontSize: 14.5)),
          const SizedBox(height: 14),
          GeoCard(
            radius: GeoRadii.tile,
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(scanned ? 'Label scanned (demo text)' : 'Type the address', style: GeoText.label.copyWith(fontSize: 15)),
                      Text(scanned ? 'Read in English · 5 fields found' : 'No photo was taken', style: GeoText.note),
                    ],
                  ),
                ),
                TextButton(onPressed: () => context.canPop() ? context.pop() : context.go(AppRoutes.scanLabel), child: const Text('Retake')),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _field('Recipient', _recipient, 'Name on the label'),
          _field('House name', _house, 'Rose Cottage'),
          _field('Road', _road, 'Kozhithai Road'),
          _field('Area and PIN', _area, 'Mongam, Manjeri 676121'),
          if (_read.maskedPhone.isNotEmpty) ...[
            Text('Phone (masked)', style: GeoText.label),
            const SizedBox(height: 4),
            Text(_read.maskedPhone, style: GeoText.input),
            const SizedBox(height: 10),
          ],
          const LockNote("The recipient's phone number is masked. We use it only to match, never to call."),
          const Spacer(),
          const SizedBox(height: 16),
          PrimaryPillButton(label: 'Find the house', icon: Icons.search, onPressed: _find),
        ],
      ),
    );
  }
}

/// House match (docs/design/screens/LabelMatch.dc.html). Design fix 1:
/// locked houses are never named ("A similar house, not on your list").
class LabelMatchScreen extends StatelessWidget {
  const LabelMatchScreen({super.key, required this.delivery});

  final DeliveryRepository delivery;

  static const lockedLabel = 'A similar house, not on your list';

  @override
  Widget build(BuildContext context) {
    final label = delivery.lastLabel ?? const LabelFields();
    final r = delivery.match(label);
    final best = r.best;
    final job = best?.assignedJobId == null ? null : delivery.job(best!.assignedJobId!);
    void back() => context.canPop() ? context.pop() : context.go(AppRoutes.labelRead);
    if (best == null || job == null) {
      return ScreenScaffold(
        onBack: back,
        backLabel: 'Back to label text',
        body: Text('No match. Go back and check the text.', style: GeoText.bodyGrey),
      );
    }
    final strong = r.band == MatchBand.strong;
    final f = r.fields!;
    final rows = [
      ('House name', FieldScores.grade(f.houseName)),
      ('Road', FieldScores.grade(f.road)),
      ('PIN code', f.pin == 1 ? FieldMatch.matched : FieldMatch.missing),
      ('Recipient', FieldScores.grade(f.recipient)),
    ];
    return ScreenScaffold(
      onBack: back,
      backLabel: 'Back to label text',
      fillViewport: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('BEST MATCH', style: GeoText.eyebrow),
          const SizedBox(height: 6),
          Semantics(header: true, child: Text('We found a house', style: GeoText.headline.copyWith(fontSize: 34))),
          const SizedBox(height: 14),
          GeoCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _Chip(strong ? 'Strong match' : 'Possible match: please confirm', strong ? GeoColors.verifiedBg : const Color(0xFFFFF4E5), strong ? GeoColors.verifiedFg : const Color(0xFF6B4A1F)),
                    const _Chip('Assigned to you', GeoColors.sand, GeoColors.text),
                  ],
                ),
                const SizedBox(height: 12),
                Text(job.houseName, style: GeoText.title),
                Text('${best.road}, ${best.area} ${best.pin}', style: GeoText.bodyGrey.copyWith(fontSize: 14)),
                const SizedBox(height: 4),
                Text(job.houseId, style: GeoText.houseId.copyWith(fontSize: 14)),
                const SizedBox(height: 12),
                const DashedDivider(),
                const SizedBox(height: 8),
                for (final row in rows)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: MergeSemantics(
                      child: Row(
                        children: [
                          Icon(
                            switch (row.$2) {
                              FieldMatch.matched => Icons.check_circle,
                              FieldMatch.partial => Icons.adjust,
                              FieldMatch.missing => Icons.radio_button_unchecked,
                            },
                            size: 18,
                            color: row.$2 == FieldMatch.matched ? GeoColors.verifiedFg : GeoColors.grey,
                          ),
                          const SizedBox(width: 10),
                          Expanded(child: Text(row.$1, style: GeoText.body.copyWith(fontSize: 14))),
                          Text(switch (row.$2) {
                            FieldMatch.matched => 'Matches',
                            FieldMatch.partial => 'Close',
                            FieldMatch.missing => 'No match',
                          }, style: GeoText.note),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (r.lockedSimilarCount > 0) ...[
            const SizedBox(height: 16),
            Text('OTHER POSSIBLE HOUSES', style: GeoText.eyebrow),
            const SizedBox(height: 8),
            for (var i = 0; i < r.lockedSimilarCount; i++) ...[
              GeoCard(
                radius: GeoRadii.field,
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    const Icon(Icons.lock_outline, size: 18, color: GeoColors.grey),
                    const SizedBox(width: 10),
                    Expanded(child: Text(lockedLabel, style: GeoText.body.copyWith(fontSize: 14))),
                    Text('Locked', style: GeoText.note),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
            Text('Houses not on your list stay locked. Ask dispatch to assign one.', style: GeoText.note),
          ],
          const Spacer(),
          const SizedBox(height: 16),
          PrimaryPillButton(label: 'Yes, this is the house', onPressed: () => context.go(AppRoutes.deliveryHouse(job.id))),
          const SizedBox(height: 12),
          OutlinePillButton(label: 'None of these', onPressed: () => context.push(AppRoutes.noMatch)),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.text, this.bg, this.fg);

  final String text;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
    child: Text(text, style: GeoText.chip.copyWith(color: fg)),
  );
}

/// No registered house found (docs/design/screens/NoMatch.dc.html).
class NoMatchScreen extends StatelessWidget {
  const NoMatchScreen({super.key, required this.delivery});

  final DeliveryRepository delivery;

  @override
  Widget build(BuildContext context) {
    final options = [
      (Icons.qr_code_scanner, 'Type the House ID', 'If the customer can tell you the ID', () => context.go(AppRoutes.deliveryList)),
      (Icons.chat_bubble_outline, 'Ask dispatch to confirm', 'They can assign the right house to you', () => _snack(context, 'Dispatch: ${DemoCopy.unavailable}')),
      (Icons.mail_outline, 'Invite the resident to register', 'Send a link to the recipient', () => _snack(context, 'Demo: no invite was sent.')),
      (Icons.check, 'Deliver the usual way', 'Mark this parcel as unmatched', () async {
        await delivery.markUnmatched();
        if (context.mounted) context.go(AppRoutes.deliveryList);
      }),
    ];
    return ScreenScaffold(
      onBack: () => context.canPop() ? context.pop() : context.go(AppRoutes.deliveryList),
      backLabel: 'Back to matches',
      fillViewport: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Icon(Icons.search_off, size: 34, color: GeoColors.text),
          const SizedBox(height: 10),
          Semantics(header: true, child: Text('No registered house found', style: GeoText.headline.copyWith(fontSize: 32))),
          const SizedBox(height: 6),
          Text(
            'This address is not in GEOPOST yet, or the label text did not match. You can still deliver the usual way.',
            style: GeoText.bodyGrey.copyWith(fontSize: 14.5),
          ),
          const SizedBox(height: 16),
          GeoCard(
            radius: GeoRadii.tile,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
            child: Column(
              children: [
                for (var i = 0; i < options.length; i++) ...[
                  if (i > 0) const Divider(color: Color(0xFFEEE9DF)),
                  Semantics(
                    button: true,
                    label: '${options[i].$2}. ${options[i].$3}',
                    excludeSemantics: true,
                    onTap: options[i].$4,
                    child: InkWell(
                      onTap: options[i].$4,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 60),
                        child: Row(
                          children: [
                            Icon(options[i].$1, size: 20, color: GeoColors.text),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(options[i].$2, style: GeoText.label.copyWith(fontSize: 15)),
                                  Text(options[i].$3, style: GeoText.note),
                                ],
                              ),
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
          ),
          const SizedBox(height: 14),
          const LockNote('The invite is a text message with a link. It carries no address from the label.'),
          const Spacer(),
          const SizedBox(height: 16),
          OutlinePillButton(label: 'Retake photo', onPressed: () => context.go(AppRoutes.scanLabel)),
        ],
      ),
    );
  }
}

/// Delivery history (docs/design/screens/History.dc.html): house names and
/// times only, never entrance locations.
class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key, required this.delivery});

  final DeliveryRepository delivery;

  @override
  Widget build(BuildContext context) {
    final items = delivery.history;
    final ok = items.where((h) => h.ok).length;
    return ScreenScaffold(
      onBack: () => context.canPop() ? context.pop() : context.go(AppRoutes.deliveryList),
      backLabel: 'Back to deliveries',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(header: true, child: Text('Delivery history', style: GeoText.headline.copyWith(fontSize: 34))),
          Text('Your last 7 days', style: GeoText.bodyGrey),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: _Stat(label: 'Delivered', value: '$ok')),
              const SizedBox(width: 10),
              Expanded(child: _Stat(label: 'Problems', value: '${items.length - ok}')),
            ],
          ),
          const SizedBox(height: 14),
          GeoCard(
            radius: GeoRadii.tile,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
            child: Column(
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0) const Divider(color: Color(0xFFEEE9DF)),
                  MergeSemantics(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(items[i].houseName, style: GeoText.label.copyWith(fontSize: 15)),
                                Text('${items[i].when} · ${items[i].outcome}', style: GeoText.note),
                              ],
                            ),
                          ),
                          Text(items[i].ok ? 'Delivered' : 'Problem', style: GeoText.chip.copyWith(color: items[i].ok ? GeoColors.verifiedFg : const Color(0xFF6B4A1F))),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          const LockNote('History keeps house names and times only. Entrance locations are never stored here.'),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => GeoCard(
    radius: GeoRadii.tile,
    padding: const EdgeInsets.all(14),
    child: MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: GeoText.title.copyWith(fontSize: 28)),
          Text(label, style: GeoText.note),
        ],
      ),
    ),
  );
}

/// You are offline (docs/design/screens/Offline.dc.html). Shows saved
/// deliveries (house names and landmarks only); entrances open only online
/// so every view can be logged.
class OfflineScreen extends StatelessWidget {
  const OfflineScreen({super.key, required this.delivery});

  final DeliveryRepository delivery;

  @override
  Widget build(BuildContext context) {
    final jobs = delivery.jobs;
    return ScreenScaffold(
      fillViewport: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Icon(Icons.wifi_off, size: 34, color: GeoColors.text),
          const SizedBox(height: 10),
          Text('NO NETWORK', style: GeoText.eyebrow),
          const SizedBox(height: 6),
          Semantics(header: true, child: Text('You are offline', style: GeoText.headline.copyWith(fontSize: 34))),
          const SizedBox(height: 6),
          Text(
            'Your saved deliveries are still here. Parcels you have not matched yet wait until you reconnect.',
            style: GeoText.bodyGrey.copyWith(fontSize: 14.5),
          ),
          const SizedBox(height: 12),
          Text('${jobs.length} deliveries saved.', style: GeoText.note),
          const SizedBox(height: 12),
          GeoCard(
            radius: GeoRadii.tile,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
            child: Column(
              children: [
                for (var i = 0; i < jobs.length; i++) ...[
                  if (i > 0) const Divider(color: Color(0xFFEEE9DF)),
                  MergeSemantics(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(jobs[i].houseName, style: GeoText.label.copyWith(fontSize: 15)),
                                Text(jobs[i].landmark, style: GeoText.note),
                              ],
                            ),
                          ),
                          Text('Waiting', style: GeoText.note),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          const LockNote(
            'Entrances open only while you are online, so every view can be logged. '
            'Weak signal still lets you read the house name and landmark.',
          ),
          const Spacer(),
          const SizedBox(height: 16),
          PrimaryPillButton(label: 'Try again', onPressed: () => delivery.online = true),
        ],
      ),
    );
  }
}
