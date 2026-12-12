import 'package:flutter/material.dart';

/// Semantic color and surface tokens for Lumina's Obsidian-Luminescence theme.
@immutable
class LuminaPalette extends ThemeExtension<LuminaPalette> {
  final Brightness brightness;
  final Color background;
  final Color surface;
  final Color surfaceElevated;
  final Color glassFill;
  final Color glassBorder;
  final Color inkPrimary;
  final Color inkSecondary;
  final Color inkMuted;
  final Color gold;
  final Color violet;
  final Color cyan;
  final Color success;
  final Color danger;

  const LuminaPalette({
    required this.brightness,
    required this.background,
    required this.surface,
    required this.surfaceElevated,
    required this.glassFill,
    required this.glassBorder,
    required this.inkPrimary,
    required this.inkSecondary,
    required this.inkMuted,
    required this.gold,
    required this.violet,
    required this.cyan,
    required this.success,
    required this.danger,
  });

  static const dark = LuminaPalette(
    brightness: Brightness.dark,
    background: Color(0xFF08090C),
    surface: Color(0xFF11131A),
    surfaceElevated: Color(0xFF191C26),
    glassFill: Color(0xB8141721),
    glassBorder: Color(0x22FFFFFF),
    inkPrimary: Color(0xFFF4F5F8),
    inkSecondary: Color(0xFFA2A8B8),
    inkMuted: Color(0xFF666C7E),
    gold: Color(0xFFE8C58E),
    violet: Color(0xFF9B8CFF),
    cyan: Color(0xFF7AD7F0),
    success: Color(0xFF3FD99B),
    danger: Color(0xFFF46B78),
  );

  static const light = LuminaPalette(
    brightness: Brightness.light,
    background: Color(0xFFF6F7FB),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFECEFF6),
    glassFill: Color(0xCCFFFFFF),
    glassBorder: Color(0x18000000),
    inkPrimary: Color(0xFF11131A),
    inkSecondary: Color(0xFF565D6E),
    inkMuted: Color(0xFF8B92A3),
    gold: Color(0xFFB3833A),
    violet: Color(0xFF6252D6),
    cyan: Color(0xFF0E88AC),
    success: Color(0xFF139E68),
    danger: Color(0xFFD93E50),
  );

  LinearGradient get prismGradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [gold, violet, cyan],
      );

  LinearGradient get subtlePrismGradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          gold.withValues(alpha: 0.22),
          violet.withValues(alpha: 0.18),
          cyan.withValues(alpha: 0.20),
        ],
      );

  @override
  LuminaPalette copyWith({
    Brightness? brightness,
    Color? background,
    Color? surface,
    Color? surfaceElevated,
    Color? glassFill,
    Color? glassBorder,
    Color? inkPrimary,
    Color? inkSecondary,
    Color? inkMuted,
    Color? gold,
    Color? violet,
    Color? cyan,
    Color? success,
    Color? danger,
  }) {
    return LuminaPalette(
      brightness: brightness ?? this.brightness,
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      glassFill: glassFill ?? this.glassFill,
      glassBorder: glassBorder ?? this.glassBorder,
      inkPrimary: inkPrimary ?? this.inkPrimary,
      inkSecondary: inkSecondary ?? this.inkSecondary,
      inkMuted: inkMuted ?? this.inkMuted,
      gold: gold ?? this.gold,
      violet: violet ?? this.violet,
      cyan: cyan ?? this.cyan,
      success: success ?? this.success,
      danger: danger ?? this.danger,
    );
  }

  @override
  LuminaPalette lerp(covariant ThemeExtension<LuminaPalette>? other, double t) {
    if (other is! LuminaPalette) return this;
    return LuminaPalette(
      brightness: t < 0.5 ? brightness : other.brightness,
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      glassFill: Color.lerp(glassFill, other.glassFill, t)!,
      glassBorder: Color.lerp(glassBorder, other.glassBorder, t)!,
      inkPrimary: Color.lerp(inkPrimary, other.inkPrimary, t)!,
      inkSecondary: Color.lerp(inkSecondary, other.inkSecondary, t)!,
      inkMuted: Color.lerp(inkMuted, other.inkMuted, t)!,
      gold: Color.lerp(gold, other.gold, t)!,
      violet: Color.lerp(violet, other.violet, t)!,
      cyan: Color.lerp(cyan, other.cyan, t)!,
      success: Color.lerp(success, other.success, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
    );
  }
}

extension LuminaThemeContext on BuildContext {
  LuminaPalette get lumina =>
      Theme.of(this).extension<LuminaPalette>() ?? LuminaPalette.dark;
}
