import 'package:flutter/material.dart';

/// 8dp spacing scale.
class Spacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 48;
}

/// App reading themes.
enum AppThemeMode { light, blackWhite, dark, sepia, trueBlack }

class AppTheme {
  static const _seed = Color(0xFF3D6B5C); // calm green-teal for reading

  static TextTheme _textTheme(Color onSurface) {
    return TextTheme(
      displayLarge: TextStyle(
          fontSize: 32,
          fontWeight: FontWeight.w700,
          color: onSurface,
          height: 1.2),
      headlineMedium: TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w600,
          color: onSurface,
          height: 1.3),
      titleLarge: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w600,
          color: onSurface,
          height: 1.3),
      titleMedium: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: onSurface,
          height: 1.4),
      bodyLarge: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w400,
          color: onSurface,
          height: 1.5),
      bodyMedium: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w400,
          color: onSurface,
          height: 1.5),
      labelLarge: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: onSurface,
          height: 1.4),
      labelMedium: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: onSurface,
          height: 1.4),
    );
  }

  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: _seed,
      brightness: Brightness.light,
    );
    return _base(scheme);
  }

  static ThemeData blackWhite() {
    final scheme = ColorScheme.fromSeed(
      seedColor: Colors.black,
      brightness: Brightness.light,
    ).copyWith(
      primary: Colors.black,
      onPrimary: Colors.white,
      secondary: Colors.black,
      onSecondary: Colors.white,
      secondaryContainer: const Color(0xFFEDEDED),
      onSecondaryContainer: Colors.black,
      tertiary: Colors.black,
      onTertiary: Colors.white,
      surface: Colors.white,
      onSurface: Colors.black,
      onSurfaceVariant: const Color(0xFF333333),
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: Colors.white,
      surfaceContainer: const Color(0xFFF2F2F2),
      surfaceContainerHigh: const Color(0xFFE9E9E9),
      surfaceContainerHighest: const Color(0xFFE0E0E0),
      outline: Colors.black,
      outlineVariant: const Color(0xFFBDBDBD),
      surfaceTint: Colors.transparent,
    );
    return _base(scheme).copyWith(scaffoldBackgroundColor: Colors.white);
  }

  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(
      seedColor: _seed,
      brightness: Brightness.dark,
    );
    return _base(scheme);
  }

  static ThemeData sepia() {
    const bg = Color(0xFFF4ECD8);
    const surface = Color(0xFFFBF5E6);
    const on = Color(0xFF4A3B2A);
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF8B6A3E),
      brightness: Brightness.light,
    ).copyWith(
      surface: surface,
      onSurface: on,
      surfaceContainerLowest: bg,
      surfaceContainerLow: const Color(0xFFF7F0DE),
      surfaceContainer: const Color(0xFFF1E8D2),
      primary: const Color(0xFF6B4F2A),
      onPrimary: Colors.white,
      secondaryContainer: const Color(0xFFE8DCC3),
      onSecondaryContainer: on,
    );
    return _base(scheme).copyWith(scaffoldBackgroundColor: bg);
  }

  static ThemeData trueBlack() {
    const bg = Color(0xFF000000);
    const surface = Color(0xFF000000);
    const on = Color(0xFFFFFFFF);
    final scheme = ColorScheme.fromSeed(
      seedColor: _seed,
      brightness: Brightness.dark,
    ).copyWith(
      surface: surface,
      onSurface: on,
      onSurfaceVariant: const Color(0xFFE0E0E0),
      surfaceContainerLowest: bg,
      surfaceContainerLow: const Color(0xFF0B0B0B),
      surfaceContainer: const Color(0xFF151515),
      surfaceContainerHigh: const Color(0xFF1F1F1F),
      surfaceContainerHighest: const Color(0xFF292929),
      primary: Colors.white,
      onPrimary: Colors.black,
      secondary: Colors.white,
      onSecondary: Colors.black,
      outline: const Color(0xFFFFFFFF),
      outlineVariant: const Color(0xFF444444),
      surfaceTint: Colors.transparent,
    );
    return _base(scheme).copyWith(scaffoldBackgroundColor: bg);
  }

  static ThemeData _base(ColorScheme scheme) {
    final text = _textTheme(scheme.onSurface);
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      textTheme: text,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 1,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        clipBehavior: Clip.antiAlias,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(
              horizontal: Spacing.lg, vertical: Spacing.sm),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(48, 48),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}
