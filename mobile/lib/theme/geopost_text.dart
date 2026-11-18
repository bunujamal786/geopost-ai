import 'package:flutter/painting.dart';

import 'geopost_tokens.dart';

/// Font families bundled under assets/fonts (SIL Open Font License 1.1).
/// Both are variable fonts; weight and optical size are set through
/// [FontVariation] so the requested weight renders on every platform.
abstract final class GeoFonts {
  static const serif = 'Newsreader';
  static const sans = 'Inter';
}

/// Builds a style for one of the bundled variable fonts. Optical size follows
/// the font size (clamped to the axis range), matching the browser's
/// `font-optical-sizing: auto` used by the design files.
TextStyle geoFont({
  required String family,
  required double size,
  FontWeight weight = FontWeight.w400,
  double? height,
  double letterSpacingEm = 0,
  Color color = GeoColors.text,
  bool tabular = false,
}) {
  final (minOpsz, maxOpsz) = family == GeoFonts.serif ? (6.0, 72.0) : (14.0, 32.0);
  return TextStyle(
    fontFamily: family,
    fontSize: size,
    fontWeight: weight,
    fontVariations: [
      FontVariation.weight(weight.value.toDouble()),
      FontVariation.opticalSize(size.clamp(minOpsz, maxOpsz).toDouble()),
    ],
    height: height,
    letterSpacing: letterSpacingEm * size,
    color: color,
    fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
  );
}

extension GeoTextStyleWeight on TextStyle {
  /// Changes weight on a bundled variable-font style. Use this instead of
  /// `copyWith(fontWeight: …)`, which leaves the `wght` variation unchanged
  /// so the rendered weight would not change.
  TextStyle withWeight(FontWeight weight) => copyWith(
    fontWeight: weight,
    fontVariations: [
      FontVariation.weight(weight.value.toDouble()),
      ...?fontVariations?.where((v) => v.axis != 'wght'),
    ],
  );
}

/// Type scale taken from the design screens.
abstract final class GeoText {
  /// Welcome headline: Newsreader 400, 42 / 1.06, -2 %.
  static final display = geoFont(
    family: GeoFonts.serif, size: 42, height: 1.06, letterSpacingEm: -0.02);

  /// Screen titles (Home greeting): Newsreader 400, 38 / 1.06, -2 %.
  static final headline = geoFont(
    family: GeoFonts.serif, size: 38, height: 1.06, letterSpacingEm: -0.02);

  /// House name on cards: Newsreader 400, 32 / 1.08, -2 %.
  static final title = geoFont(
    family: GeoFonts.serif, size: 32, height: 1.08, letterSpacingEm: -0.02);

  /// Avatar initials and small serif labels: Newsreader 500, 17.
  static final serifSmall = geoFont(
    family: GeoFonts.serif, size: 17, weight: FontWeight.w500);

  /// Digital House ID: Inter 500, 18, +6 %, tabular figures.
  static final houseId = geoFont(
    family: GeoFonts.sans,
    size: 18,
    weight: FontWeight.w500,
    letterSpacingEm: 0.06,
    tabular: true,
  );

  /// Body: Inter 400, 15 / 1.5.
  static final body = geoFont(family: GeoFonts.sans, size: 15, height: 1.5);

  /// Secondary body: Inter 400, 15 / 1.5, grey.
  static final bodyGrey = body.copyWith(color: GeoColors.grey);

  /// Field input text: Inter 400, 16.
  static final input = geoFont(family: GeoFonts.sans, size: 16);

  /// Field label: Inter 500, 13.
  static final label = geoFont(
    family: GeoFonts.sans, size: 13, weight: FontWeight.w500);

  /// Button label: Inter 500, 16.
  static final button = geoFont(
    family: GeoFonts.sans, size: 16, weight: FontWeight.w500);

  /// Eyebrow: Inter 500, 11, caps, +16 %, grey.
  static final eyebrow = geoFont(
    family: GeoFonts.sans,
    size: 11,
    weight: FontWeight.w500,
    letterSpacingEm: 0.16,
    color: GeoColors.grey,
  );

  /// Wordmark: Inter 600, 12, +22 %.
  static final wordmark = geoFont(
    family: GeoFonts.sans,
    size: 12,
    weight: FontWeight.w600,
    letterSpacingEm: 0.22,
  );

  /// Chip label: Inter 600, 12.
  static final chip = geoFont(
    family: GeoFonts.sans, size: 12, weight: FontWeight.w600);

  /// Small notes (lock note, footers): Inter 400, 12.5 / 1.45, grey.
  static final note = geoFont(
    family: GeoFonts.sans, size: 12.5, height: 1.45, color: GeoColors.grey);
}
