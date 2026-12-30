import 'package:material_ui/material_ui.dart';

/// Colour tokens for NOKKAM. Read them through `context.palette`.
@immutable
class NokkamPalette extends ThemeExtension<NokkamPalette> {
  const NokkamPalette({
    required this.background,
    required this.surface,
    required this.muted,
    required this.border,
    required this.primary,
    required this.onPrimary,
    required this.textPrimary,
    required this.textSecondary,
    required this.danger,
  });

  final Color background;
  final Color surface;

  /// Subtle fill used for tracks, selected rows and avatars.
  final Color muted;
  final Color border;
  final Color primary;
  final Color onPrimary;
  final Color textPrimary;
  final Color textSecondary;
  final Color danger;

  static const light = NokkamPalette(
    background: Color(0xFFF8F8F5),
    surface: Color(0xFFFFFFFF),
    muted: Color(0xFFF0F1EC),
    border: Color(0xFFE6E6DF),
    primary: Color(0xFF315E49),
    onPrimary: Color(0xFFFFFFFF),
    textPrimary: Color(0xFF20231F),
    textSecondary: Color(0xFF777A73),
    danger: Color(0xFFA24A3F),
  );

  // The brief gives no dark "muted" or "danger" colour. These two values are
  // derived from the dark surface and may be tuned later.
  static const dark = NokkamPalette(
    background: Color(0xFF151916),
    surface: Color(0xFF202722),
    muted: Color(0xFF2A332D),
    border: Color(0xFF35413A),
    primary: Color(0xFF91B69C),
    onPrimary: Color(0xFF151916),
    textPrimary: Color(0xFFE8EAE4),
    textSecondary: Color(0xFF969C94),
    danger: Color(0xFFD98C82),
  );

  @override
  NokkamPalette copyWith({
    Color? background,
    Color? surface,
    Color? muted,
    Color? border,
    Color? primary,
    Color? onPrimary,
    Color? textPrimary,
    Color? textSecondary,
    Color? danger,
  }) {
    return NokkamPalette(
      background: background ?? this.background,
      surface: surface ?? this.surface,
      muted: muted ?? this.muted,
      border: border ?? this.border,
      primary: primary ?? this.primary,
      onPrimary: onPrimary ?? this.onPrimary,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      danger: danger ?? this.danger,
    );
  }

  @override
  NokkamPalette lerp(ThemeExtension<NokkamPalette>? other, double t) {
    if (other is! NokkamPalette) return this;
    return NokkamPalette(
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      border: Color.lerp(border, other.border, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      onPrimary: Color.lerp(onPrimary, other.onPrimary, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
    );
  }
}

extension PaletteContext on BuildContext {
  NokkamPalette get palette => Theme.of(this).extension<NokkamPalette>()!;
}
