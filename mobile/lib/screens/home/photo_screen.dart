import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../data/house_repository.dart';
import '../../photos/photo_capture.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';
import '../../widgets/geopost_widgets.dart';
import 'home_widgets.dart';

/// Photo and landmarks, design option B (r5 item 10).
///
/// A dark preview shows what an assigned delivery partner sees in the last
/// 50 metres (gate photo large, house photo inset, landmark chips) and
/// updates live. Gate photo (needed) and house photo (optional) come from
/// the camera or the gallery. Every photo has its metadata (including GPS)
/// removed before it is kept, and stays in memory for this session only.
class PhotoScreen extends StatefulWidget {
  const PhotoScreen({
    super.key,
    required this.repo,
    required this.camera,
    required this.photos,
  });

  final HouseRepository repo;
  final PhotoCapture camera;
  final SessionPhotos photos;

  static const suggestions = [
    'Blue gate',
    'Near the bus stop',
    'India Post',
    'Opposite the mosque',
    'Tea shop',
    'Big mango tree',
  ];
  static const privacyNote = 'No people or number plates. Location data is removed from photos.';
  static const noGatePhoto = 'No gate photo yet';

  @override
  State<PhotoScreen> createState() => _PhotoScreenState();
}

enum _Slot { gate, house }

class _PhotoScreenState extends State<PhotoScreen> {
  late final List<String> _landmarks = List.of(widget.repo.landmarks);
  final _input = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _message(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _pick(_Slot slot, PhotoSource source) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final result = await widget.camera.take(source: source);
      if (!mounted) return;
      if (result case PhotoTaken(:final bytes)) {
        setState(() {
          if (slot == _Slot.gate) {
            widget.photos.gate = bytes;
          } else {
            widget.photos.house = bytes;
          }
        });
      } else {
        _message(PhotoCopy.messageFor(result)!);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _close() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.houseId);
    }
  }

  void _add() {
    final error = LandmarkRules.validate(_input.text, _landmarks);
    setState(() {
      _error = error;
      if (error == null) {
        _landmarks.add(_input.text.trim());
        _input.clear();
      }
    });
  }

  bool _has(String landmark) => _landmarks.any((l) => l.toLowerCase() == landmark.toLowerCase());

  void _toggle(String suggestion) {
    setState(() {
      if (_has(suggestion)) {
        _landmarks.removeWhere((l) => l.toLowerCase() == suggestion.toLowerCase());
        _error = null;
      } else {
        _error = LandmarkRules.validate(suggestion, _landmarks);
        if (_error == null) _landmarks.add(suggestion);
      }
    });
  }

  // No snackbar here: it would float over the Save button. The chip
  // disappearing is the feedback.
  void _remove(String landmark) => setState(() => _landmarks.remove(landmark));

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.repo.saveLandmarks(_landmarks);
      if (!mounted) return;
      _message(
        widget.repo.isDemo
            ? 'Landmarks saved on this device only (demo).'
            : 'Landmarks saved.',
      );
      _close();
    } on HouseUnavailableException catch (e) {
      // Server mode (A2): not saved; the saved list shows again.
      if (!mounted) return;
      setState(() {
        _landmarks
          ..clear()
          ..addAll(widget.repo.landmarks);
      });
      _message(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _photoRow(_Slot slot) {
    final gate = slot == _Slot.gate;
    final bytes = gate ? widget.photos.gate : widget.photos.house;
    final name = gate ? 'gate' : 'house';
    final status = bytes != null
        ? 'Added · tap a button to replace'
        : gate
        ? 'Main photo · needed'
        : 'Optional';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          ExcludeSemantics(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Container(
                key: ValueKey('$name-thumb'),
                width: 56,
                height: 56,
                color: GeoColors.sand,
                child: bytes != null
                    ? Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true)
                    : Icon(gate ? Icons.door_front_door_outlined : Icons.home_outlined, color: GeoColors.grey),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(gate ? 'Gate photo' : 'House photo', style: GeoText.label.copyWith(fontSize: 15)),
                  Row(
                    children: [
                      if (bytes != null) ...[
                        const Icon(Icons.check_circle, size: 14, color: GeoColors.verifiedFg),
                        const SizedBox(width: 4),
                      ],
                      Flexible(child: Text(status, style: GeoText.note)),
                    ],
                  ),
                ],
              ),
            ),
          ),
          IconButton.outlined(
            tooltip: 'Take $name photo',
            onPressed: _busy ? null : () => _pick(slot, PhotoSource.camera),
            constraints: const BoxConstraints.tightFor(width: 48, height: 48),
            icon: const Icon(Icons.photo_camera_outlined),
          ),
          const SizedBox(width: 6),
          IconButton.outlined(
            tooltip: 'Upload $name photo from gallery',
            onPressed: _busy ? null : () => _pick(slot, PhotoSource.gallery),
            constraints: const BoxConstraints.tightFor(width: 48, height: 48),
            icon: const Icon(Icons.file_upload_outlined),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final gate = widget.photos.gate;
    final house = widget.photos.house;
    final done = [gate != null, house != null, _landmarks.isNotEmpty].where((x) => x).length;
    final custom = [
      for (final l in _landmarks)
        if (!PhotoScreen.suggestions.any((s) => s.toLowerCase() == l.toLowerCase())) l,
    ];
    return ScreenScaffold(
      onBack: _close,
      backLabel: 'Back to House ID',
      fillViewport: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text('Help them find you', style: GeoText.headline.copyWith(fontSize: 34)),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                key: const ValueKey('photo-progress'),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: done == 3 ? GeoColors.verifiedBg : GeoColors.sand,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  '$done of 3 done',
                  style: GeoText.chip.copyWith(color: done == 3 ? GeoColors.verifiedFg : GeoColors.text),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // Preview: what an assigned delivery partner sees.
          Semantics(
            container: true,
            label: 'Preview of what a delivery partner sees. '
                '${gate == null ? PhotoScreen.noGatePhoto : 'Gate photo added'}. '
                '${house == null ? '' : 'House photo added. '}'
                '${_landmarks.isEmpty ? 'No landmarks.' : 'Landmarks: ${_landmarks.join(', ')}.'}',
            excludeSemantics: true,
            child: Container(
              key: const ValueKey('photo-preview'),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: GeoColors.ink, borderRadius: BorderRadius.circular(GeoRadii.tile)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('PREVIEW · LAST 50 METRES', style: GeoText.eyebrow.copyWith(color: const Color(0xFFCFCAC0))),
                  const SizedBox(height: 10),
                  AspectRatio(
                    aspectRatio: 4 / 3,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (gate != null)
                            Image.memory(gate, key: const ValueKey('preview-gate'), fit: BoxFit.cover, gaplessPlayback: true)
                          else
                            Container(
                              color: const Color(0xFF2A2926),
                              alignment: Alignment.center,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.door_front_door_outlined, color: Color(0xFFCFCAC0), size: 30),
                                  const SizedBox(height: 6),
                                  Text(PhotoScreen.noGatePhoto, style: GeoText.label.copyWith(color: Colors.white)),
                                ],
                              ),
                            ),
                          if (house != null)
                            Positioned(
                              right: 10,
                              bottom: 10,
                              width: 88,
                              height: 66,
                              child: Container(
                                decoration: BoxDecoration(
                                  border: Border.all(color: Colors.white, width: 2),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: Image.memory(house, key: const ValueKey('preview-house'), fit: BoxFit.cover, gaplessPlayback: true),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (_landmarks.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      key: const ValueKey('preview-landmarks'),
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final l in _landmarks)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
                            child: Text(l, style: GeoText.chip.copyWith(color: GeoColors.text)),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          GeoCard(
            radius: GeoRadii.tile,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Column(
              children: [
                _photoRow(_Slot.gate),
                const Divider(color: Color(0xFFEEE9DF), height: 1),
                _photoRow(_Slot.house),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text('LANDMARKS', style: GeoText.eyebrow),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in PhotoScreen.suggestions)
                _SuggestionChip(label: s, selected: _has(s), onTap: () => _toggle(s)),
            ],
          ),
          if (custom.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final landmark in custom)
                  _LandmarkChip(label: landmark, onRemove: () => _remove(landmark)),
              ],
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _input,
            maxLength: LandmarkRules.maxLength,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _add(),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            style: GeoText.input,
            decoration: InputDecoration(
              hintText: 'Type your own landmark',
              errorText: _error,
              counterText: '',
              contentPadding: const EdgeInsets.fromLTRB(18, 14, 4, 14),
              border: _pill,
              enabledBorder: _pill,
              focusedBorder: _pill.copyWith(
                borderSide: const BorderSide(color: GeoColors.ink, width: 1.5),
              ),
              errorBorder: _pill.copyWith(
                borderSide: BorderSide(color: Theme.of(context).colorScheme.error),
              ),
              focusedErrorBorder: _pill.copyWith(
                borderSide: BorderSide(
                  color: Theme.of(context).colorScheme.error,
                  width: 1.5,
                ),
              ),
              suffixIcon: Padding(
                padding: const EdgeInsets.only(right: 2),
                child: IconButton.filled(
                  onPressed: _add,
                  tooltip: 'Add landmark',
                  style: IconButton.styleFrom(
                    backgroundColor: GeoColors.ink,
                    foregroundColor: GeoColors.card,
                  ),
                  icon: const Icon(Icons.add, size: 20),
                ),
              ),
            ),
          ),
          const Spacer(),
          const SizedBox(height: 14),
          PrimaryPillButton(label: 'Save', loading: _busy, height: GeoSizes.mainButtonHeight, onPressed: _save),
          const SizedBox(height: 8),
          Text(PhotoScreen.privacyNote, textAlign: TextAlign.center, style: GeoText.note),
        ],
      ),
    );
  }

  static final _pill = OutlineInputBorder(
    borderRadius: BorderRadius.circular(26),
    borderSide: const BorderSide(color: GeoColors.stone),
  );
}

