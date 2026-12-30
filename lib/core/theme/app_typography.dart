import 'package:material_ui/material_ui.dart';

/// All typography lives here. To adopt Inter or Manrope later, bundle the font
/// files, declare them in pubspec.yaml and set [fontFamily].
abstract final class AppTypography {
  /// `null` uses the platform system font.
  static const String? fontFamily = null;

  static TextTheme textTheme({
    required Color primary,
    required Color secondary,
  }) {
    TextStyle style(
      double size,
      FontWeight weight,
      Color color, {
      double? letterSpacing,
      double? height,
    }) {
      return TextStyle(
        fontFamily: fontFamily,
        fontSize: size,
        fontWeight: weight,
        color: color,
        letterSpacing: letterSpacing,
        height: height,
      );
    }

    return TextTheme(
      // Large metric, e.g. daily progress percentage.
      displaySmall: style(36, FontWeight.w600, primary, letterSpacing: -0.5),
      // Page greeting.
      headlineSmall: style(28, FontWeight.w600, primary, letterSpacing: -0.3),
      // Section titles.
      titleMedium: style(15, FontWeight.w600, primary),
      titleSmall: style(14, FontWeight.w600, primary),
      bodyLarge: style(15, FontWeight.w400, primary, height: 1.35),
      bodyMedium: style(14, FontWeight.w400, primary, height: 1.35),
      bodySmall: style(12.5, FontWeight.w400, secondary, height: 1.35),
      labelLarge: style(14, FontWeight.w600, primary),
      labelMedium: style(12, FontWeight.w500, secondary),
      // Small caps-style labels such as drawer sections.
      labelSmall: style(11, FontWeight.w600, secondary, letterSpacing: 1),
    );
  }
}
