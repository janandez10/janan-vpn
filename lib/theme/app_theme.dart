import 'package:flutter/material.dart';

class AppTheme {
  static const keys = ['neon', 'gold', 'light'];
  static const labels = {'neon': 'Neon Cyan', 'gold': 'Royal Gold', 'light': 'Light'};

  static ThemeData build(String key) {
    switch (key) {
      case 'gold':
        return _make(const Color(0xFFFFC94D), const Color(0xFF0B0F1A), const Color(0xFF141B2D), Brightness.dark, const Color(0xFF3DDC84));
      case 'light':
        return _make(const Color(0xFF0277BD), const Color(0xFFF2F6FA), Colors.white, Brightness.light, const Color(0xFF2E7D32));
      default:
        return _make(const Color(0xFF22D3EE), const Color(0xFF07111C), const Color(0xFF0B1B2B), Brightness.dark, const Color(0xFF39E58C));
    }
  }

  static ThemeData _make(Color accent, Color bg, Color surface, Brightness b, Color ok) {
    final base = b == Brightness.dark ? ThemeData.dark(useMaterial3: true) : ThemeData.light(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: bg,
      colorScheme: ColorScheme.fromSeed(seedColor: accent, brightness: b).copyWith(
        primary: accent,
        surface: surface,
        tertiary: ok,
        error: const Color(0xFFFF5252),
      ),
      appBarTheme: AppBarTheme(backgroundColor: bg, elevation: 0, foregroundColor: accent),
      dividerColor: accent.withAlpha(50),
    );
  }
}
