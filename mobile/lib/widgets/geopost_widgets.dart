import 'package:flutter/material.dart';

import '../theme/geopost_text.dart';
import '../theme/geopost_tokens.dart';

/// Coral dot plus the GEOPOST wordmark. One of the two places coral may appear.
class WordmarkDot extends StatelessWidget {
  const WordmarkDot({super.key, this.suffix});

  /// Optional grey text after the wordmark, e.g. "· Design spec".
  final String? suffix;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      label: suffix == null ? 'GEOPOST' : 'GEOPOST $suffix',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: const BoxDecoration(
              color: GeoColors.coral,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              'GEOPOST',
              style: GeoText.wordmark,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.fade,
            ),
          ),
          if (suffix != null) ...[
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                suffix!,
                overflow: TextOverflow.ellipsis,
                style: GeoText.wordmark.withWeight(FontWeight.w400).copyWith(
                  letterSpacing: 0.04 * 12,
                  color: GeoColors.grey,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PillButton extends StatelessWidget {
  const _PillButton({
    required this.label,
    required this.onPressed,
    required this.filled,
    this.icon,
    this.loading = false,
    this.semanticLabel,
    this.height = GeoSizes.buttonHeight,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool filled;
  final double height;
  final IconData? icon;
  final bool loading;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final foreground = filled ? GeoColors.card : GeoColors.ink;
    final Widget content = loading
        ? SizedBox.square(
            dimension: 22,
            child: CircularProgressIndicator(strokeWidth: 2.2, color: foreground),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 20, color: foreground),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: GeoText.button.copyWith(color: foreground),
                ),
              ),
            ],
          );

    final style = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size(double.infinity, height)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      ),
      shape: const WidgetStatePropertyAll(StadiumBorder()),
      elevation: const WidgetStatePropertyAll(0),
      backgroundColor: WidgetStateProperty.resolveWith((states) {
        if (!filled) {
          return states.contains(WidgetState.pressed)
              ? GeoColors.sand
              : Colors.transparent;
        }
        if (states.contains(WidgetState.disabled)) {
          return GeoColors.ink.withValues(alpha: 0.38);
        }
        return states.contains(WidgetState.pressed)
            ? Colors.black
            : GeoColors.ink;
      }),
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      side: filled
          ? null
          : WidgetStateProperty.resolveWith(
              (states) => BorderSide(
                color: states.contains(WidgetState.disabled)
                    ? GeoColors.stone
                    : GeoColors.ink,
                width: GeoSizes.outlineButtonBorder,
              ),
            ),
    );

    final onTap = loading ? null : onPressed;
    final button = filled
        ? FilledButton(onPressed: onTap, style: style, child: content)
        : OutlinedButton(onPressed: onTap, style: style, child: content);

    return Semantics(
      button: true,
      enabled: onTap != null,
      label: semanticLabel ?? label,
      excludeSemantics: true,
      onTap: onTap,
      child: SizedBox(width: double.infinity, child: button),
    );
  }
}

/// Black, full-width, 56 px pill button for the main action on a screen.
class PrimaryPillButton extends StatelessWidget {
  const PrimaryPillButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.semanticLabel,
    this.height = GeoSizes.buttonHeight,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;
  final String? semanticLabel;

  /// 56 px by default; [GeoSizes.mainButtonHeight] on r5 delivery screens.
  final double height;

  @override
  Widget build(BuildContext context) => _PillButton(
    label: label,
    onPressed: onPressed,
    filled: true,
    icon: icon,
    loading: loading,
    semanticLabel: semanticLabel,
    height: height,
  );
}

/// Ink-outlined, full-width, 56 px pill button for the secondary action.
class OutlinePillButton extends StatelessWidget {
  const OutlinePillButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.semanticLabel,
    this.height = GeoSizes.buttonHeight,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;
  final String? semanticLabel;
  final double height;

  @override
  Widget build(BuildContext context) => _PillButton(
    label: label,
    onPressed: onPressed,
    filled: false,
    icon: icon,
    loading: loading,
    semanticLabel: semanticLabel,
    height: height,
  );
}

/// Green "Verified" chip.
///
/// Design fix 3: "Verified" means the pilot team reviewed the record. It does
/// not prove ownership, and the accessible label says so.
class VerifiedChip extends StatelessWidget {
  const VerifiedChip({super.key, this.label = 'Verified'});

  final String label;

  static const meaning =
      'Record reviewed by the GEOPOST pilot team. This does not prove ownership.';

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: meaning,
      excludeFromSemantics: true,
      child: Semantics(
        label: '$label. $meaning',
        excludeSemantics: true,
        child: Container(
          constraints: const BoxConstraints(minHeight: 28),
          padding: const EdgeInsets.fromLTRB(8, 4, 12, 4),
          decoration: BoxDecoration(
            color: GeoColors.verifiedBg,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.check, size: 14, color: GeoColors.verifiedFg),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  style: GeoText.chip.copyWith(color: GeoColors.verifiedFg),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Coral lock icon with a short grey privacy note. The second of the two
/// places coral may appear on a screen.
class LockNote extends StatelessWidget {
  const LockNote(this.text, {super.key, this.textAlign = TextAlign.start});

  final String text;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Privacy note: $text',
      excludeSemantics: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(Icons.lock_outline, size: 14, color: GeoColors.coral),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(text, textAlign: textAlign, style: GeoText.note),
          ),
        ],
      ),
    );
  }
}

