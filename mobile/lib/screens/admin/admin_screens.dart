import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../data/admin_repository.dart';
import '../../location/location_capture.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';
import '../../widgets/geopost_widgets.dart';
import '../home/home_widgets.dart';

/// Pilot-team admin (docs/design/screens/Admin.dc.html, AdminAudit.dc.html),
/// as simple responsive screens in this app under `/admin`. A separate web
/// build comes later. Demo: no reviewer sign-in yet.
const _wide = 900.0;

class _AdminFrame extends StatelessWidget {
  const _AdminFrame({required this.repo, required this.active, required this.child});

  final AdminRepository repo;
  final String active;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final nav = [
      ('Verification', AppRoutes.admin, '${repo.queue.where((r) => r.state == ReviewState.pending).length}'),
      ('Audit log', AppRoutes.adminAudit, ''),
    ];
    final banner = Container(
      width: double.infinity,
      color: GeoColors.ink,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Text(
        'ADMIN · PILOT TEAM · DEMO (no reviewer sign-in yet)',
        style: GeoText.eyebrow.copyWith(color: GeoColors.card),
      ),
    );
    Widget navItem((String, String, String) n) {
      final on = n.$1 == active;
      return Semantics(
        button: true,
        selected: on,
        label: n.$3.isEmpty ? n.$1 : '${n.$1}, ${n.$3} pending',
        excludeSemantics: true,
        onTap: () => context.go(n.$2),
        child: InkWell(
          onTap: () => context.go(n.$2),
          borderRadius: BorderRadius.circular(12),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(color: on ? GeoColors.sand : Colors.transparent, borderRadius: BorderRadius.circular(12)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(child: Text(n.$1, style: GeoText.label.withWeight(on ? FontWeight.w600 : FontWeight.w500).copyWith(fontSize: 14))),
                if (n.$3.isNotEmpty) ...[const SizedBox(width: 8), Text(n.$3, style: GeoText.note)],
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: GeoColors.paper,
      body: SafeArea(
        child: Column(
          children: [
            banner,
            Expanded(
              child: LayoutBuilder(
                builder: (context, c) {
                  final wide = c.maxWidth >= _wide;
                  final side = Container(
                    width: wide ? 240 : double.infinity,
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const WordmarkDot(suffix: '· Admin'),
                        const SizedBox(height: 12),
                        Wrap(spacing: 8, runSpacing: 4, direction: wide ? Axis.vertical : Axis.horizontal, children: [for (final n in nav) navItem(n)]),
                        const SizedBox(height: 12),
                        Text('Signed in as ${repo.reviewerName} · Reviewer', style: GeoText.note),
                      ],
                    ),
                  );
                  return wide
                      ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [side, const VerticalDivider(width: 1), Expanded(child: child)])
                      : Column(children: [side, const Divider(), Expanded(child: child)]);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Verification queue: approve (= reviewed, not ownership) or ask to retake.
class AdminQueueScreen extends StatefulWidget {
  const AdminQueueScreen({super.key, required this.repo});

  final AdminRepository repo;

  @override
  State<AdminQueueScreen> createState() => _AdminQueueScreenState();
}

class _AdminQueueScreenState extends State<AdminQueueScreen> {
  String? _selected;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.repo,
      builder: (context, _) {
        final queue = widget.repo.queue;
        final pending = queue.where((r) => r.state == ReviewState.pending).length;
        final selected = queue.firstWhere(
          (r) => r.houseId == (_selected ?? queue.first.houseId),
          orElse: () => queue.first,
        );
        final avg = queue.map((r) => r.entranceAccuracyMeters).reduce((a, b) => a + b) / queue.length;
        return _AdminFrame(
          repo: widget.repo,
          active: 'Verification',
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('VERIFICATION', style: GeoText.eyebrow),
                const SizedBox(height: 6),
                Semantics(header: true, child: Text('Pending registrations', style: GeoText.headline.copyWith(fontSize: 32))),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _Stat('Waiting for review', '$pending'),
                    _Stat('Approved this week', '${widget.repo.approvedThisWeek}'),
                    _Stat('Average accuracy', '±${avg.round()} m'),
                  ],
                ),
                const SizedBox(height: 16),
                GeoCard(
                  radius: GeoRadii.tile,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                  child: Column(
                    children: [
                      for (var i = 0; i < queue.length; i++) ...[
                        if (i > 0) const Divider(color: Color(0xFFEEE9DF)),
                        _QueueRow(
                          r: queue[i],
                          selected: queue[i].houseId == selected.houseId,
                          onTap: () => setState(() => _selected = queue[i].houseId),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                _ReviewPanel(r: selected, repo: widget.repo),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minWidth: 140),
    child: GeoCard(
      radius: GeoRadii.tile,
      padding: const EdgeInsets.all(14),
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [Text(value, style: GeoText.title.copyWith(fontSize: 26)), Text(label, style: GeoText.note)],
        ),
      ),
    ),
  );
}

String _stateLabel(ReviewState s) => switch (s) {
  ReviewState.pending => 'Pending',
  ReviewState.approved => 'Approved',
  ReviewState.retakeRequested => 'Retake asked',
};

class _QueueRow extends StatelessWidget {
  const _QueueRow({required this.r, required this.selected, required this.onTap});

  final PendingRegistration r;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final band = gpsAccuracyStatus(r.entranceAccuracyMeters);
    return Semantics(
      button: true,
      selected: selected,
      label: '${r.name}, ${r.houseId}, ${r.area}, accuracy ±${r.entranceAccuracyMeters.round()} m ${band.label}, submitted ${r.submitted}, ${_stateLabel(r.state)}',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 60),
          padding: const EdgeInsets.symmetric(vertical: 8),
          color: selected ? GeoColors.paper : null,
          child: LayoutBuilder(
            builder: (context, c) {
              final left = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(r.name, style: GeoText.label.copyWith(fontSize: 15)),
                  Text('${r.houseId} · ${r.area}', style: GeoText.note),
                ],
              );
              final right = Column(
                crossAxisAlignment: c.maxWidth < 420 ? CrossAxisAlignment.start : CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('±${r.entranceAccuracyMeters.round()} m · ${band.label}', style: GeoText.label.copyWith(fontSize: 13)),
                  Text('${r.submitted} · ${_stateLabel(r.state)}', style: GeoText.note.copyWith(fontSize: 12)),
                ],
              );
              if (c.maxWidth < 420) {
                return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [left, const SizedBox(height: 4), right]);
              }
              return Row(children: [Expanded(flex: 3, child: left), Expanded(flex: 2, child: right)]);
            },
          ),
        ),
      ),
    );
  }
}

class _ReviewPanel extends StatelessWidget {
  const _ReviewPanel({required this.r, required this.repo});

