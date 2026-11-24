import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../data/registration_repository.dart';
import '../../theme/geopost_text.dart';
import '../../widgets/geopost_widgets.dart';
import 'reg_widgets.dart';

enum _Lookup { loading, filled, empty, skipped }

/// Step 3 of 4: "About your house". Road, area and PIN code are pre-filled
/// from the confirmed pin when the map has names there. When it does not
/// (common in Mongam) the fields stay empty and the resident types them.
/// Only the house name is required; the landmark is optional.
class RegAddressScreen extends StatefulWidget {
  const RegAddressScreen({
    super.key,
    required this.registration,
    required this.reverse,
    this.editing = false,
    this.editingHouse = false,
  });

  final RegistrationRepository registration;
  final ReverseGeocoder reverse;
  final bool editing;

  /// Owner edit from House ID: no landmark field (landmarks are edited under
  /// Photo and landmarks) and the button says "Save changes".
  final bool editingHouse;

  static const filledNote =
      'Filled in from your pin. Check and correct anything.';
  static const emptyNote =
      'The map has no road name here. Please type the road, area and PIN code.';

  @override
  State<RegAddressScreen> createState() => _RegAddressScreenState();
}

class _RegAddressScreenState extends State<RegAddressScreen> {
  final _form = GlobalKey<FormState>();
  late final RegistrationDraft _d = widget.registration.draft;
  late final _name = TextEditingController(text: _d.houseName);
  late final _road = TextEditingController(text: _d.road);
  late final _area = TextEditingController(text: _d.area);
  late final _pin = TextEditingController(text: _d.pinCode);
  late final _landmark = TextEditingController(text: _d.landmark);
  _Lookup _lookup = _Lookup.skipped;
  bool _submitted = false;

  /// Fields that held text from the draft or the map when the screen
  /// settled. They get no autofill hint, so a phone autofill suggestion can
  /// never overwrite what the map filled in: autofill only helps empty fields.
  final Set<TextEditingController> _prefilled = {};

  void _notePrefilled() {
    _prefilled
      ..clear()
      ..addAll([_road, _area, _pin].where((c) => c.text.isNotEmpty));
  }

  @override
  void initState() {
    super.initState();
    final pin = _d.confirmedEntrance;
    final needsLookup =
        _road.text.isEmpty && _area.text.isEmpty && _pin.text.isEmpty;
    if (pin != null && needsLookup) {
      _lookup = _Lookup.loading;
      widget.reverse.lookup(pin).then((address) {
        if (!mounted) return;
        setState(() {
          if (_road.text.isEmpty) _road.text = address.road;
          if (_area.text.isEmpty) _area.text = address.area;
          if (_pin.text.isEmpty) _pin.text = address.postcode;
          _lookup = address.isEmpty ? _Lookup.empty : _Lookup.filled;
          _notePrefilled();
        });
      });
    } else {
      _notePrefilled();
    }
  }

  /// Autofill hint for an address field, or none while the map lookup runs
  /// or when the field was pre-filled.
  List<String>? _hints(TextEditingController c, String hint) {
    if (_lookup == _Lookup.loading || _prefilled.contains(c)) return null;
    return [hint];
  }

  @override
  void dispose() {
    for (final c in [_name, _road, _area, _pin, _landmark]) {
      c.dispose();
    }
    super.dispose();
  }

  void _continue() {
    setState(() => _submitted = true);
    if (!_form.currentState!.validate()) return;
    widget.registration.update((d) {
      d.houseName = _name.text.trim();
      d.road = _road.text.trim();
      d.area = _area.text.trim();
      d.pinCode = _pin.text.trim();
      if (!widget.editingHouse) d.landmark = _landmark.text.trim();
    });
    if (widget.editing && context.canPop()) {
      context.pop(true); // saved
    } else {
      context.push(AppRoutes.regReview);
    }
  }

  Widget _field(
    String label,
    TextEditingController controller, {
    String? hint,
    String? helper,
    String? Function(String?)? validator,
    TextInputType? keyboard,
    List<TextInputFormatter>? formatters,
    bool optional = false,
    Iterable<String>? autofillHints,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              text: label,
              children: [
                if (optional)
                  TextSpan(
                    text: '  (optional)',
                    style: GeoText.note.copyWith(fontSize: 12),
                  ),
              ],
            ),
            style: GeoText.label,
          ),
          const SizedBox(height: 8),
          TextFormField(
            controller: controller,
            keyboardType: keyboard,
            autofillHints: autofillHints,
            inputFormatters: formatters,
            autovalidateMode: _submitted
                ? AutovalidateMode.onUserInteraction
                : AutovalidateMode.disabled,
            validator: validator,
            style: GeoText.input,
            decoration: InputDecoration(hintText: hint, helperText: helper),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final note = switch (_lookup) {
      _Lookup.loading => 'Looking up the road name from your pin…',
      _Lookup.filled => RegAddressScreen.filledNote,
      _Lookup.empty => RegAddressScreen.emptyNote,
      _Lookup.skipped => null,
    };
    return ScreenScaffold(
      onBack: () =>
          context.canPop() ? context.pop() : context.go(AppRoutes.regPin),
      backLabel: 'Back to entrance pin',
      fillViewport: true,
      // The resident's own address: the phone may offer saved road, area and
      // PIN. The app never asks Android to save new autofill data.
      body: AutofillGroup(
        onDisposeAction: AutofillContextAction.cancel,
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const StepEyebrow(step: 3, name: 'Details'),
              const SizedBox(height: 8),
              Semantics(
                header: true,
                child: Text(
                  'About your house',
                  style: GeoText.headline.copyWith(fontSize: 34),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Write it the way your postman would recognise it.',
                style: GeoText.bodyGrey.copyWith(fontSize: 14.5),
              ),
              if (note != null) ...[
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Row(
                    children: [
                      if (_lookup == _Lookup.loading)
                        const Padding(
                          padding: EdgeInsets.only(right: 8),
                          child: SizedBox.square(
                            dimension: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      Expanded(child: Text(note, style: GeoText.note)),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              _field(
                'House name or number',
                _name,
                hint: 'Rose Cottage',
                validator: (v) => (v ?? '').trim().isEmpty
                    ? 'Enter the house name or number.'
                    : null,
              ),
              _field(
                'Road or lane',
                _road,
                hint: 'Kozhithai Road',
                autofillHints: _hints(_road, AutofillHints.streetAddressLine1),
              ),
              _field(
                'Area',
                _area,
                hint: 'Mongam',
                autofillHints: _hints(_area, AutofillHints.streetAddressLine2),
              ),
              _field(
                'PIN code',
                _pin,
                hint: '676121',
                autofillHints: _hints(_pin, AutofillHints.postalCode),
                keyboard: TextInputType.number,
                formatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(6),
                ],
                validator: validatePinCode,
              ),
              if (!widget.editingHouse)
                _field(
                  'Nearby landmark',
                  _landmark,
                  hint: 'India Post, Olamathil',
                  helper: 'Helps delivery partners find your lane.',
                  optional: true,
                ),
              const Spacer(),
              const SizedBox(height: 8),
              PrimaryPillButton(
                label: widget.editingHouse ? 'Save changes' : 'Continue',
                onPressed: _continue,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
