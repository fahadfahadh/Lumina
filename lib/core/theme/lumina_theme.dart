import 'dart:ui';
import 'package:flutter/material.dart';
import 'lumina_tokens.dart';

class LuminaTheme {
  static ThemeData dark() => _build(LuminaPalette.dark);
  static ThemeData light() => _build(LuminaPalette.light);

  static ThemeData _build(LuminaPalette p) {
    final baseText = p.brightness == Brightness.dark
        ? ThemeData.dark().textTheme
        : ThemeData.light().textTheme;

    final bodyText = baseText.apply(
      fontFamily: 'PlusJakartaSans',
      bodyColor: p.inkPrimary,
      displayColor: p.inkPrimary,
    );

    const displayStyle = TextStyle(
      fontFamily: 'Outfit',
      fontWeight: FontWeight.w600,
      letterSpacing: -0.4,
    );
    final themedDisplay = displayStyle.copyWith(color: p.inkPrimary);

    return ThemeData(
      useMaterial3: true,
      brightness: p.brightness,
      scaffoldBackgroundColor: p.background,
      colorScheme: ColorScheme(
        brightness: p.brightness,
        primary: p.gold,
        onPrimary: p.brightness == Brightness.dark
            ? const Color(0xFF14110B)
            : Colors.white,
        secondary: p.violet,
        onSecondary: Colors.white,
        tertiary: p.cyan,
        error: p.danger,
        onError: Colors.white,
        surface: p.surface,
        onSurface: p.inkPrimary,
      ),
      textTheme: bodyText.copyWith(
        headlineLarge: themedDisplay.copyWith(fontSize: 30, height: 1.15),
        headlineMedium: themedDisplay.copyWith(fontSize: 24, height: 1.2),
        headlineSmall: themedDisplay.copyWith(fontSize: 20, height: 1.25),
        titleLarge: themedDisplay.copyWith(fontSize: 18, fontWeight: FontWeight.w600),
        titleMedium: bodyText.titleMedium?.copyWith(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: p.inkPrimary,
        ),
        bodyMedium: bodyText.bodyMedium?.copyWith(
          fontSize: 14,
          color: p.inkSecondary,
        ),
        labelMedium: bodyText.labelMedium?.copyWith(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.2,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: themedDisplay.copyWith(fontSize: 22),
        iconTheme: IconThemeData(color: p.inkPrimary),
      ),
      cardTheme: CardThemeData(
        color: p.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: p.glassBorder, width: 1),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surface,
        modalBackgroundColor: p.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: p.surfaceElevated,
        contentTextStyle: TextStyle(color: p.inkPrimary, fontSize: 13),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      extensions: [p],
    );
  }
}

/// Frosted glass container with hairline prism-neutral border.
class LuminaGlass extends StatelessWidget {
  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;
  final double blurSigma;
  final Color? color;
  final Border? border;

  const LuminaGlass({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(22)),
    this.padding,
    this.blurSigma = 20,
    this.color,
    this.border,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.lumina;
    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: color ?? p.glassFill,
            borderRadius: borderRadius,
            border: border ?? Border.all(color: p.glassBorder, width: 1),
          ),
          child: child,
        ),
      ),
    );
  }
}
