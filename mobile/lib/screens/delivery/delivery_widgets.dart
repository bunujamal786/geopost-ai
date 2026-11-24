import 'package:flutter/material.dart';

import '../../data/delivery_repository.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';

/// Shared pieces for the r5 delivery screens. Status is never shown by colour
/// alone: every chip has a word and an icon.

enum ChipTone { clay, green, amber, neutral, dark }

({Color bg, Color fg}) toneColors(ChipTone tone) => switch (tone) {
  ChipTone.clay => (bg: GeoColors.clay, fg: GeoColors.card),
  ChipTone.green => (bg: GeoColors.verifiedBg, fg: GeoColors.verifiedFg),
  ChipTone.amber => (bg: GeoColors.amberBg, fg: GeoColors.amberFg),
  ChipTone.neutral => (bg: GeoColors.sand, fg: GeoColors.text),
  ChipTone.dark => (bg: GeoColors.ink, fg: GeoColors.card),
};

/// Small rounded chip with an icon and a word.
class ToneChip extends StatelessWidget {
  const ToneChip({super.key, required this.label, required this.tone, this.icon});

  final String label;
  final ChipTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = toneColors(tone);
    return Container(
      constraints: const BoxConstraints(minHeight: 26),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(13)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: c.fg),
            const SizedBox(width: 5),
          ],
          Flexible(child: Text(label, style: GeoText.chip.copyWith(color: c.fg))),
        ],
      ),
    );
  }
}

/// "Label checked": the partner saved the label match for this parcel.
class LabelCheckedChip extends StatelessWidget {
  const LabelCheckedChip({super.key});

  static const text = 'Label checked';

  @override
  Widget build(BuildContext context) =>
      const ToneChip(key: ValueKey('label-checked'), label: text, tone: ChipTone.green, icon: Icons.fact_check_outlined);
}

String jobStatusLabel(JobStatus s) => switch (s) {
  JobStatus.next => 'Next',
  JobStatus.queued => 'Queued',
  JobStatus.done => 'Done',
  JobStatus.problem => 'Problem',
  JobStatus.unmatched => 'Unmatched',
};

class JobStatusChip extends StatelessWidget {
  const JobStatusChip(this.status, {super.key});

  final JobStatus status;

  @override
  Widget build(BuildContext context) => ToneChip(
    label: jobStatusLabel(status),
    tone: switch (status) {
      JobStatus.next => ChipTone.clay,
      JobStatus.done => ChipTone.green,
      JobStatus.problem => ChipTone.amber,
      JobStatus.queued || JobStatus.unmatched => ChipTone.neutral,
    },
    icon: switch (status) {
      JobStatus.next => Icons.arrow_forward,
      JobStatus.queued => Icons.schedule,
      JobStatus.done => Icons.check,
      JobStatus.problem => Icons.error_outline,
      JobStatus.unmatched => Icons.help_outline,
    },
  );
}

/// 48 px selectable chip (filters, "Search in", "Handed to").
class SelectChip extends StatelessWidget {
  const SelectChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
    this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? GeoColors.card : GeoColors.text;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onSelected,
      child: Material(
        color: selected ? GeoColors.ink : GeoColors.card,
        shape: StadiumBorder(side: BorderSide(color: selected ? GeoColors.ink : GeoColors.stone)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onSelected,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: GeoSizes.minTouchTarget, minWidth: GeoSizes.minTouchTarget),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (selected) ...[
                    Icon(icon ?? Icons.check, size: 16, color: fg),
                    const SizedBox(width: 6),
                  ] else if (icon != null) ...[
                    Icon(icon, size: 16, color: fg),
                    const SizedBox(width: 6),
                  ],
                  Flexible(child: Text(label, style: GeoText.label.copyWith(fontSize: 14, color: fg))),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Round number badge for a parcel card.
class NumberBadge extends StatelessWidget {
  const NumberBadge(this.number, {super.key, this.highlight = false});

  final int number;
  final bool highlight;

  @override
  Widget build(BuildContext context) => Container(
    width: 34,
    height: 34,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: highlight ? GeoColors.clay : GeoColors.sand,
      border: Border.all(color: highlight ? GeoColors.clay : GeoColors.stone),
    ),
    child: Text(
      '$number',
      style: GeoText.label.copyWith(fontSize: 15, color: highlight ? GeoColors.card : GeoColors.text),
    ),
  );
}
