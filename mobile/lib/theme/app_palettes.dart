import 'package:flutter/material.dart';

/// Named color themes (8) — Settings appearance grid.
class AppPalette {
  const AppPalette({
    required this.id,
    required this.label,
    required this.seed,
    required this.isDark,
  });

  final String id;
  final String label;
  final Color seed;
  final bool isDark;
}

const kAppPalettes = <AppPalette>[
  AppPalette(id: 'light', label: 'Light', seed: Color(0xFFCC0000), isDark: false),
  AppPalette(id: 'dark', label: 'Dark', seed: Color(0xFFE53935), isDark: true),
  AppPalette(id: 'desert', label: 'Desert', seed: Color(0xFFC4783A), isDark: false),
  AppPalette(id: 'emerald', label: 'Emerald', seed: Color(0xFF0D9488), isDark: false),
  AppPalette(id: 'azure', label: 'Azure', seed: Color(0xFF2563EB), isDark: false),
  AppPalette(id: 'ramadan', label: 'Ramadan', seed: Color(0xFF7C3AED), isDark: true),
  AppPalette(id: 'night', label: 'Night', seed: Color(0xFF1E3A5F), isDark: true),
  AppPalette(id: 'calligraphy', label: 'Calligraphy', seed: Color(0xFF8B5E3C), isDark: false),
];

AppPalette paletteById(String? id) {
  return kAppPalettes.firstWhere(
    (p) => p.id == id,
    orElse: () => kAppPalettes.first,
  );
}

ThemeData themeFromPalette(AppPalette palette) {
  final brightness = palette.isDark ? Brightness.dark : Brightness.light;
  final scheme = ColorScheme.fromSeed(seedColor: palette.seed, brightness: brightness);
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    brightness: brightness,
    cardTheme: CardThemeData(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      clipBehavior: Clip.antiAlias,
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      filled: true,
      fillColor: scheme.primary.withValues(alpha: 0.04),
    ),
    navigationBarTheme: NavigationBarThemeData(
      indicatorColor: scheme.primary.withValues(alpha: 0.12),
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
    ),
  );
}
