import 'package:flutter/material.dart';

/// Pure OLED pitch-black dark theme and crisp editorial light theme for OpenCampus.
abstract final class AppTheme {
  static const Color _lightBg = Color(0xFFF6F7FA);
  static const Color _lightSurface = Color(0xFFFFFFFF);
  static const Color _lightBorder = Color(0xFFECEFF4);
  static const Color _lightInk = Color(0xFF0B0D12);
  static const Color _lightMuted = Color(0xFF525866);

  static const Color _darkBg = Color(0xFF000000);
  static const Color _darkSurface = Color(0xFF070709);
  static const Color _darkBorder = Color(0xFF121216);
  static const Color _darkInk = Color(0xFFFFFFFF);
  static const Color _darkMuted = Color(0xFF9E9EA8);

  static const Color _accentLight = Color(0xFF2563EB);
  static const Color _accentDark = Color(0xFF60A5FA);

  /// Minimalist light [ThemeData].
  static ThemeData light() {
    final scheme = ColorScheme.light(
      primary: _lightInk,
      onPrimary: Colors.white,
      secondary: _accentLight,
      onSecondary: Colors.white,
      surface: _lightSurface,
      onSurface: _lightInk,
      onSurfaceVariant: _lightMuted,
      outline: const Color(0xFFDDE2EC),
      outlineVariant: _lightBorder,
      surfaceContainerLowest: const Color(0xFFF0F2F7),
      surfaceContainerLow: const Color(0xFFF5F7FB),
      surfaceContainer: const Color(0xFFEDF0F7),
      surfaceContainerHigh: const Color(0xFFE8ECF5),
      surfaceContainerHighest: const Color(0xFFE2E6F0),
      error: const Color(0xFFD32F2F),
      onError: Colors.white,
    );

    return _buildTheme(
      scheme: scheme,
      scaffoldBg: _lightBg,
      surface: _lightSurface,
      sheetBg: _lightSurface,
      border: _lightBorder,
      ink: _lightInk,
    );
  }

  /// True OLED pitch-black dark [ThemeData] with neutral neutral-zinc borders.
  static ThemeData dark() {
    const scheme = ColorScheme.dark(
      primary: _darkInk,
      onPrimary: _darkBg,
      secondary: _accentDark,
      onSecondary: _darkBg,
      surface: _darkSurface,
      onSurface: _darkInk,
      onSurfaceVariant: _darkMuted,
      outline: Color(0xFF1F1F26),
      outlineVariant: _darkBorder,
      surfaceContainerLowest: _darkBg,
      surfaceContainerLow: Color(0xFF060608),
      surfaceContainer: Color(0xFF0B0B0E),
      surfaceContainerHigh: Color(0xFF111115),
      surfaceContainerHighest: Color(0xFF17171C),
      error: Color(0xFFFF6B6B),
      onError: _darkBg,
    );

    return _buildTheme(
      scheme: scheme,
      scaffoldBg: _darkBg,
      surface: _darkSurface,
      sheetBg: const Color(0xFF08080A),
      border: _darkBorder,
      ink: _darkInk,
    );
  }

  static ThemeData _buildTheme({
    required ColorScheme scheme,
    required Color scaffoldBg,
    required Color surface,
    required Color sheetBg,
    required Color border,
    required Color ink,
  }) {
    final isDark = scheme.brightness == Brightness.dark;
    return ThemeData(
      useMaterial3: true,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: <TargetPlatform, PageTransitionsBuilder>{
          TargetPlatform.android: _SmoothSlideFadePageTransitionsBuilder(),
          TargetPlatform.iOS: _SmoothSlideFadePageTransitionsBuilder(),
          TargetPlatform.macOS: _SmoothSlideFadePageTransitionsBuilder(),
          TargetPlatform.linux: _SmoothSlideFadePageTransitionsBuilder(),
          TargetPlatform.windows: _SmoothSlideFadePageTransitionsBuilder(),
          TargetPlatform.fuchsia: _SmoothSlideFadePageTransitionsBuilder(),
        },
      ),
      colorScheme: scheme,
      scaffoldBackgroundColor: scaffoldBg,
      dividerTheme: DividerThemeData(color: border, thickness: 0.6, space: 1),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: sheetBg,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: sheetBg,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: border),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: isDark ? const Color(0xFF0C0C0F) : _lightSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: border),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? const Color(0xFF141418) : _lightInk,
        contentTextStyle: TextStyle(
          color: isDark ? _darkInk : Colors.white,
          fontWeight: FontWeight.w500,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: isDark ? BorderSide(color: border) : BorderSide.none,
        ),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: border),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? const Color(0xFF0A0A0D) : _lightSurface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: ink, width: 1.4),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          tapTargetSize: MaterialTapTargetSize.padded,
          textStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.1,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          tapTargetSize: MaterialTapTargetSize.padded,
          side: BorderSide(color: border),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.1,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          tapTargetSize: MaterialTapTargetSize.padded,
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _SmoothSlideFadePageTransitionsBuilder extends PageTransitionsBuilder {
  const _SmoothSlideFadePageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return child;
    }

    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    final secondaryCurved = CurvedAnimation(
      parent: secondaryAnimation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );

    final incomingSlide = Tween<Offset>(
      begin: const Offset(0.08, 0),
      end: Offset.zero,
    ).animate(curved);
    final incomingFade = Tween<double>(begin: 0.0, end: 1.0).animate(curved);
    final outgoingSlide = Tween<Offset>(
      begin: Offset.zero,
      end: const Offset(-0.04, 0),
    ).animate(secondaryCurved);

    return SlideTransition(
      position: outgoingSlide,
      child: FadeTransition(
        opacity: incomingFade,
        child: SlideTransition(
          position: incomingSlide,
          child: child,
        ),
      ),
    );
  }
}
