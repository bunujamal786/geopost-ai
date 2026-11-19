import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../data/house_repository.dart';
import '../../photos/photo_capture.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';
import '../../widgets/geopost_widgets.dart';
import 'home_widgets.dart';

/// Photo and landmarks (docs/design/screens/Photo.dc.html). The gate photo
/// is taken with the phone camera and kept in memory for this session only
/// (never uploaded or logged); landmarks are saved through the repository.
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

  @override
  State<PhotoScreen> createState() => _PhotoScreenState();
}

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

  Future<void> _takePhoto() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final result = await widget.camera.take();
      if (!mounted) return;
      switch (result) {
        case PhotoTaken(:final bytes):
          setState(() => widget.photos.gate = bytes);
        case PhotoCancelled():
          _message(PhotoCopy.cancelled);
        case PhotoFailed():
          _message(PhotoCopy.failed);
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
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ScreenScaffold(
      onBack: _close,
      backLabel: 'Back to House ID',
      fillViewport: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Help them find you',
              style: GeoText.headline.copyWith(fontSize: 36),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'A photo of your gate and a few landmarks make the last 50 metres easy.',
            style: GeoText.bodyGrey.copyWith(fontSize: 14.5, height: 1.45),
          ),
          const SizedBox(height: 18),
          Text('ENTRANCE PHOTO', style: GeoText.eyebrow),
          const SizedBox(height: 10),
          DashedBorder(
            radius: 24,
            child: Container(
              constraints: const BoxConstraints(minHeight: 168),
              padding: const EdgeInsets.all(16),
              alignment: Alignment.center,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.photos.gate case final gate?)
                    ExcludeSemantics(
                      child: ClipRRect(
                        key: const ValueKey('gate-photo'),
                        borderRadius: BorderRadius.circular(16),
                        child: Image.memory(
                          gate,
                          height: 140,
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                        ),
                      ),
                    )
                  else
                    const Icon(
                      Icons.photo_camera_outlined,
                      size: 28,
                      color: GeoColors.grey,
                    ),
                  const SizedBox(height: 10),
                  SmallOutlinePill(
                    label: widget.photos.gate == null
                        ? 'Take a photo'
                        : 'Retake photo',
                    onPressed: _busy ? null : _takePhoto,
                  ),
                  if (widget.photos.gate != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      PhotoCopy.sessionOnly,
                      style: GeoText.note,
                      textAlign: TextAlign.center,
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Photograph the gate only. Keep people and number plates out of '
            'the frame.',
            style: GeoText.note,
          ),
          const SizedBox(height: 20),
          Text('LANDMARKS', style: GeoText.eyebrow),
          const SizedBox(height: 10),
          if (_landmarks.isEmpty)
            Text('No landmarks yet.', style: GeoText.note)
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final landmark in _landmarks)
                  _LandmarkChip(label: landmark, onRemove: () => _remove(landmark)),
              ],
            ),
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
              hintText: 'Add a landmark',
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
          PrimaryPillButton(label: 'Save', loading: _busy, onPressed: _save),
        ],
      ),
    );
  }

  static final _pill = OutlineInputBorder(
    borderRadius: BorderRadius.circular(26),
    borderSide: const BorderSide(color: GeoColors.stone),
  );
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
