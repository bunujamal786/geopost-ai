import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../app/session.dart';
import '../../data/registration_repository.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';
import '../../widgets/geopost_widgets.dart';
import '../home/home_widgets.dart';
import '../start/consent_screen.dart';
import 'reg_widgets.dart';

/// Step 4 of 4: review (docs/design/screens/RegReview.dc.html). Shows the
/// three location values separately with correct labels; no coordinates.
class RegReviewScreen extends StatefulWidget {
  const RegReviewScreen({
    super.key,
    required this.registration,
    required this.session,
  });

  final RegistrationRepository registration;
  final AppSession session;

  @override
  State<RegReviewScreen> createState() => _RegReviewScreenState();
}

class _RegReviewScreenState extends State<RegReviewScreen> {
  bool _agreed = false;
  bool _busy = false;

  /// Server mode (A2): the parts the server refused (marked rows).
  Set<String> _refused = const {};

  Future<void> _create() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.registration.submit();
      widget.session.markRegistered();
      if (mounted) context.go(AppRoutes.regDone);
    } on RegistrationException catch (e) {
      if (mounted) {
        setState(() => _refused = e.fields);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Add the house name and confirm the entrance pin first.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _edit(String path) => context.push('$path?edit=1');

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.registration,
      builder: (context, _) {
        final d = widget.registration.draft;
        final rows = [
          _Row('House', d.houseName.isEmpty ? 'Not added' : d.houseName,
              d.addressLine.isEmpty ? 'Road, area and PIN not added' : d.addressLine,
              'Edit house details', AppRoutes.regAddress,
              const {'house_name', 'road', 'area', 'pin_code'}),
          _Row('Landmark', d.landmark.isEmpty ? 'None' : d.landmark, '',
              'Edit landmark', AppRoutes.regAddress, const {'landmarks'}),
          _Row('Inside reading', accuracyShort(d.insideReading),
              d.insideReading == null ? 'Optional' : 'Phone GPS reading, taken today',
              'Edit GPS readings', AppRoutes.regGps, const {'inside_reading'}),
          _Row('Entrance GPS reading', accuracyShort(d.entranceReading),
              d.entranceReading == null ? 'Not taken' : 'Phone GPS reading, taken today',
              'Edit GPS readings', AppRoutes.regGps, const {'entrance_reading'}),
          _Row('Entrance pin', d.hasEntrance ? 'Placed by you' : 'Not placed',
              'Resident-confirmed, not independently verified',
              'Edit entrance pin', AppRoutes.regPin, const {'entrance'}),
        ];
        return ScreenScaffold(
          onBack: () =>
              context.canPop() ? context.pop() : context.go(AppRoutes.regAddress),
          backLabel: 'Back to house details',
          fillViewport: true,
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const StepEyebrow(step: 4, name: 'Review'),
              const SizedBox(height: 8),
              Semantics(
                header: true,
                child: Text('Check your details', style: GeoText.headline.copyWith(fontSize: 34)),
              ),
              const SizedBox(height: 6),
              Text(
                'You can change any of this later, but not after a delivery '
                'link is shared.',
                style: GeoText.bodyGrey.copyWith(fontSize: 14.5),
              ),
              const SizedBox(height: 16),
              GeoCard(
                radius: GeoRadii.tile,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                child: Column(
                  children: [
                    for (var i = 0; i < rows.length; i++) ...[
                      if (i > 0) const Divider(color: Color(0xFFEEE9DF)),
                      _ReviewRow(
                        row: rows[i],
                        refused: rows[i].fields.any(_refused.contains),
                        onEdit: () => _edit(rows[i].path),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              ConsentCheckbox(
                value: _agreed,
                label: 'I agree that my entrance location is shared only with '
                    'people I authorise.',
                onChanged: (v) => setState(() => _agreed = v),
              ),
              const Spacer(),
              const SizedBox(height: 14),
              PrimaryPillButton(
                label: 'Create my House ID',
                loading: _busy,
                onPressed: _agreed && d.hasEntrance && d.hasDetails ? _create : null,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Row {
  const _Row(this.label, this.value, this.note, this.editLabel, this.path, [this.fields = const {}]);

  final String label;
  final String value;
  final String note;
  final String editLabel;
  final String path;

  /// Server field names shown in this row (A2 error marking).
  final Set<String> fields;
}

class _ReviewRow extends StatelessWidget {
  const _ReviewRow({required this.row, required this.onEdit, this.refused = false});

  final _Row row;

  /// The server refused a part of this row: the label turns red with a mark.
  final bool refused;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (refused) ...[
                        const Icon(Icons.error_outline, size: 14, color: GeoColors.coral),
                        const SizedBox(width: 4),
                      ],
                      Flexible(
                        child: Text(
                          row.label.toUpperCase(),
                          style: GeoText.eyebrow.copyWith(
                            fontSize: 10.5,
                            color: refused ? GeoColors.coral : null,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(row.value, style: GeoText.label.copyWith(fontSize: 15)),
                  if (row.note.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(row.note, style: GeoText.note),
                  ],
                ],
              ),
            ),
          ),
          Semantics(
            button: true,
            label: row.editLabel,
            excludeSemantics: true,
            onTap: onEdit,
            child: TextButton(onPressed: onEdit, child: const Text('Edit')),
          ),
        ],
      ),
    );
  }
}
