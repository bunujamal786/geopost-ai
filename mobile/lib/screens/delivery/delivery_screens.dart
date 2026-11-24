import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
                  labelChecked: widget.delivery.isLabelChecked(s.job.id),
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
  const _JobCard({
    required this.number,
    required this.job,
    required this.distance,
    required this.onTap,
    this.labelChecked = false,
  });

  final int number;
  final DeliveryJob job;
  final bool labelChecked;
  final String distance;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final next = job.status == JobStatus.next;
    final sub = '${job.area} · ${job.kind}';
    return Semantics(
      button: onTap != null,
      label: '$number. ${job.houseName}. $sub. $distance. ${jobStatusLabel(job.status)}'
          '${labelChecked ? '. ${LabelCheckedChip.text}' : ''}',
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
                      if (labelChecked) ...[
                        const SizedBox(height: 4),
                        const LabelCheckedChip(),
                      ],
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

/// Scan the parcel label (r5 item 3), dark camera screen.
///
/// DEMO STAND-IN: there is no camera preview or text reading yet (real
/// reading is round r6 and needs the owner's approval). The shutter uses the
/// demo label; the field boxes show what that demo label contains.
class ScanLabelScreen extends StatefulWidget {
  const ScanLabelScreen({super.key, required this.delivery});

  final DeliveryRepository delivery;

  static const note = 'Read on your phone, English or Malayalam. The photo is deleted after matching.';
  static const demoNote = 'Demo: the camera and text reading are not connected yet. The shutter uses a demo label.';
  static const qrDemo = 'QR scanning is not connected yet. Type the House ID instead.';
  static const notKept = 'Photo and label text are not kept. Only the match is saved.';

  @override
  State<ScanLabelScreen> createState() => _ScanLabelScreenState();
}

class _ScanLabelScreenState extends State<ScanLabelScreen> {
  bool _auto = true;
  bool _many = false;
  int _scanned = 0;

  static const _dark = Color(0xFF141413);
  static const _soft = Color(0xFFCFCAC0);

  LabelFields get _reading => DemoDeliveryRepository.demoLabel;

  /// Leaving the scan flow (this screen closes, e.g. back to Today or on to
  /// Delivery house) forgets the read label text.
  @override
  void dispose() {
    widget.delivery.clearLabel();
    super.dispose();
  }

  void _close() {
    widget.delivery.clearLabel();
    context.canPop() ? context.pop() : context.go(AppRoutes.deliveryList);
  }

  void _shutter() {
    widget.delivery.lastLabel = _reading;
    if (_many) {
      setState(() => _scanned++);
      _snack(context, 'Parcel $_scanned read. Keep going.');
      return;
    }
    context.push(AppRoutes.labelRead);
  }

  void _qr() {
    _snack(context, ScanLabelScreen.qrDemo);
    context.push('${AppRoutes.deliverySearch}?in=id');
  }

  Widget _toggle(String label, bool value, ValueChanged<bool> onChanged) => MergeSemantics(
    child: InkWell(
      onTap: () => onChanged(!value),
      borderRadius: BorderRadius.circular(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: GeoSizes.minTouchTarget),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Switch(value: value, onChanged: onChanged, activeTrackColor: GeoColors.verifiedFg),
            const SizedBox(width: 4),
            Text(label, style: GeoText.label.copyWith(color: Colors.white, fontSize: 14)),
          ],
        ),
      ),
    ),
  );

  Widget _fieldBox(LabelField f) {
    final check = _reading.check.contains(f);
    final read = _reading.value(f).isNotEmpty && !check;
    final c = toneColors(check ? ChipTone.amber : ChipTone.green);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.bg, width: 2),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 64,
            child: Text(
              switch (f) {
                LabelField.name => 'NAME',
                LabelField.house => 'HOUSE',
                LabelField.area => 'AREA',
                LabelField.pin => 'PIN',
                LabelField.phone => 'PHONE',
              },
              style: GeoText.eyebrow.copyWith(color: _soft),
            ),
          ),
          Expanded(
            child: Text(
              f == LabelField.phone ? '•••• ${_reading.phoneLast4}' : _reading.value(f),
              overflow: TextOverflow.ellipsis,
              style: GeoText.body.copyWith(color: Colors.white, fontSize: 15),
            ),
          ),
          ToneChip(
            label: read ? 'Read' : 'Check',
            tone: read ? ChipTone.green : ChipTone.amber,
            icon: read ? Icons.check : Icons.warning_amber_rounded,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final found = _reading.clearCount;
    final status = _many ? '$_scanned scanned · keep going' : '$found of 5 found · hold steady';
    return Scaffold(
      backgroundColor: _dark,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          children: [
            Row(
              children: [
                GeoBackButton(label: 'Close camera', onPressed: _close),
                const SizedBox(width: 12),
                Expanded(child: Text('Scan parcel label', style: GeoText.title.copyWith(color: Colors.white, fontSize: 26))),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                _toggle('Auto-capture', _auto, (v) => setState(() => _auto = v)),
                _toggle('Many parcels', _many, (v) => setState(() => _many = v)),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              key: const ValueKey('scan-frame'),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(GeoRadii.tile),
                border: Border.all(color: Colors.white70, width: 2),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: ToneChip(
                      key: const ValueKey('scan-status'),
                      label: status,
                      tone: ChipTone.dark,
                      icon: _many ? Icons.layers_outlined : Icons.center_focus_strong,
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (final f in LabelField.values) _fieldBox(f),
                  const SizedBox(height: 4),
                  Text(
                    _auto ? 'Auto-capture is on: hold steady and we take the photo.' : 'Tap the shutter to take the photo.',
                    style: GeoText.note.copyWith(color: _soft),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _BottomAction(
                    icon: Icons.keyboard_outlined,
                    label: 'Type or search',
                    onTap: () => context.push(AppRoutes.deliverySearch),
                  ),
                ),
                Semantics(
                  button: true,
                  label: 'Take photo',
                  excludeSemantics: true,
                  onTap: _shutter,
                  child: InkResponse(
                    onTap: _shutter,
                    child: Container(
                      width: 76,
                      height: 76,
                      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 4)),
                      child: const Center(child: CircleAvatar(radius: 29, backgroundColor: Colors.white)),
                    ),
                  ),
                ),
                Expanded(
                  child: _BottomAction(icon: Icons.qr_code_scanner, label: 'Scan House ID QR', onTap: _qr),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              key: const ValueKey('scan-not-kept'),
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.lock_outline, size: 16, color: Colors.white),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    ScanLabelScreen.notKept,
                    textAlign: TextAlign.center,
                    style: GeoText.note.copyWith(color: Colors.white),
                  ),
                ),
              ],
            ),
            if (_many && _scanned > 0) ...[
              const SizedBox(height: 8),
              Center(
                child: TextButton(
                  style: TextButton.styleFrom(foregroundColor: Colors.white, minimumSize: const Size(48, 48)),
                  onPressed: () => context.push(AppRoutes.labelRead),
                  child: const Text('Check what we read'),
                ),
              ),
            ],
            const SizedBox(height: 14),
            Text(ScanLabelScreen.note, textAlign: TextAlign.center, style: GeoText.note.copyWith(color: _soft)),
            const SizedBox(height: 6),
            Text(ScanLabelScreen.demoNote, textAlign: TextAlign.center, style: GeoText.note.copyWith(color: _soft)),
          ],
        ),
      ),
    );
  }
}

