import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../data/house_repository.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';
import '../../widgets/geopost_widgets.dart';
import 'home_widgets.dart';

/// Share securely (docs/design/screens/Share.dc.html). Builds a
/// [ShareRequest]; the demo repository never creates a link.
class ShareScreen extends StatefulWidget {
  const ShareScreen({super.key, required this.repo});

  final HouseRepository repo;

  @override
  State<ShareScreen> createState() => _ShareScreenState();
}

class _ShareScreenState extends State<ShareScreen> {
  ShareRecipient _recipient = ShareRecipient.deliveryPartner;
  ShareDuration _duration = ShareDuration.oneDay;
  bool _landmarks = true;
  bool _photo = false;
  bool _busy = false;

  void _close() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.houseId);
    }
  }

  Future<void> _create() async {
    if (_busy) return;
    setState(() => _busy = true);
    final request = ShareRequest(
      recipient: _recipient,
      duration: _duration,
      includeLandmarks: _landmarks,
      includePhoto: _photo && widget.repo.hasEntrancePhoto,
    );
    try {
      await widget.repo.createShareLink(request);
      if (mounted) _close();
    } on HouseUnavailableException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final house = widget.repo.house;
    final hasPhoto = widget.repo.hasEntrancePhoto;

    return ScreenScaffold(
      onBack: _close,
      backLabel: 'Back to House ID',
      fillViewport: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 4),
          Semantics(
            header: true,
            child: Text(
              'Share securely',
              style: GeoText.headline.copyWith(fontSize: 36, height: 1.08),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Give someone temporary access to ${house.name}. '
            'Your coordinates are never sent as text.',
            style: GeoText.bodyGrey.copyWith(height: 1.45),
          ),
          if (widget.repo.isDemo) ...[
            const SizedBox(height: 16),
            const DemoNotice(
              title: 'Demo',
              text: 'No link is created yet. Secure sharing needs the backend.',
            ),
          ],
          const SizedBox(height: 22),
          Text('WHO IS IT FOR', style: GeoText.eyebrow),
          const SizedBox(height: 10),
          _ChoiceRow<ShareRecipient>(
            values: ShareRecipient.values,
            selected: _recipient,
            label: (r) => r.label,
            onSelected: (r) => setState(() => _recipient = r),
          ),
          const SizedBox(height: 22),
          Text('ACCESS LASTS', style: GeoText.eyebrow),
          const SizedBox(height: 10),
          _ChoiceRow<ShareDuration>(
            values: ShareDuration.values,
            selected: _duration,
            label: (d) => d.label,
            onSelected: (d) => setState(() => _duration = d),
          ),
          const SizedBox(height: 22),
          Text('THEY CAN SEE', style: GeoText.eyebrow),
          const SizedBox(height: 10),
          GeoCard(
            radius: GeoRadii.tile,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Column(
              children: [
                const _RevealRow(
                  title: 'Entrance gate',
                  hint: 'Shown as a pin in their navigation. Always included.',
                  value: true,
                  onChanged: null,
                ),
                const Divider(color: Color(0xFFEEE9DF)),
                _RevealRow(
                  title: 'Nearby landmarks',
                  hint: 'Helps them find the lane.',
                  value: _landmarks,
                  onChanged: (v) => setState(() => _landmarks = v),
                ),
                const Divider(color: Color(0xFFEEE9DF)),
                _RevealRow(
                  title: 'Entrance photo',
                  hint: hasPhoto
                      ? 'Only if you added one.'
                      : 'Add a photo first, from Photo and landmarks.',
                  value: _photo && hasPhoto,
                  onChanged: hasPhoto ? (v) => setState(() => _photo = v) : null,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          LockNote(
            'Link expires in ${_duration.label}. '
            'You can revoke it at any time from this card.',
          ),
          const Spacer(),
          const SizedBox(height: 18),
          PrimaryPillButton(
            label: 'Create secure link',
            icon: Icons.link,
            loading: _busy,
            onPressed: _create,
          ),
          const SizedBox(height: 4),
          Center(
            child: TextButton(
              onPressed: _close,
              style: TextButton.styleFrom(foregroundColor: GeoColors.grey),
              child: const Text('Cancel'),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChoiceRow<T> extends StatelessWidget {
  const _ChoiceRow({
    required this.values,
    required this.selected,
    required this.label,
    required this.onSelected,
  });

  final List<T> values;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < values.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: ChoicePill(
                label: label(values[i]),
                selected: values[i] == selected,
                onSelected: () => onSelected(values[i]),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _RevealRow extends StatelessWidget {
  const _RevealRow({
    required this.title,
    required this.hint,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String hint;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: GeoText.label.copyWith(fontSize: 15)),
                    const SizedBox(height: 2),
                    Text(hint, style: GeoText.note.copyWith(height: 1.35)),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            GeoSwitch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}
