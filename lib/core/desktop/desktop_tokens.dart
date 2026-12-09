import 'package:flutter/material.dart';

/// Spacing scale for the desktop shell. One source of truth so the sidebar,
/// player bar and pages cannot drift apart by a few pixels each.
abstract final class DesktopSpacing {
  DesktopSpacing._();

  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double xxxl = 32;
  static const double huge = 40;
}

abstract final class DesktopRadii {
  DesktopRadii._();

  static const Radius xs = Radius.circular(6);
  static const Radius sm = Radius.circular(8);
  static const Radius md = Radius.circular(12);
  static const Radius lg = Radius.circular(16);
  static const Radius xl = Radius.circular(20);
  static const Radius pill = Radius.circular(999);

  static const BorderRadius smAll = BorderRadius.all(sm);
  static const BorderRadius mdAll = BorderRadius.all(md);
  static const BorderRadius lgAll = BorderRadius.all(lg);
  static const BorderRadius xlAll = BorderRadius.all(xl);
}

abstract final class DesktopDurations {
  DesktopDurations._();

  static const Duration hover = Duration(milliseconds: 120);
  static const Duration panel = Duration(milliseconds: 180);
  static const Duration page = Duration(milliseconds: 240);
}

/// Semantic desktop colours derived from the active Material colour scheme.
///
/// Keeping these in one place means a theme change (or a custom seed colour)
/// flows through the whole shell instead of leaving hard-coded greys behind.
abstract final class DesktopColors {
  DesktopColors._();

  static Color canvas(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return scheme.surface;
  }

  static Color surface(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return scheme.surfaceContainerLow;
  }

  static Color raised(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return scheme.surfaceContainer;
  }

  static Color overlay(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return scheme.surfaceContainerHigh;
  }

  static Color hairline(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return scheme.outlineVariant.withValues(alpha: 0.55);
  }

  static Color muted(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return scheme.onSurfaceVariant;
  }

  static Color hover(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return scheme.onSurface.withValues(alpha: 0.06);
  }

  static Color selected(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return scheme.primary.withValues(alpha: 0.12);
  }

  static Color scrim(BuildContext context) {
    return Colors.black.withValues(alpha: 0.42);
  }
}

abstract final class DesktopShadows {
  DesktopShadows._();

  static const List<BoxShadow> panel = <BoxShadow>[
    BoxShadow(color: Color(0x14000000), blurRadius: 2, offset: Offset(0, 1)),
    BoxShadow(color: Color(0x1F000000), blurRadius: 24, offset: Offset(0, 8)),
  ];

  static const List<BoxShadow> floating = <BoxShadow>[
    BoxShadow(color: Color(0x33000000), blurRadius: 28, offset: Offset(0, 10)),
  ];
}

/// 全应用的字体栈——**唯一的定义处**。手机端 [AppTheme] 也复用这里的
/// `family` / `fallback`，两端不会各漂各的。
///
/// ## 为什么主 family 是 Microsoft YaHei UI（2026-12-03 用户反馈"有的粗有的细"）
///
/// 旧值是 `Segoe UI Variable Text` + `Microsoft YaHei UI` 兜底，等于让
/// **拉丁走一套字体、中文走另一套**，而两套字体的字重面并不对应：
///
/// * `Segoe UI Variable Text`：Light / Regular / **Semibold**（真 w600）；
/// * `Microsoft YaHei UI`：Regular / **Bold**（只有 w400 与 w700）。
///
/// 于是一行 "设置 · Settings" 里，拉丁部分是真 Semibold、中文部分只能落到
/// Bold（或由引擎合成加粗）——同一行两种粗细，这就是用户看到的
/// "有的字体是粗体，有的是细的"。
///
/// 收敛办法：**一个 family 同时覆盖中英两种脚本**。`Microsoft YaHei UI`
/// 自带拉丁字形，Win10/11 必有；只把它真实存在的两个面（w400/w700）作为
/// 全应用仅有的两档字重，就不会再出现"同一行两个粗细"。
///
/// 字体不进 bundle（CJK 字体几十 MB），所以 fallback 必须写全，缺失时按序
/// 落地：旧版 Windows 的 `Microsoft YaHei` → 开源 `Noto Sans SC` →
/// 纯拉丁兜底 `Segoe UI` / `Arial`。
abstract final class DesktopText {
  DesktopText._();

  static const String family = 'Microsoft YaHei UI';
  static const List<String> fallback = <String>[
    'Microsoft YaHei',
    'Noto Sans SC',
    'Segoe UI',
    'Arial',
  ];

  /// 允许的字重，只有"真面存在"的两档。
  ///
  /// `test/desktop_typography_test.dart` 拿它做护栏：再引入 w500/w600 会让
  /// 中英文重新落到不同的面上。
  static const FontWeight regular = FontWeight.w400;
  static const FontWeight strong = FontWeight.w700;

  // 下面每个常量都**显式**带 fontFamily / fontFamilyFallback。不能只靠
  // `ThemeData(fontFamily:)`：`desktop_theme.dart` 用 `textTheme.copyWith`
  // 覆盖了 6 个槽位，而 copyWith 是替换不是 merge——被替换掉的槽位会把根主题
  // 注入的 family 一起丢掉（实测为 null，回落到引擎默认字体），同一屏于是
  // 出现两种字体。

  static const TextStyle display = TextStyle(
    fontFamily: family,
    fontFamilyFallback: fallback,
    fontSize: 30,
    fontWeight: strong,
    height: 1.2,
    letterSpacing: -0.4,
  );

  static const TextStyle headline = TextStyle(
    fontFamily: family,
    fontFamilyFallback: fallback,
    fontSize: 22,
    fontWeight: strong,
    height: 1.25,
    letterSpacing: -0.2,
  );

  static const TextStyle title = TextStyle(
    fontFamily: family,
    fontFamilyFallback: fallback,
    fontSize: 16,
    fontWeight: strong,
    height: 1.35,
  );

  static const TextStyle body = TextStyle(
    fontFamily: family,
    fontFamilyFallback: fallback,
    fontSize: 14,
    fontWeight: regular,
    height: 1.4,
  );

  static const TextStyle bodyStrong = TextStyle(
    fontFamily: family,
    fontFamilyFallback: fallback,
    fontSize: 14,
    fontWeight: strong,
    height: 1.4,
  );

  static const TextStyle caption = TextStyle(
    fontFamily: family,
    fontFamilyFallback: fallback,
    fontSize: 12,
    fontWeight: regular,
    height: 1.35,
  );
}
