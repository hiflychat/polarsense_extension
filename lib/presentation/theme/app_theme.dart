import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/database/health_database.dart';

/// Semantic atmospheric palette for 「晴雨脉」 supporting both Morning Mist (Light)
/// and Midnight Ink (Dark) themes with crisp contrast and minimal visual noise.
class AppPalette {
  final Brightness brightness;
  final Color bg;
  final Color surface;
  final Color surfaceAlt;
  final Color hairline;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color accent;
  final Color onAccent;
  final Color heart;
  final Color wake;
  final Color rem;
  final Color light;
  final Color deep;
  final Color recoveryOptimal;
  final Color recoveryGood;
  final Color recoveryModerate;
  final Color recoveryLow;

  const AppPalette({
    required this.brightness,
    required this.bg,
    required this.surface,
    required this.surfaceAlt,
    required this.hairline,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.accent,
    required this.onAccent,
    required this.heart,
    required this.wake,
    required this.rem,
    required this.light,
    required this.deep,
    required this.recoveryOptimal,
    required this.recoveryGood,
    required this.recoveryModerate,
    required this.recoveryLow,
  });

  bool get isDark => brightness == Brightness.dark;

  Color recoveryColor(int score) {
    if (score >= 85) return recoveryOptimal;
    if (score >= 70) return recoveryGood;
    if (score >= 50) return recoveryModerate;
    return recoveryLow;
  }

  static const AppPalette darkPalette = AppPalette(
    brightness: Brightness.dark,
    bg: Color(0xFF090C12),
    surface: Color(0xFF121722),
    surfaceAlt: Color(0xFF182030),
    hairline: Color(0x12FFFFFF),
    textPrimary: Color(0xFFF3F6FB),
    textSecondary: Color(0xFF98A3B5),
    textMuted: Color(0xFF606C80),
    accent: Color(0xFF2DD4BF),
    onAccent: Color(0xFF05201D),
    heart: Color(0xFFF43F5E),
    wake: Color(0xFFFB7185),
    rem: Color(0xFFA78BFA),
    light: Color(0xFF67C6E3),
    deep: Color(0xFF5B8CFF),
    recoveryOptimal: Color(0xFF2DD4BF),
    recoveryGood: Color(0xFF34D399),
    recoveryModerate: Color(0xFFFBBF24),
    recoveryLow: Color(0xFFFB7185),
  );

  static const AppPalette lightPalette = AppPalette(
    brightness: Brightness.light,
    bg: Color(0xFFF4F6FA),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFECF0F6),
    hairline: Color(0x120F172A),
    textPrimary: Color(0xFF0F172A),
    textSecondary: Color(0xFF475569),
    textMuted: Color(0xFF8B97A8),
    accent: Color(0xFF0D9488),
    onAccent: Color(0xFFFFFFFF),
    heart: Color(0xFFE11D48),
    wake: Color(0xFFF43F5E),
    rem: Color(0xFF7C3AED),
    light: Color(0xFF0284C7),
    deep: Color(0xFF3B63E6),
    recoveryOptimal: Color(0xFF0D9488),
    recoveryGood: Color(0xFF059669),
    recoveryModerate: Color(0xFFD97706),
    recoveryLow: Color(0xFFE11D48),
  );
}

class AppTheme {
  // Backwards-compatible static tokens (updated to refined atmospheric hues)
  static const Color polarRed = Color(0xFFF43F5E);
  static const Color polarCyan = Color(0xFF2DD4BF);
  static const Color darkBackground = Color(0xFF090C12);
  static const Color darkCard = Color(0xFF121722);
  static const Color darkBorder = Color(0x14FFFFFF);

  // Sleep Stage Colors
  static const Color wakeColor = Color(0xFFFB7185);
  static const Color remColor = Color(0xFFA78BFA);
  static const Color lightColor = Color(0xFF67C6E3);
  static const Color deepColor = Color(0xFF5B8CFF);

  // Recovery Scores
  static const Color recoveryOptimal = Color(0xFF2DD4BF);
  static const Color recoveryGood = Color(0xFF34D399);
  static const Color recoveryModerate = Color(0xFFFBBF24);
  static const Color recoveryLow = Color(0xFFFB7185);

  static const List<FontFeature> tabularFigures = [FontFeature.tabularFigures()];

  static AppPalette of(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return brightness == Brightness.dark ? AppPalette.darkPalette : AppPalette.lightPalette;
  }

  static Color getRecoveryColor(int score, {BuildContext? context}) {
    if (context != null) return of(context).recoveryColor(score);
    if (score >= 85) return recoveryOptimal;
    if (score >= 70) return recoveryGood;
    if (score >= 50) return recoveryModerate;
    return recoveryLow;
  }

  static ThemeData get darkTheme => _buildTheme(AppPalette.darkPalette);
  static ThemeData get lightTheme => _buildTheme(AppPalette.lightPalette);

  static ThemeData _buildTheme(AppPalette p) {
    final isDark = p.isDark;
    return ThemeData(
      useMaterial3: true,
      brightness: p.brightness,
      scaffoldBackgroundColor: p.bg,
      splashFactory: InkSparkle.splashFactory,
      colorScheme: ColorScheme(
        brightness: p.brightness,
        primary: p.accent,
        onPrimary: p.onAccent,
        secondary: p.rem,
        onSecondary: Colors.white,
        error: p.recoveryLow,
        onError: Colors.white,
        surface: p.surface,
        onSurface: p.textPrimary,
        outline: p.hairline,
      ),
      cardTheme: CardThemeData(
        color: p.surface,
        elevation: isDark ? 0 : 0.5,
        shadowColor: isDark ? Colors.transparent : const Color(0x0D0F172A),
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: p.hairline, width: 1),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: p.bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        iconTheme: IconThemeData(color: p.textSecondary),
        titleTextStyle: TextStyle(
          color: p.textPrimary,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
      ),
      dividerTheme: DividerThemeData(
        color: p.hairline,
        thickness: 1,
        space: 1,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 66,
        indicatorColor: p.accent.withOpacity(isDark ? 0.16 : 0.12),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? p.accent : p.textMuted,
            size: 22,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? p.accent : p.textMuted,
          );
        }),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}

class ThemeModeNotifier extends StateNotifier<ThemeMode> {
  final HealthDatabase _database = HealthDatabase();
  static const String _prefKey = 'app_theme_mode';

  ThemeModeNotifier() : super(ThemeMode.system) {
    _load();
  }

  Future<void> _load() async {
    try {
      final saved = await _database.getSetting(_prefKey);
      if (saved == 'light') {
        state = ThemeMode.light;
      } else if (saved == 'dark') {
        state = ThemeMode.dark;
      } else {
        state = ThemeMode.system;
      }
    } catch (_) {}
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = mode;
    final val = mode == ThemeMode.light
        ? 'light'
        : (mode == ThemeMode.dark ? 'dark' : 'system');
    try {
      await _database.setSetting(_prefKey, val);
    } catch (_) {}
  }
}

final themeModeProvider = StateNotifierProvider<ThemeModeNotifier, ThemeMode>((ref) {
  return ThemeModeNotifier();
});
