import 'package:flutter/material.dart';

import '../desktop/desktop_tokens.dart';

/// 手机端主题。
///
/// ## 字体：与桌面端同源（2026-12-03）
///
/// 这里**必须**显式给出 `fontFamily` / `fontFamilyFallback`。以前一个都
/// 没设，于是手机主题整棵树走引擎默认字体（Windows 上实测解析成 `Roboto`，
/// 中文再逐字回退到别的字体），而桌面主题走 `Segoe UI Variable Text` +
/// YaHei 兜底——同一台机器上两套字体栈，正是"字体不统一"的一部分。
///
/// 字体栈的唯一来源是 [DesktopText]（见那里的长注释），这里只引用，不复制
/// 字面量，免得两端再次漂移。
class AppTheme {
  AppTheme._();

  static const defaultSeedColor = Color(0xFFE91E63);

  /// 手机端 AppBar 标题样式：字号保持 18，字重收敛到真面存在的 w700
  /// （w600 在只有 Regular/Bold 的中文字体上会被合成加粗/落到 Bold，
  /// 看起来比正文"糊而重"）。
  static TextStyle _appBarTitleStyle(Color onSurface) => TextStyle(
    fontFamily: DesktopText.family,
    fontFamilyFallback: DesktopText.fallback,
    fontSize: 18,
    fontWeight: DesktopText.strong,
    color: onSurface,
  );

  static ThemeData light({Color seedColor = defaultSeedColor}) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: Brightness.light,
    );
    return ThemeData(
      colorScheme: colorScheme,
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: Colors.transparent,
      // 与桌面端同一套字体栈（唯一来源：DesktopText）。
      fontFamily: DesktopText.family,
      fontFamilyFallback: DesktopText.fallback,
      appBarTheme: AppBarTheme(
        centerTitle: true,
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: _appBarTitleStyle(colorScheme.onSurface),
      ),
      navigationBarTheme: const NavigationBarThemeData(
        // Fully transparent on purpose. The app's scaffold background is already
        // transparent (see `scaffoldBackgroundColor`), so whatever is behind the
        // window — the launcher wallpaper, or the user's custom background image
        // — is the real background. An opaque bar cut that background off in a
        // rectangle, which is exactly the "背景被切成一块" the user reported.
        //
        // `surfaceTintColor` matters as much as `backgroundColor`: Material 3
        // tints surfaces by elevation, and leaving it set would re-introduce a
        // translucent fill even with a transparent background colour.
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shadowColor: Colors.transparent,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
      sliderTheme: const SliderThemeData(
        trackHeight: 3,
        thumbShape: RoundSliderThumbShape(enabledThumbRadius: 6),
        overlayShape: RoundSliderOverlayShape(overlayRadius: 14),
      ),
      cardTheme: CardThemeData(
        elevation: 1,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 12,
        ),
      ),
    );
  }

  static ThemeData dark({Color seedColor = defaultSeedColor}) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: Brightness.dark,
    );
    return ThemeData(
      colorScheme: colorScheme,
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: Colors.transparent,
      // 与桌面端同一套字体栈（唯一来源：DesktopText）。
      fontFamily: DesktopText.family,
      fontFamilyFallback: DesktopText.fallback,
      appBarTheme: AppBarTheme(
        centerTitle: true,
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: _appBarTitleStyle(colorScheme.onSurface),
      ),
      navigationBarTheme: const NavigationBarThemeData(
        // Transparent for the same reason as the light theme: the real
        // background lives behind the window.
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shadowColor: Colors.transparent,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
      sliderTheme: const SliderThemeData(
        trackHeight: 3,
        thumbShape: RoundSliderThumbShape(enabledThumbRadius: 6),
        overlayShape: RoundSliderOverlayShape(overlayRadius: 14),
      ),
      cardTheme: CardThemeData(
        elevation: 1,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 12,
        ),
      ),
    );
  }
}
