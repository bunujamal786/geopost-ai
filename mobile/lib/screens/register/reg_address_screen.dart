import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../app/session.dart';
import '../../data/registration_repository.dart';
import '../../photos/photo_capture.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';
import '../../widgets/geopost_widgets.dart';
import 'reg_widgets.dart';

enum _Lookup { loading, filled, empty, skipped }

enum _F { name, road, area, pin }

/// Step 3 of 4: "About your house". Road, area and PIN code are pre-filled
/// from the confirmed pin when the map has names there. When it does not
/// (common in Mongam) the fields stay empty and the resident types them.
///
/// r7 (owner): all four fields are required (PIN exactly 6 digits) and
/// "Continue" stays disabled until they are valid. A short hint shows under
/// a field only after the resident has touched it. The landmark stays
/// optional. An optional gate photo can be added here (not in the owner's
/// "Edit house details" mode: photos are edited on Photo and landmarks).
class RegAddressScreen extends StatefulWidget {
  const RegAddressScreen({
    super.key,
    required this.registration,
    required this.reverse,
    this.editing = false,
    this.editingHouse = false,
    this.camera,
    this.photos,
    this.session,
  });

  final RegistrationRepository registration;
  final ReverseGeocoder reverse;
  final bool editing;

  /// Owner edit from House ID: no landmark field and no gate photo
  /// (both are edited under Photo and landmarks); button "Save changes".
  final bool editingHouse;

  /// Gate photo (camera or gallery, metadata removed). Null: no photo
  /// section.
  final PhotoCapture? camera;

  /// The house's photos for this session (the same record Photo and
  /// landmarks uses).
  final SessionPhotos? photos;

  /// Holds the call consent (r7). Null: no call checkbox.
  final AppSession? session;

  static const callConsent = 'Delivery partners may call me about a parcel. My number stays hidden.';

  static const filledNote = 'Filled in from your pin. Check and correct anything.';
  static const emptyNote =
      'The map has no road name here. Please type the road, area and PIN code.';
  static const gatePhotoLine = 'Helps the delivery partner find your gate.';
  static const allRequired = 'Fill in all four: house name, road, area and a 6-digit PIN.';

  static String? validateName(String? v) =>
      (v ?? '').trim().isEmpty ? 'Enter the house name or number.' : null;
  static String? validateRoad(String? v) => (v ?? '').trim().isEmpty ? 'Enter the road or lane.' : null;
  static String? validateArea(String? v) =>
      (v ?? '').trim().isEmpty ? 'Enter the area or locality.' : null;
  static String? validatePin(String? v) {
    final t = (v ?? '').trim();
    if (t.isEmpty) return 'Enter the 6-digit PIN code.';
    return validatePinCode(t);
  }

  @override
  State<RegAddressScreen> createState() => _RegAddressScreenState();
}

class _RegAddressScreenState extends State<RegAddressScreen> {
  late final RegistrationDraft _d = widget.registration.draft;
  late final _name = TextEditingController(text: _d.houseName);
  late final _road = TextEditingController(text: _d.road);
  late final _area = TextEditingController(text: _d.area);
  late final _pin = TextEditingController(text: _d.pinCode);
  late final _landmark = TextEditingController(text: _d.landmark);
  late final Map<_F, TextEditingController> _c = {
    _F.name: _name,
    _F.road: _road,
    _F.area: _area,
    _F.pin: _pin,
  };
  final Map<_F, FocusNode> _focus = {for (final f in _F.values) f: FocusNode()};

  /// Fields the resident has touched (typed in, or focused and left).
  final Set<_F> _touched = {};
  _Lookup _lookup = _Lookup.skipped;
  bool _photoBusy = false;

  /// Unticked by default; saved on Continue (withdrawable in Settings).
  late bool _allowCalls = widget.session?.callsAllowed ?? false;

  /// Fields that held text from the draft or the map when the screen
  /// settled. They get no autofill hint, so a phone autofill suggestion can
  /// never overwrite what the map filled in: autofill only helps empty fields.
  final Set<TextEditingController> _prefilled = {};