class _BottomAction extends StatelessWidget {
  const _BottomAction({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 76),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: Colors.white),
            const SizedBox(height: 4),
            Text(label, textAlign: TextAlign.center, style: GeoText.label.copyWith(color: Colors.white, fontSize: 13)),
          ],
        ),
      ),
    ),
  );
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
  late final Map<LabelField, TextEditingController> _c = {
    for (final f in LabelField.values) f: TextEditingController(text: _read.value(f)),
  };

  /// Check fields the partner has edited (no longer amber).
  final Set<LabelField> _edited = {};

  @override
  void initState() {
    super.initState();
    for (final f in LabelField.values) {
      _c[f]!.addListener(() {
        if (_c[f]!.text != _read.value(f) && !_edited.contains(f)) {
          setState(() => _edited.add(f));
        }
      });
    }
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  bool _needsCheck(LabelField f) => _read.check.contains(f) && !_edited.contains(f);

  void _find() {
    final label = LabelFields(
      name: _c[LabelField.name]!.text.trim(),
      house: _c[LabelField.house]!.text.trim(),
      area: _c[LabelField.area]!.text.trim(),
      pin: _c[LabelField.pin]!.text.trim(),
      phoneLast4: lastFourDigits(_c[LabelField.phone]!.text),
    );
    widget.delivery.lastLabel = label;
    final r = widget.delivery.match(label);
    context.push(r.band == MatchBand.none ? AppRoutes.noMatch : AppRoutes.labelMatch);
  }

  /// "Scan again" / back to the camera: the read text is forgotten.
  void _scanAgain() {
    widget.delivery.clearLabel();
    context.canPop() ? context.pop() : context.go(AppRoutes.scanLabel);
  }

  Widget _field(LabelField f) {
    final scanned = _read.value(f).isNotEmpty;
    final check = _needsCheck(f);
    final original = _read.original[f];
    final amber = const OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(GeoRadii.field)),
      borderSide: BorderSide(color: GeoColors.amberFg, width: 2),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(f.label, style: GeoText.label)),
              if (_edited.contains(f) && _read.check.contains(f))
                const ToneChip(label: 'Edited', tone: ChipTone.neutral, icon: Icons.edit_outlined)
              else if (check)
                const ToneChip(label: 'Check', tone: ChipTone.amber, icon: Icons.warning_amber_rounded)
              else if (scanned)
                const ToneChip(label: 'High', tone: ChipTone.green, icon: Icons.check),
            ],
          ),
          const SizedBox(height: 6),
          TextField(
            key: ValueKey('label-${f.name}'),
            controller: _c[f],
            style: GeoText.input,
            // Label text about a customer: no autofill, no keyboard learning.
            enableSuggestions: false,
            autocorrect: false,
            enableIMEPersonalizedLearning: false,
            keyboardType: f == LabelField.phone || f == LabelField.pin ? TextInputType.number : TextInputType.text,
            inputFormatters: switch (f) {
              LabelField.phone => [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
              LabelField.pin => [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
              _ => null,
            },
            decoration: InputDecoration(
              hintText: switch (f) {
                LabelField.name => 'Name on the label',
                LabelField.house => 'House name',
                LabelField.area => 'Road, area or landmark',
                LabelField.pin => '6 digits',
                LabelField.phone => 'Last 4 digits only',
              },
              enabledBorder: check ? amber : null,
              focusedBorder: check ? amber : null,
            ),
          ),
          if (original != null) ...[
            const SizedBox(height: 4),
            Text('Label says: $original', style: GeoText.note),
          ] else if (f == LabelField.phone) ...[
            const SizedBox(height: 4),
            Text('Only the last 4 digits are read. Full numbers are never shown.', style: GeoText.note),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scanned = !_read.isEmpty;
    final checks = LabelField.values.where(_needsCheck).length;
    final clear = _read.clearCount;
    final line = !scanned
        ? 'Type what the label says.'
        : checks == 0
        ? 'Everything looks clear. Find the house.'
        : checks == 1
        ? 'Fix only the yellow one.'
        : 'Fix only the yellow ones.';
    return ScreenScaffold(
      onBack: _scanAgain,
      backLabel: 'Back to camera',
      fillViewport: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (scanned)
            Align(
              alignment: Alignment.centerLeft,
              child: ToneChip(
                label: '$clear of 5 clear',
                tone: clear == 5 ? ChipTone.green : ChipTone.amber,
                icon: clear == 5 ? Icons.check : Icons.warning_amber_rounded,
              ),
            ),
          const SizedBox(height: 10),
          Semantics(header: true, child: Text('Check what we read', style: GeoText.headline.copyWith(fontSize: 34))),
          const SizedBox(height: 4),
          Text(line, style: GeoText.bodyGrey.copyWith(fontSize: 15)),
          const SizedBox(height: 16),
          for (final f in LabelField.values) _field(f),
          const Spacer(),
          const SizedBox(height: 8),
          PrimaryPillButton(
            label: 'Find the house',
            icon: Icons.search,
            height: GeoSizes.mainButtonHeight,
            onPressed: _find,
          ),
          const SizedBox(height: 12),
          OutlinePillButton(label: 'Scan again', icon: Icons.document_scanner_outlined, onPressed: _scanAgain),
        ],
      ),
    );
  }
}

