import 'package:flutter/material.dart';

abstract final class HomeBarLayout {
  static const double height = 60;
  static const double bottomGap = 12;
}

/// Song Porcelain (宋瓷雅韵) differentiated color tokens per main tab.
class TabPalette {
  const TabPalette({
    required this.accent,
    required this.accentSoftBg,
    required this.canvasBg,
    required this.cardBg,
    required this.border,
    required this.primaryText,
    required this.mutedText,
    required this.onAccent,
  });

  final Color accent;
  final Color accentSoftBg;
  final Color canvasBg;
  final Color cardBg;
  final Color border;
  final Color primaryText;
  final Color mutedText;
  final Color onAccent;
}

class SongPorcelainTheme {
  /// Compose — 青花霁蓝 (Cobalt Porcelain)
  static TabPalette compose(bool isDark) => isDark
      ? const TabPalette(
          accent: Color(0xFF7CA4DE),
          accentSoftBg: Color(0xFF1B283C),
          canvasBg: Color(0xFF0C0F14),
          cardBg: Color(0xFF141822),
          border: Color(0xFF232B3A),
          primaryText: Color(0xFFF3F6FA),
          mutedText: Color(0xFF8C97AB),
          onAccent: Color(0xFF0B1320),
        )
      : const TabPalette(
          accent: Color(0xFF2B4C7E),
          accentSoftBg: Color(0xFFE9EFF7),
          canvasBg: Color(0xFFF4F6F9),
          cardBg: Color(0xFFFFFFFF),
          border: Color(0xFFE3E9F1),
          primaryText: Color(0xFF152033),
          mutedText: Color(0xFF607089),
          onAccent: Color(0xFFFFFFFF),
        );

  /// 容器 — 汝窑竹青 (Celadon Bamboo)
  static TabPalette container(bool isDark) => isDark
      ? const TabPalette(
          accent: Color(0xFF5CB8A3),
          accentSoftBg: Color(0xFF162C27),
          canvasBg: Color(0xFF0B1110),
          cardBg: Color(0xFF131B19),
          border: Color(0xFF20302C),
          primaryText: Color(0xFFF1F7F5),
          mutedText: Color(0xFF87A09A),
          onAccent: Color(0xFF081915),
        )
      : const TabPalette(
          accent: Color(0xFF2A6F60),
          accentSoftBg: Color(0xFFE3F1EC),
          canvasBg: Color(0xFFEFF5F2),
          cardBg: Color(0xFFFFFFFF),
          border: Color(0xFFDDEAE4),
          primaryText: Color(0xFF132622),
          mutedText: Color(0xFF58756E),
          onAccent: Color(0xFFFFFFFF),
        );

  /// 镜像 — 紫砂赭石 (Terracotta Clay)
  static TabPalette image(bool isDark) => isDark
      ? const TabPalette(
          accent: Color(0xFFE08C6A),
          accentSoftBg: Color(0xFF2F1D17),
          canvasBg: Color(0xFF110E0C),
          cardBg: Color(0xFF1B1613),
          border: Color(0xFF2E2520),
          primaryText: Color(0xFFF7F2EE),
          mutedText: Color(0xFFA69287),
          onAccent: Color(0xFF1D0F0A),
        )
      : const TabPalette(
          accent: Color(0xFFA24F32),
          accentSoftBg: Color(0xFFF4E7DF),
          canvasBg: Color(0xFFF7F2EB),
          cardBg: Color(0xFFFFFFFF),
          border: Color(0xFFE9DFD4),
          primaryText: Color(0xFF291A14),
          mutedText: Color(0xFF7A6558),
          onAccent: Color(0xFFFFFFFF),
        );

  /// 服务器 — 墨玉玄灰 (Ink Jade)
  static TabPalette server(bool isDark) => isDark
      ? const TabPalette(
          accent: Color(0xFF93A8C4),
          accentSoftBg: Color(0xFF1D2430),
          canvasBg: Color(0xFF0C0E13),
          cardBg: Color(0xFF141821),
          border: Color(0xFF232936),
          primaryText: Color(0xFFF1F5F9),
          mutedText: Color(0xFF8B95A8),
          onAccent: Color(0xFF0C121B),
        )
      : const TabPalette(
          accent: Color(0xFF3B4D63),
          accentSoftBg: Color(0xFFEBEEF3),
          canvasBg: Color(0xFFF4F5F7),
          cardBg: Color(0xFFFFFFFF),
          border: Color(0xFFE4E7EE),
          primaryText: Color(0xFF161E2B),
          mutedText: Color(0xFF647082),
          onAccent: Color(0xFFFFFFFF),
        );

  static Color tabAccent(int index, bool isDark) => switch (index) {
        0 => compose(isDark).accent,
        1 => container(isDark).accent,
        2 => image(isDark).accent,
        _ => server(isDark).accent,
      };
}

class AppTheme {
  static const _seed = Color(0xFF2B4C7E);

  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: _seed,
      brightness: Brightness.light,
      surface: const Color(0xFFFFFFFF),
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: const Color(0xFFF5F6F8),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        backgroundColor: const Color(0xFFF5F6F8),
        foregroundColor: const Color(0xFF0F172A),
        titleTextStyle: const TextStyle(
          color: Color(0xFF0F172A),
          fontSize: 18,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Color(0xFFE5E7EB), width: 1),
        ),
        margin: EdgeInsets.zero,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        elevation: 0,
        height: 64,
        indicatorColor: const Color(0xFF111827).withValues(alpha: 0.08),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected
                ? const Color(0xFF0F172A)
                : const Color(0xFF64748B),
          );
        }),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF3B82F6),
      brightness: Brightness.dark,
      surface: const Color(0xFF13161F),
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: const Color(0xFF0B0D12),
      appBarTheme: const AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        backgroundColor: Color(0xFF0B0D12),
        foregroundColor: Color(0xFFF1F5F9),
        titleTextStyle: TextStyle(
          color: Color(0xFFF1F5F9),
          fontSize: 18,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: const Color(0xFF13161F),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Color(0xFF222736), width: 1),
        ),
        margin: EdgeInsets.zero,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: const Color(0xFF10131B),
        elevation: 0,
        height: 64,
        indicatorColor: Colors.white.withValues(alpha: 0.1),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFF171B26),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF262C3D)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF262C3D)),
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }
}
