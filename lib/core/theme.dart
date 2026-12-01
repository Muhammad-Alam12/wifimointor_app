import 'package:material_ui/material_ui.dart';

import 'signal.dart';

class AppColors {
  AppColors._();
  static const brand = Color(0xFF2563EB);
  static const teal = Color(0xFF0D9488);
  static const download = Color(0xFF22C55E);
  static const upload = Color(0xFF8B5CF6);
  static const ping = Color(0xFFF59E0B);
  static const danger = Color(0xFFEF4444);
  static const darkBg = Color(0xFF0B1220);
  static const darkSurface = Color(0xFF121B2E);
  static const lightBg = Color(0xFFF4F6FB);

  static Color forSignal(SignalLevel l) => switch (l) {
        SignalLevel.excellent => const Color(0xFF22C55E),
        SignalLevel.good => const Color(0xFF84CC16),
        SignalLevel.fair => const Color(0xFFF59E0B),
        SignalLevel.weak => const Color(0xFFEF4444),
      };

  static const brandGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [brand, teal],
  );
}

class AppTheme {
  AppTheme._();

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness b) {
    final dark = b == Brightness.dark;
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.brand,
      brightness: b,
    ).copyWith(
      surface: dark ? AppColors.darkSurface : Colors.white,
      primary: dark ? const Color(0xFF60A5FA) : AppColors.brand,
      secondary: AppColors.teal,
    );
    final base = ThemeData(useMaterial3: true, colorScheme: scheme, brightness: b);
    final text = base.textTheme.apply(
      bodyColor: dark ? const Color(0xFFE5E9F2) : const Color(0xFF0F172A),
      displayColor: dark ? Colors.white : const Color(0xFF0F172A),
    );
    return base.copyWith(
      scaffoldBackgroundColor: dark ? AppColors.darkBg : AppColors.lightBg,
      textTheme: text.copyWith(
        headlineMedium: text.headlineMedium?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.5),
        titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.3),
        titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: dark ? AppColors.darkBg : AppColors.lightBg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      ),
      cardTheme: CardThemeData(
        color: dark ? AppColors.darkSurface : Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: dark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: dark ? AppColors.darkSurface : Colors.white,
        indicatorColor: scheme.primary.withValues(alpha: 0.16),
        surfaceTintColor: Colors.transparent,
        labelTextStyle: WidgetStatePropertyAll(text.labelSmall?.copyWith(fontWeight: FontWeight.w600)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      listTileTheme: const ListTileThemeData(contentPadding: EdgeInsets.symmetric(horizontal: 16)),
      dividerTheme: DividerThemeData(color: dark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0), space: 1),
    );
  }
}