/// Best match (r5 item 5): band and score ("STRONG MATCH · 4 OF 5 CHECKS"),
/// a 5-segment bar, why this house (5 checks) and the next candidate.
/// Only parcels assigned to this partner are ever shown.
class LabelMatchScreen extends StatelessWidget {
  const LabelMatchScreen({super.key, required this.delivery});

  final DeliveryRepository delivery;

  static const sheetTitle = 'Save this match?';
  static const sheetNote = 'Only the match is saved. The label photo and the label text are not kept.';

  /// "Save this match?" (r6). Both buttons open Delivery house and forget the
  /// label text; only "Save match" keeps the match (parcel, house, time).
  /// Dismissing the sheet stays on Best match.
  Future<void> _confirmOpen(BuildContext context, ParcelScore best) async {
    final save = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _SaveMatchSheet(best: best),
    );
    if (save == null || !context.mounted) return;
    final job = best.job;
    context.go(AppRoutes.deliveryHouse(job.id));
    if (save) await delivery.saveMatch(job.id);
    delivery.clearLabel();
  }

  static String bandLine(MatchBand band, int score) => switch (band) {
    MatchBand.strong => 'STRONG MATCH · $score OF 5 CHECKS',
    MatchBand.maybe => 'MAYBE · $score OF 5 CHECKS',
    MatchBand.none => 'NO MATCH · $score OF 5 CHECKS',
  };

  @override
  Widget build(BuildContext context) {
    final label = delivery.lastLabel ?? const LabelFields();
    final r = delivery.match(label);
    final best = r.best;
    void back() => context.canPop() ? context.pop() : context.go(AppRoutes.labelRead);
    if (best == null) {
      return ScreenScaffold(
        onBack: back,
        backLabel: 'Back to label text',
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(bandLine(MatchBand.none, 0), style: GeoText.eyebrow),
            const SizedBox(height: 8),
            Text('No parcel on your list matches. Go back and check the text.', style: GeoText.bodyGrey),
          ],
        ),
      );
    }
    final job = best.job;
    final strong = r.band == MatchBand.strong;
    final meters = delivery.metersTo(job);
    return ScreenScaffold(
      onBack: back,
      backLabel: 'Back to label text',
      fillViewport: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(strong ? Icons.verified_outlined : Icons.help_outline, size: 18, color: strong ? GeoColors.verifiedFg : GeoColors.amberFg),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  bandLine(r.band, best.score),
                  style: GeoText.eyebrow.copyWith(color: strong ? GeoColors.verifiedFg : GeoColors.amberFg),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Semantics(header: true, child: Text(job.houseName, style: GeoText.headline.copyWith(fontSize: 34))),
          const SizedBox(height: 4),
          Text('${job.houseId} · ${roundedDistance(meters)}', style: GeoText.houseId.copyWith(fontSize: 14)),
          const SizedBox(height: 12),
          ExcludeSemantics(
            child: Row(
              key: const ValueKey('match-bar'),
              children: [
                for (final c in Check.values) ...[
                  if (c != Check.residentName) const SizedBox(width: 4),
                  Expanded(
                    child: Container(
                      height: 10,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(5),
                        color: switch (best.checks[c]!) {
                          CheckResult.match => GeoColors.verifiedFg,
                          CheckResult.close => GeoColors.amberBg,
                          CheckResult.no => GeoColors.stone,
                        },
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 18),
          GeoCard(
            radius: GeoRadii.tile,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Why this house', style: GeoText.label.copyWith(fontSize: 16)),
                const SizedBox(height: 6),
                for (final c in Check.values) _CheckRow(check: c, result: best.checks[c]!),
              ],
            ),
          ),
          if (r.alsoPossible case final other?) ...[
            const SizedBox(height: 16),
            Text('ALSO POSSIBLE', style: GeoText.eyebrow),
            const SizedBox(height: 8),
            GeoCard(
              radius: GeoRadii.field,
              padding: const EdgeInsets.all(14),
              child: MergeSemantics(
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(other.job.houseName, style: GeoText.label.copyWith(fontSize: 15)),
                          Text(other.job.addressLine, style: GeoText.note),
                        ],
                      ),
                    ),
                    Text('${other.score} of 5', style: GeoText.label.copyWith(fontSize: 14)),
                  ],
                ),
              ),
            ),
          ],
          const Spacer(),
          const SizedBox(height: 16),
          PrimaryPillButton(
            label: 'Open this house',
            height: GeoSizes.mainButtonHeight,
            onPressed: () => _confirmOpen(context, best),
          ),
          const SizedBox(height: 12),
          OutlinePillButton(label: 'Not this house', onPressed: () => context.push(AppRoutes.noMatch)),
        ],
      ),
    );
  }
}