  final PendingRegistration r;
  final AdminRepository repo;

  @override
  Widget build(BuildContext context) {
    final pending = r.state == ReviewState.pending;
    final rows = [
      ('Entrance GPS', '±${r.entranceAccuracyMeters.round()} m (${gpsAccuracyStatus(r.entranceAccuracyMeters).label})'),
      ('Pin vs GPS distance', '${r.pinToGpsMeters.round()} m'),
      ('Pin source', 'Resident-placed'),
    ];
    return GeoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('REVIEWING', style: GeoText.eyebrow),
          const SizedBox(height: 6),
          Text(r.name, style: GeoText.title.copyWith(fontSize: 28)),
          Text('${r.houseId} · ${r.area}', style: GeoText.note),
          const SizedBox(height: 10),
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: MergeSemantics(
                child: Row(children: [
                  Expanded(child: Text(row.$1, style: GeoText.note.copyWith(fontSize: 13.5))),
                  const SizedBox(width: 8),
                  Flexible(child: Text(row.$2, textAlign: TextAlign.end, style: GeoText.label.copyWith(fontSize: 14))),
                ]),
              ),
            ),
          const SizedBox(height: 10),
          const LockNote('Approving confirms the record was reviewed. It does not prove property ownership.'),
          const SizedBox(height: 14),
          PrimaryPillButton(
            label: pending ? 'Approve as reviewed' : _stateLabel(r.state),
            onPressed: pending ? () => repo.approve(r.houseId) : null,
          ),
          const SizedBox(height: 10),
          OutlinePillButton(label: 'Ask to retake', onPressed: pending ? () => repo.askToRetake(r.houseId) : null),
        ],
      ),
    );
  }
}

/// Audit log: who looked at what. Never contains coordinates.
class AdminAuditScreen extends StatefulWidget {
  const AdminAuditScreen({super.key, required this.repo});

  final AdminRepository repo;

  @override
  State<AdminAuditScreen> createState() => _AdminAuditScreenState();
}

class _AdminAuditScreenState extends State<AdminAuditScreen> {
  AuditType? _filter;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.repo,
      builder: (context, _) {
        final rows = widget.repo.audit.where((e) => _filter == null || e.type == _filter).toList();
        final filters = <(String, AuditType?)>[
          ('All', null),
          ('Entrance views', AuditType.views),
          ('Admin actions', AuditType.admin),
          ('Changes', AuditType.changes),
        ];
        return _AdminFrame(
          repo: widget.repo,
          active: 'Audit log',
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('AUDIT LOG', style: GeoText.eyebrow),
                const SizedBox(height: 6),
                Semantics(header: true, child: Text('Who looked at what', style: GeoText.headline.copyWith(fontSize: 32))),
                const SizedBox(height: 6),
                Text(
                  'Every entrance view, approval and permission change is recorded. Coordinates are never written to this log.',
                  style: GeoText.bodyGrey.copyWith(fontSize: 14.5),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final f in filters)
                      ChoicePill(label: f.$1, selected: _filter == f.$2, onSelected: () => setState(() => _filter = f.$2)),
                  ],
                ),
                const SizedBox(height: 14),
                GeoCard(
                  radius: GeoRadii.tile,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                  child: Column(
                    children: [
                      for (var i = 0; i < rows.length; i++) ...[
                        if (i > 0) const Divider(color: Color(0xFFEEE9DF)),
                        MergeSemantics(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(width: 84, child: Text(rows[i].time, style: GeoText.note)),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(rows[i].action, style: GeoText.label.copyWith(fontSize: 14.5)),
                                      Text('${rows[i].who} · ${rows[i].role} · ${rows[i].houseId}', style: GeoText.note),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
