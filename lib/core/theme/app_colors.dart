import 'package:flutter/material.dart';

/// Core color palette for Photo AI — dark navy/indigo with violet accents.
abstract final class AppColors {
  // ── Backgrounds ────────────────────────────────────────────────────────
  static const background       = Color(0xFF0D0F1A);   // deepest navy
  static const surface          = Color(0xFF131626);   // card bg
  static const surfaceElevated  = Color(0xFF1C2035);   // modal / sheet bg
  static const surfaceBorder    = Color(0xFF252A45);   // subtle divider

  // ── Accent ─────────────────────────────────────────────────────────────
  static const accent           = Color(0xFF7C5CFC);   // violet primary
  static const accentLight      = Color(0xFF9B7EFF);   // hover / lighter
  static const accentDark       = Color(0xFF5539DB);   // pressed state
  static const accentGlow       = Color(0x407C5CFC);   // glow shadow (40% opacity)

  // ── Text ───────────────────────────────────────────────────────────────
  static const textPrimary      = Color(0xFFF0F2FF);
  static const textSecondary    = Color(0xFF8B90B4);
  static const textTertiary     = Color(0xFF555A7A);
  static const textOnAccent     = Color(0xFFFFFFFF);

  // ── Semantic ───────────────────────────────────────────────────────────
  static const success          = Color(0xFF34D399);
  static const warning          = Color(0xFFFBBF24);
  static const error            = Color(0xFFFC6868);

  // ── Gradients ─────────────────────────────────────────────────────────
  static const gradientAccent = LinearGradient(
    colors: [Color(0xFF7C5CFC), Color(0xFF4F3ADB)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const gradientDark = LinearGradient(
    colors: [Color(0xFF161929), Color(0xFF0D0F1A)],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );

  static const gradientOverlay = LinearGradient(
    colors: [Colors.transparent, Color(0xCC0D0F1A)],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );
}
