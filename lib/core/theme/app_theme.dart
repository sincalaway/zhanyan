/// 斩言设计系统：清新蓝色系 + 少量暖色点缀。
///
/// - 主色 [AppColors.primary]：清新蓝，传递专注与学习感；
/// - 暖色 [AppColors.warm]：橙色，用于「斩」、打卡、成就等激励性元素；
/// - 大圆角卡片、柔和阴影、充足留白 —— 干净、无广告感。
library;

import 'package:flutter/material.dart';

class AppColors {
  AppColors._();
  static const primary = Color(0xFF3A7BFD);
  static const primaryLight = Color(0xFF7FB0FF);
  static const warm = Color(0xFFFF9F43);
  static const success = Color(0xFF10AC84);
  static const danger = Color(0xFFEE5253);
  static const fair = Color(0xFFF6B93B);

  /// 单词配图背景渐变色板（按单词 hash 取色，营造百词斩式的插画感）。
  static const imagePalettes = <List<Color>>[
    [Color(0xFFE3F0FF), Color(0xFFB8D4FF)],
    [Color(0xFFFFF1E0), Color(0xFFFFD3A8)],
    [Color(0xFFE2F7EF), Color(0xFFB0E8D2)],
    [Color(0xFFF3E8FF), Color(0xFFD9C2FF)],
    [Color(0xFFFFE8EC), Color(0xFFFFC2CD)],
    [Color(0xFFE0F7FA), Color(0xFFADE8F0)],
    [Color(0xFFFFF8D6), Color(0xFFFFE89A)],
  ];
  static const imagePalettesDark = <List<Color>>[
    [Color(0xFF1C2A44), Color(0xFF243B66)],
    [Color(0xFF3A2A1A), Color(0xFF5A3D20)],
    [Color(0xFF173329), Color(0xFF1F4A3A)],
    [Color(0xFF2B2240), Color(0xFF3D2E62)],
    [Color(0xFF3A1F26), Color(0xFF5A2B36)],
    [Color(0xFF16343A), Color(0xFF1E4A52)],
    [Color(0xFF38331A), Color(0xFF524A22)],
  ];
}

class AppTheme {
  AppTheme._();

  /// 字体回退列表（截图测试中用于加载中文与 emoji 字体；真机由系统处理，保持为空）。
  static List<String>? fontFallback;

  /// 主字体（默认 null 使用系统字体；截图测试中设为已加载的字体）。
  static String? fontFamily;

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness b) {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      brightness: b,
      primary: AppColors.primary,
      secondary: AppColors.warm,
      error: AppColors.danger,
    );
    final isDark = b == Brightness.dark;
    return ThemeData(
      useMaterial3: true,
      fontFamilyFallback: fontFallback,
      fontFamily: fontFamily,
      colorScheme: scheme,
      scaffoldBackgroundColor: isDark ? const Color(0xFF10141C) : const Color(0xFFF5F8FD),
      appBarTheme: AppBarTheme(
        centerTitle: true,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: Colors.transparent,
        foregroundColor: scheme.onSurface,
        titleTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontFamilyFallback: fontFallback,
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: scheme.onSurface,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: isDark ? const Color(0xFF1A202B) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 52),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, fontFamily: fontFamily, fontFamilyFallback: fontFallback),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 52),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        indicatorColor: AppColors.primary.withValues(alpha: 0.15),
        backgroundColor: isDark ? const Color(0xFF151A23) : Colors.white,
      ),
    );
  }
}