  void _notePrefilled() {
    _prefilled
      ..clear()
      ..addAll([_road, _area, _pin].where((c) => c.text.isNotEmpty));
  }

  static String? _validate(_F f, String text) => switch (f) {
    _F.name => RegAddressScreen.validateName(text),
    _F.road => RegAddressScreen.validateRoad(text),
    _F.area => RegAddressScreen.validateArea(text),
    _F.pin => RegAddressScreen.validatePin(text),
  };

  bool get _allValid => _F.values.every((f) => _validate(f, _c[f]!.text) == null);

  bool get _photoSection => !widget.editingHouse && widget.camera != null && widget.photos != null;

  @override
  void initState() {
    super.initState();
    for (final f in _F.values) {
      _c[f]!.addListener(_refresh);
      _focus[f]!.addListener(() {
        if (!_focus[f]!.hasFocus && !_touched.contains(f)) setState(() => _touched.add(f));
      });
    }
    final pin = _d.confirmedEntrance;
    final needsLookup = _road.text.isEmpty && _area.text.isEmpty && _pin.text.isEmpty;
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

  void _refresh() {
    if (mounted) setState(() {});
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
    for (final f in _focus.values) {
      f.dispose();
    }
    super.dispose();
  }

  void _continue() {
    if (!_allValid) return;
    widget.registration.update((d) {
      d.houseName = _name.text.trim();
      d.road = _road.text.trim();
      d.area = _area.text.trim();
      d.pinCode = _pin.text.trim();
      if (!widget.editingHouse) d.landmark = _landmark.text.trim();
    });
    if (!widget.editingHouse) widget.session?.setCallsAllowed(_allowCalls);
    if (widget.editing && context.canPop()) {
      context.pop(true); // saved
    } else {
      context.push(AppRoutes.regReview);
    }
  }

  Future<void> _pickGate(PhotoSource source) async {
    if (_photoBusy) return;
    setState(() => _photoBusy = true);
    try {
      final result = await widget.camera!.take(source: source);
      if (!mounted) return;
      if (result case PhotoTaken(:final bytes)) {
        widget.photos!.gate = bytes;
      } else {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(PhotoCopy.messageFor(result)!)));
      }
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  Widget _label(String label, {bool optional = false}) => Text.rich(
    TextSpan(
      text: label,
      children: [
        if (optional) TextSpan(text: '  (optional)', style: GeoText.note.copyWith(fontSize: 12)),
      ],
    ),
    style: GeoText.label,
  );

  Widget _field(
    _F f,
    String label, {
    String? hint,
    TextInputType? keyboard,
    List<TextInputFormatter>? formatters,
    Iterable<String>? autofillHints,
  }) {
    final c = _c[f]!;
    final error = _touched.contains(f) ? _validate(f, c.text) : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _label(label),
          const SizedBox(height: 8),
          TextField(
            key: ValueKey('address-${f.name}'),
            controller: c,
            focusNode: _focus[f],
            keyboardType: keyboard,
            inputFormatters: formatters,
            autofillHints: autofillHints,
            onChanged: (_) {
              if (!_touched.contains(f)) setState(() => _touched.add(f));
            },
            style: GeoText.input,
            decoration: InputDecoration(hintText: hint, errorText: error),
          ),
        ],
      ),
    );
  }

  Widget _gatePhoto() {
    final bytes = widget.photos!.gate;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _label('Gate photo', optional: true),
          const SizedBox(height: 4),
          Text(RegAddressScreen.gatePhotoLine, style: GeoText.note),
          const SizedBox(height: 8),
          if (bytes != null) ...[
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.memory(
                    bytes,
                    key: const ValueKey('reg-gate-preview'),
                    width: 72,
                    height: 72,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    excludeFromSemantics: true,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text('Gate photo added', style: GeoText.label.copyWith(fontSize: 15))),
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: _photoBusy ? null : () => widget.photos!.gate = null,
                  child: const Text('Remove'),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          Row(
            children: [
              Expanded(
                child: OutlinePillButton(
                  label: 'Take',
                  icon: Icons.photo_camera_outlined,
                  onPressed: _photoBusy ? null : () => _pickGate(PhotoSource.camera),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinePillButton(
                  label: 'Upload',
                  icon: Icons.file_upload_outlined,
                  onPressed: _photoBusy ? null : () => _pickGate(PhotoSource.gallery),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Location data is removed from photos. '
            '${widget.registration.isDemo ? PhotoCopy.sessionOnly : PhotoCopy.onServer}',
            style: GeoText.note,
          ),
        ],
      ),
    );
  }

  Widget _body() {
    final note = switch (_lookup) {
      _Lookup.loading => 'Looking up the road name from your pin…',
      _Lookup.filled => RegAddressScreen.filledNote,
      _Lookup.empty => RegAddressScreen.emptyNote,
      _Lookup.skipped => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const StepEyebrow(step: 3, name: 'Details'),
        const SizedBox(height: 8),
        Semantics(
          header: true,
          child: Text('About your house', style: GeoText.headline.copyWith(fontSize: 34)),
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
        _field(_F.name, 'House name or number', hint: 'Rose Cottage'),
        _field(
          _F.road,
          'Road or lane',
          hint: 'Kozhithai Road',
          autofillHints: _hints(_road, AutofillHints.streetAddressLine1),
        ),
        _field(
          _F.area,
          'Area / locality',
          hint: 'Mongam',
          autofillHints: _hints(_area, AutofillHints.streetAddressLine2),
        ),
        _field(
          _F.pin,
          'PIN code',
          hint: '676121',
          keyboard: TextInputType.number,
          autofillHints: _hints(_pin, AutofillHints.postalCode),
          formatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(6),
          ],
        ),
        if (!widget.editingHouse)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _label('Nearby landmark', optional: true),
                const SizedBox(height: 8),
                TextField(
                  key: const ValueKey('address-landmark'),
                  controller: _landmark,
                  style: GeoText.input,
                  decoration: const InputDecoration(
                    hintText: 'India Post, Olamathil',
                    helperText: 'Helps delivery partners find your lane.',
                  ),
                ),
              ],
            ),
          ),
        if (_photoSection) _gatePhoto(),
        if (!widget.editingHouse && widget.session != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: MergeSemantics(
              child: InkWell(
                onTap: () => setState(() => _allowCalls = !_allowCalls),
                borderRadius: BorderRadius.circular(12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Checkbox(
                      key: const ValueKey('allow-calls'),
                      value: _allowCalls,
                      onChanged: (v) => setState(() => _allowCalls = v ?? false),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(RegAddressScreen.callConsent, style: GeoText.body.copyWith(fontSize: 14.5)),
                            const SizedBox(height: 2),
                            Text('You can turn this off any time in Settings.', style: GeoText.note),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        const Spacer(),
        const SizedBox(height: 8),
        PrimaryPillButton(
          label: widget.editingHouse ? 'Save changes' : 'Continue',
          onPressed: _allValid ? _continue : null,
        ),
        if (!_allValid) ...[
          const SizedBox(height: 6),
          Text(
            RegAddressScreen.allRequired,
            textAlign: TextAlign.center,
            style: GeoText.note.copyWith(color: GeoColors.grey),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final photos = widget.photos;
    return ScreenScaffold(
      onBack: () => context.canPop() ? context.pop() : context.go(AppRoutes.regPin),
      backLabel: 'Back to entrance pin',
      fillViewport: true,
      // The resident's own address: the phone may offer saved road, area and
      // PIN. The app never asks Android to save new autofill data.
      body: AutofillGroup(
        onDisposeAction: AutofillContextAction.cancel,
        child: photos == null ? _body() : ListenableBuilder(listenable: photos, builder: (_, _) => _body()),
      ),
    );
  }
}