class _SaveMatchSheet extends StatelessWidget {
  const _SaveMatchSheet({required this.best});

  final ParcelScore best;

  @override
  Widget build(BuildContext context) {
    final job = best.job;
    final matched = [for (final c in Check.values) if (best.checks[c] == CheckResult.match) c];
    final recipient = job.residentName.isEmpty ? 'the resident' : job.residentName;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(GeoSizes.screenGutter, 0, GeoSizes.screenGutter, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              header: true,
              child: Text(LabelMatchScreen.sheetTitle, style: GeoText.headline.copyWith(fontSize: 28)),
            ),
            const SizedBox(height: 6),
            Text('${job.houseName} · parcel for $recipient', style: GeoText.body.copyWith(fontSize: 16)),
            const SizedBox(height: 10),
            if (matched.isEmpty)
              Text('No check matched exactly.', style: GeoText.note)
            else
              for (final c in matched) _CheckRow(check: c, result: CheckResult.match),
            const SizedBox(height: 10),
            const LockNote(LabelMatchScreen.sheetNote),
            const SizedBox(height: 16),
            PrimaryPillButton(
              label: 'Save match',
              icon: Icons.fact_check_outlined,
              onPressed: () => Navigator.of(context).pop(true),
            ),
            const SizedBox(height: 12),
            OutlinePillButton(label: "Don't save", onPressed: () => Navigator.of(context).pop(false)),
          ],
        ),
      ),
    );
  }
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({required this.check, required this.result});

  final Check check;
  final CheckResult result;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (result) {
      CheckResult.match => (Icons.check_circle, GeoColors.verifiedFg),
      CheckResult.close => (Icons.adjust, GeoColors.amberFg),
      CheckResult.no => (Icons.cancel_outlined, GeoColors.grey),
    };
    return MergeSemantics(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Row(
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(width: 10),
            Expanded(child: Text(check.label, style: GeoText.body.copyWith(fontSize: 14.5))),
            Text(result.label, style: GeoText.label.copyWith(fontSize: 14, color: color == GeoColors.grey ? GeoColors.text : color)),
          ],
        ),
      ),
    );
  }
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
