import 'package:flutter/widgets.dart';

/// Design tokens from docs/design/screens/Spec.dc.html and docs/design/README.md.
///
/// Coral is reserved for the wordmark dot and the lock icon only (at most twice
/// per screen). Never use it on buttons or text.
abstract final class GeoColors {
  /// Screen ground.
  static const paper = Color(0xFFFAF8F4);

  /// Cards and QR tile.
  static const card = Color(0xFFFFFFFF);

  /// 1 px borders and dividers.
  static const stone = Color(0xFFDDD8CE);

  /// Primary button fill.
  static const ink = Color(0xFF141413);

  /// Body text.
  static const text = Color(0xFF1A1A18);

  /// Secondary text (5.6:1 on white).
  static const grey = Color(0xFF6B675F);

  /// Placeholder text. Design fix 2: uses Grey #6B675F, not #8A857B.
  static const placeholder = grey;

  /// Verified chip background and foreground (6.6:1).
  static const verifiedBg = Color(0xFFE6F0E8);
  static const verifiedFg = Color(0xFF1D5F34);

  /// Accent: wordmark dot and lock icon only.
  static const coral = Color(0xFFC93D1B);

  /// Secondary fills used in the design (avatar, illustration ground,
  /// outline-button pressed state).
  static const sand = Color(0xFFF1EDE5);

  /// Dashed "add" borders and their text.
  static const dashed = Color(0xFFBDB8AD);
  static const dashedText = Color(0xFF3F3C36);

  /// r5 delivery screens. Clay is the same hex as [coral]: "Next" and the
  /// entrance pin. Amber pair = "Check" / problem (contrast >= 4.5:1).
  static const clay = Color(0xFFC93D1B);
  static const amberFg = Color(0xFF6B4402);
  static const amberBg = Color(0xFFFCEBC7);
}

abstract final class GeoRadii {
  static const card = 28.0;
  static const tile = 20.0;
  static const field = 16.0;
  static const pill = 28.0;
}

abstract final class GeoSizes {
  static const buttonHeight = 56.0;

  /// r5: the one main action on a delivery screen (owner range 60-68 px).
  static const mainButtonHeight = 64.0;
  /// 48 px minimum (Android/Material guideline), approved 2026-11-18.
  /// Replaces the 44 px value in the original design mock-ups.
  static const minTouchTarget = 48.0;
  static const fieldHeight = 52.0;
  static const cardPadding = 24.0;
  static const screenGutter = 24.0;
  static const borderWidth = 1.0;
  static const outlineButtonBorder = 1.5;
}