/// Grey, bordered notice that marks demo-only behaviour (e.g. fake sign-in).
/// Deliberately not coral: coral is reserved for the wordmark dot and lock.
class DemoNotice extends StatelessWidget {
  const DemoNotice({super.key, required this.title, required this.text});

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$title. $text',
      excludeSemantics: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: GeoColors.sand,
          borderRadius: BorderRadius.circular(GeoRadii.field),
          border: Border.all(color: GeoColors.stone),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title.toUpperCase(), style: GeoText.eyebrow.copyWith(color: GeoColors.text)),
            const SizedBox(height: 4),
            Text(text, style: GeoText.note),
          ],
        ),
      ),
    );
  }
}

/// 48 px round back button used in the screen header.
class GeoBackButton extends StatelessWidget {
  const GeoBackButton({super.key, required this.onPressed, this.label = 'Back'});

  final VoidCallback onPressed;
  final String label;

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
          child: const SizedBox.square(
            dimension: GeoSizes.minTouchTarget,
            child: Icon(Icons.chevron_left, size: 22, color: GeoColors.text),
          ),
        ),
      ),
    );
  }
}

/// Standard GEOPOST screen frame: paper ground, a 48 px header row and a
/// scrollable body, with an optional pinned bottom area for the main buttons.
///
/// With [onBack] the header shows a round back button and a centred wordmark;
/// without it the wordmark sits at the start, as on Welcome and Home.
class ScreenScaffold extends StatelessWidget {
  const ScreenScaffold({
    super.key,
    required this.body,
    this.onBack,
    this.backLabel = 'Back',
    this.trailing,
    this.bottom,
    this.bottomNavigationBar,
    this.showWordmark = true,
    this.wordmarkSuffix,
    this.scrollable = true,
    this.fillViewport = false,
    this.padding = const EdgeInsets.fromLTRB(
      GeoSizes.screenGutter,
      20,
      GeoSizes.screenGutter,
      0,
    ),
  });

  final Widget body;
  final VoidCallback? onBack;
  final String backLabel;

  /// Widget at the end of the header (e.g. an account avatar). Must keep a
  /// 48 px target and its own accessible label.
  final Widget? trailing;

  /// Pinned under the scrollable body, e.g. Primary/Outline pill buttons.
  final Widget? bottom;
  final Widget? bottomNavigationBar;
  final bool showWordmark;

  /// Grey text after the wordmark, e.g. "· Delivery".
  final String? wordmarkSuffix;
  final bool scrollable;

  /// Scrollable body that is at least as tall as the screen; the body must be
  /// a Column and may use Spacer. Takes precedence over [scrollable].
  final bool fillViewport;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final header = SizedBox(
      height: GeoSizes.minTouchTarget,
      child: onBack == null
          ? Row(
              children: [
                // The wordmark takes all space left by [trailing] (a
                // Flexible + Spacer pair would split it in half).
                Expanded(
                  child: showWordmark
                      ? Align(
                          alignment: Alignment.centerLeft,
                          child: WordmarkDot(suffix: wordmarkSuffix),
                        )
                      : const SizedBox.shrink(),
                ),
                ?trailing,
              ],
            )
          : Row(
              children: [
                GeoBackButton(onPressed: onBack!, label: backLabel),
                Expanded(
                  child: Center(
                    child: showWordmark ? const WordmarkDot() : null,
                  ),
                ),
                trailing ??
                    const SizedBox(width: GeoSizes.minTouchTarget),
              ],
            ),
    );

    final Widget content;
    if (fillViewport) {
      // Body fills at least the visible height (so a Spacer can push the
      // last items to the bottom, as in the designs) and scrolls when the
      // screen is small, text is large or the keyboard is open.
      content = LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: IntrinsicHeight(
              child: Padding(
                padding: const EdgeInsets.only(top: 20, bottom: 24),
                child: body,
              ),
            ),
          ),
        ),
      );
    } else if (scrollable) {
      content = SingleChildScrollView(
        padding: const EdgeInsets.only(top: 20, bottom: 24),
        child: body,
      );
    } else {
      content = Padding(padding: const EdgeInsets.only(top: 20), child: body);
    }

    return Scaffold(
      backgroundColor: GeoColors.paper,
      bottomNavigationBar: bottomNavigationBar,
      body: SafeArea(
        bottom: bottomNavigationBar == null,
        child: Padding(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              Expanded(child: content),
              if (bottom != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 24),
                  child: bottom,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
