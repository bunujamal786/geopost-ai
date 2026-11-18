import 'package:flutter/material.dart';

import 'geopost_text.dart';
import 'geopost_tokens.dart';

/// App-wide Material theme built from the GEOPOST design tokens.
abstract final class GeoTheme {
  static ThemeData light() {
    const scheme = ColorScheme(
      brightness: Brightness.light,
      primary: GeoColors.ink,
      onPrimary: GeoColors.card,
      secondary: GeoColors.verifiedFg,
      onSecondary: GeoColors.card,
      secondaryContainer: GeoColors.verifiedBg,
      onSecondaryContainer: GeoColors.verifiedFg,
      error: Color(0xFFB3261E),
      onError: GeoColors.card,
      surface: GeoColors.card,
      onSurface: GeoColors.text,
      onSurfaceVariant: GeoColors.grey,
      surfaceContainerHighest: GeoColors.sand,
      outline: GeoColors.stone,
      outlineVariant: GeoColors.stone,
    );

    const pillShape = StadiumBorder();
    const buttonSize = Size(GeoSizes.minTouchTarget, GeoSizes.buttonHeight);

    final fieldBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(GeoRadii.field),
      borderSide: const BorderSide(color: GeoColors.stone),
    );

    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: GeoFonts.sans,
      materialTapTargetSize: MaterialTapTargetSize.padded,
    );

    return base.copyWith(
      scaffoldBackgroundColor: GeoColors.paper,
      textTheme: base.textTheme.copyWith(
        displayLarge: GeoText.display,
        headlineLarge: GeoText.headline,
        headlineMedium: GeoText.title,
        titleLarge: GeoText.serifSmall,
        titleMedium: GeoText.button,
        bodyLarge: GeoText.input,
        bodyMedium: GeoText.body,
        bodySmall: GeoText.note,
        labelLarge: GeoText.button,
        labelMedium: GeoText.label,
        labelSmall: GeoText.eyebrow,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: GeoColors.paper,
        foregroundColor: GeoColors.text,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: GeoText.serifSmall.copyWith(fontSize: 20),
      ),
      cardTheme: CardThemeData(
        color: GeoColors.card,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GeoRadii.card),
          side: const BorderSide(color: GeoColors.stone),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: GeoColors.stone,
        thickness: 1,
        space: 1,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: GeoColors.ink,
          foregroundColor: GeoColors.card,
          minimumSize: buttonSize,
          shape: pillShape,
          textStyle: GeoText.button,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: GeoColors.ink,
          foregroundColor: GeoColors.card,
          elevation: 0,
          minimumSize: buttonSize,
          shape: pillShape,
          textStyle: GeoText.button,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: GeoColors.ink,
          minimumSize: buttonSize,
          shape: pillShape,
          side: const BorderSide(
            color: GeoColors.ink,
            width: GeoSizes.outlineButtonBorder,
          ),
          textStyle: GeoText.button,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: GeoColors.text,
          minimumSize: const Size(GeoSizes.minTouchTarget, GeoSizes.minTouchTarget),
          textStyle: GeoText.label.copyWith(fontSize: 14),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: GeoColors.text,
          minimumSize: const Size(GeoSizes.minTouchTarget, GeoSizes.minTouchTarget),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: GeoColors.card,
        hintStyle: GeoText.input.copyWith(color: GeoColors.placeholder),
        labelStyle: GeoText.label.copyWith(color: GeoColors.grey),
        floatingLabelStyle: GeoText.label,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        border: fieldBorder,
        enabledBorder: fieldBorder,
        focusedBorder: fieldBorder.copyWith(
          borderSide: const BorderSide(color: GeoColors.ink, width: 1.5),
        ),
        errorBorder: fieldBorder.copyWith(
          borderSide: BorderSide(color: scheme.error),
        ),
        focusedErrorBorder: fieldBorder.copyWith(
          borderSide: BorderSide(color: scheme.error, width: 1.5),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: GeoColors.card,
        side: const BorderSide(color: GeoColors.stone),
        shape: const StadiumBorder(),
        labelStyle: GeoText.label.copyWith(color: GeoColors.text),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: GeoColors.ink,
        contentTextStyle: GeoText.body.copyWith(color: GeoColors.card),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GeoRadii.field),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: GeoColors.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GeoRadii.card),
        ),
        titleTextStyle: GeoText.title.copyWith(fontSize: 26),
        contentTextStyle: GeoText.bodyGrey,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: GeoColors.card,
        surfaceTintColor: Colors.transparent,
        indicatorColor: GeoColors.sand,
        height: 76,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => GeoText.label.copyWith(
            fontSize: 11.5,
            color: states.contains(WidgetState.selected)
                ? GeoColors.text
                : GeoColors.grey,
          ),
        ),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: GeoColors.ink,
      ),
    );
  }
}
