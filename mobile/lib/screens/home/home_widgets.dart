import 'package:flutter/material.dart';

import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';

/// 48 px round, white, stone-bordered icon button with an accessible label.
class RoundIconButton extends StatelessWidget {
  const RoundIconButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.badge = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  /// Small ink dot (e.g. unread notifications). Not coral: coral is
  /// reserved for the wordmark dot and the lock icon.
  final bool badge;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onPressed,
      child: Material(
        color: GeoColors.card,
        shape: const CircleBorder(side: BorderSide(color: GeoColors.stone)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox.square(
            dimension: GeoSizes.minTouchTarget,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(icon, size: 20, color: GeoColors.text),
                if (badge)
                  Positioned(
                    top: 11,
                    right: 12,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: GeoColors.ink,
                        shape: BoxShape.circle,
                        border: Border.all(color: GeoColors.card, width: 1.5),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// White card with a stone border and the given radius.
class GeoCard extends StatelessWidget {
  const GeoCard({
    super.key,
    required this.child,
    this.radius = GeoRadii.card,
    this.padding = const EdgeInsets.all(GeoSizes.cardPadding),
    this.onTap,
    this.semanticLabel,
    this.flat = false,
  });

  /// No border or rounded corners (a section inside another card).
  final bool flat;
  final Widget child;
  final double radius;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final ShapeBorder shape = flat
        ? const RoundedRectangleBorder()
        : RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius),
            side: const BorderSide(color: GeoColors.stone),
          );
    Widget card = Material(
      color: GeoColors.card,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: onTap == null
          ? Padding(padding: padding, child: child)
          : InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
    );
    if (semanticLabel != null) {
      card = Semantics(
        button: onTap != null,
        label: semanticLabel,
        excludeSemantics: true,
        onTap: onTap,
        child: card,
      );
    }
    return card;
  }
}

/// Horizontal dashed rule (stone), as used inside the house cards.
class DashedDivider extends StatelessWidget {
  const DashedDivider({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox(
    height: 1,
    width: double.infinity,
    child: CustomPaint(painter: _DashedLinePainter()),
  );
}

class _DashedLinePainter extends CustomPainter {
  const _DashedLinePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = GeoColors.stone
      ..strokeWidth = 1;
    for (double x = 0; x < size.width; x += 6) {
      canvas.drawLine(Offset(x, 0.5), Offset((x + 3).clamp(0, size.width), 0.5), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Dashed rounded border, used by "Register another house" and the empty
/// photo box.
class DashedBorder extends StatelessWidget {
  const DashedBorder({
    super.key,
    required this.child,
    this.radius = GeoRadii.tile,
    this.color = GeoColors.dashed,
  });

  final Widget child;
  final double radius;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _DashedRRectPainter(radius: radius, color: color),
    child: child,
  );
}

class _DashedRRectPainter extends CustomPainter {
  const _DashedRRectPainter({required this.radius, required this.color});

  final double radius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    ).deflate(0.75);
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      for (double d = 0; d < metric.length; d += 9) {
        canvas.drawPath(metric.extractPath(d, d + 5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRRectPainter old) =>
      old.radius != radius || old.color != color;
}

/// Scrollable column that fills at least the visible height, so a Spacer
/// can push the last items to the bottom (same as ScreenScaffold.fillViewport).
class FillViewportScroll extends StatelessWidget {
  const FillViewportScroll({super.key, required this.child, this.padding});

  final Widget child;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: IntrinsicHeight(
            child: Padding(padding: padding ?? EdgeInsets.zero, child: child),
          ),
        ),
      ),
    );
  }
}

/// Pill-shaped toggle used for single-choice options (Share screen).
class ChoicePill extends StatelessWidget {
  const ChoicePill({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
    this.emoji,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;

  /// Optional decoration before the label (not read by screen readers; the
  /// pill's accessible label is [label]).
  final String? emoji;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: label,
      excludeSemantics: true,
      onTap: onSelected,
      child: Material(
        color: selected ? GeoColors.ink : GeoColors.card,
        shape: StadiumBorder(
          side: BorderSide(
            color: selected ? GeoColors.ink : GeoColors.stone,
            width: 1.5,
          ),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onSelected,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: GeoSizes.minTouchTarget),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (emoji != null) ...[
                      Text(emoji!, style: const TextStyle(fontSize: 15)),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        textAlign: TextAlign.center,
                        style: GeoText.label.copyWith(
                          fontSize: 14,
                          color: selected ? GeoColors.card : GeoColors.text,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Small outlined pill button (44 px in the design, 48 px here).
class SmallOutlinePill extends StatelessWidget {
  const SmallOutlinePill({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: icon == null ? null : Icon(icon, size: 18),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(GeoSizes.minTouchTarget, GeoSizes.minTouchTarget),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        textStyle: GeoText.label.copyWith(fontSize: 13.5),
        side: BorderSide(
          color: onPressed == null ? GeoColors.stone : GeoColors.ink,
          width: 1.5,
        ),
      ),
    );
  }
}

/// Ink-on-white switch used for "They can see" rows.
class GeoSwitch extends StatelessWidget {
  const GeoSwitch({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Switch(
      value: value,
      onChanged: onChanged,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      thumbColor: const WidgetStatePropertyAll(GeoColors.card),
      trackColor: WidgetStateProperty.resolveWith((states) {
        final on = states.contains(WidgetState.selected);
        final disabled = states.contains(WidgetState.disabled);
        if (on) return disabled ? GeoColors.grey : GeoColors.ink;
        return const Color(0xFFC9C4BA);
      }),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    );
  }
}

/// Grey "Pending verification" chip: the House ID exists but the pilot team
/// has not reviewed it yet (never shown as Verified).
class PendingChip extends StatelessWidget {
  const PendingChip({super.key});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Pending verification by the pilot team',
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: 28),
        padding: const EdgeInsets.fromLTRB(8, 4, 12, 4),
        decoration: BoxDecoration(
          color: GeoColors.sand,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: GeoColors.stone),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.schedule, size: 14, color: GeoColors.grey),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                'Pending verification',
                style: GeoText.chip.copyWith(color: GeoColors.text),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