/// Tap-to-add landmark suggestion; tap again to remove.
class _SuggestionChip extends StatelessWidget {
  const _SuggestionChip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? GeoColors.card : GeoColors.text;
    return Semantics(
      button: true,
      selected: selected,
      label: selected ? 'Remove $label' : 'Add $label',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: selected ? GeoColors.ink : GeoColors.card,
        shape: StadiumBorder(side: BorderSide(color: selected ? GeoColors.ink : GeoColors.stone)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: GeoSizes.minTouchTarget),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (selected) ...[
                    Icon(Icons.check, size: 16, color: fg),
                    const SizedBox(width: 6),
                  ],
                  Flexible(child: Text(selected ? label : '+ $label', style: GeoText.label.copyWith(fontSize: 14, color: fg))),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LandmarkChip extends StatelessWidget {
  const _LandmarkChip({required this.label, required this.onRemove});

  final String label;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Remove $label',
      excludeSemantics: true,
      onTap: onRemove,
      child: Material(
        color: GeoColors.card,
        shape: const StadiumBorder(
          side: BorderSide(color: GeoColors.ink, width: 1.5),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onRemove,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: GeoSizes.minTouchTarget),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(label, style: GeoText.label.copyWith(fontSize: 14)),
                  ),
                  const SizedBox(width: 8),
                  const Icon(Icons.close, size: 16, color: GeoColors.text),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
