import 'package:flutter/material.dart';

import 'desktop_tokens.dart';

/// 把一个 textTheme 槽位钉到全应用的字体栈上，并把字重收敛到真面存在的
/// w400 / w700（`DesktopText.regular` / `DesktopText.strong`）。
///
/// 为什么必须逐槽位做：Material 2021 的默认 typography 里 `titleSmall`、
/// `labelMedium`、`titleLarge` 都写着 w500，而中文字体 `Microsoft YaHei UI`
/// 只有 Regular(400) 与 Bold(700) 两个真面。w500 会被字体匹配到 Regular，
/// 于是"标题"看起来比"正文"还细；另一些槽位（如 `displayMedium`）没有显式
/// 字重，行为取决于字体默认面。两类叠加，就是用户反馈的"有的粗有的细"。
///
/// 字号 / 行高 / 字距全部沿用传入的 [base]，本函数只碰字体与字重。
TextStyle _desktopSlot(TextStyle? base, {required bool strong}) {
  final style = base ?? const TextStyle();
  return style.copyWith(
    fontFamily: DesktopText.family,
    fontFamilyFallback: DesktopText.fallback,
    fontWeight: strong ? DesktopText.strong : DesktopText.regular,
  );
}

/// Material 3 theme for the desktop shell.
///
/// Deliberately separate from [AppTheme]: the phone theme keeps its own
/// typography, density and transparent navigation bar. Building the desktop
/// theme here means a desktop change can never silently move the phone UI.
ThemeData desktopTheme({
  required Brightness brightness,
  required Color seedColor,
}) {
  final scheme = ColorScheme.fromSeed(
    seedColor: seedColor,
    brightness: brightness,
  );
  final isDark = brightness == Brightness.dark;
  final base = ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    visualDensity: VisualDensity.compact,
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    scaffoldBackgroundColor: Colors.transparent,
    canvasColor: Colors.transparent,
    fontFamily: DesktopText.family,
    fontFamilyFallback: DesktopText.fallback,
    splashFactory: NoSplash.splashFactory,
    // Keyboard users had no visible focus at all: `NoSplash` plus the default
    // `focusColor` left a focused row indistinguishable from a hovered one.
    // These two are the state layers `InkWell` reads, so every interactive row
    // in the desktop shell gains a focus ring without per-widget code.
    focusColor: scheme.primary.withValues(alpha: 0.16),
    highlightColor: scheme.onSurface.withValues(alpha: 0.08),
  );

  // 先把**每一个**槽位钉到统一字体栈上，再把 6 个语义槽位换成 `DesktopText`。
  //
  // 只做后者是不够的：`copyWith` 是替换而不是 merge，没被替换的槽位继续吃
  // Material 2021 的默认值——`titleSmall`/`labelMedium` 自带 w500，
  // `displayMedium` 干脆没有显式字重。落在 `Microsoft YaHei UI`（只有
  // Regular/Bold 两个真面）上时，w500 会被画成 Regular，于是"标题比正文还
  // 细"，同一页出现两种粗细。`_desktopSlot` 把所有槽位收敛成 w400/w700。
  final normalized = base.textTheme.copyWith(
    displayLarge: _desktopSlot(base.textTheme.displayLarge, strong: true),
    displayMedium: _desktopSlot(base.textTheme.displayMedium, strong: true),
    displaySmall: _desktopSlot(base.textTheme.displaySmall, strong: true),
    headlineLarge: _desktopSlot(base.textTheme.headlineLarge, strong: true),
    headlineMedium: _desktopSlot(base.textTheme.headlineMedium, strong: true),
    headlineSmall: _desktopSlot(base.textTheme.headlineSmall, strong: true),
    titleLarge: _desktopSlot(base.textTheme.titleLarge, strong: true),
    titleMedium: _desktopSlot(base.textTheme.titleMedium, strong: true),
    titleSmall: _desktopSlot(base.textTheme.titleSmall, strong: true),
    bodyLarge: _desktopSlot(base.textTheme.bodyLarge, strong: false),
    bodyMedium: _desktopSlot(base.textTheme.bodyMedium, strong: false),
    bodySmall: _desktopSlot(base.textTheme.bodySmall, strong: false),
    labelLarge: _desktopSlot(base.textTheme.labelLarge, strong: true),
    labelMedium: _desktopSlot(base.textTheme.labelMedium, strong: false),
    labelSmall: _desktopSlot(base.textTheme.labelSmall, strong: false),
  );

  final textTheme = normalized.copyWith(
    displayLarge: DesktopText.display.copyWith(color: scheme.onSurface),
    headlineMedium: DesktopText.headline.copyWith(color: scheme.onSurface),
    titleMedium: DesktopText.title.copyWith(color: scheme.onSurface),
    bodyMedium: DesktopText.body.copyWith(color: scheme.onSurface),
    bodySmall: DesktopText.caption.copyWith(color: scheme.onSurfaceVariant),
    labelLarge: DesktopText.bodyStrong.copyWith(color: scheme.onSurface),
  );

  return base.copyWith(
    textTheme: textTheme,
    primaryTextTheme: textTheme,
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      toolbarHeight: 56,
      titleTextStyle: DesktopText.title.copyWith(color: scheme.onSurface),
      iconTheme: IconThemeData(color: scheme.onSurfaceVariant, size: 20),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      margin: EdgeInsets.zero,
      shape: const RoundedRectangleBorder(borderRadius: DesktopRadii.lgAll),
    ),
    dividerTheme: DividerThemeData(
      color: scheme.outlineVariant.withValues(alpha: 0.55),
      thickness: 1,
      space: 1,
    ),
    iconTheme: IconThemeData(color: scheme.onSurfaceVariant, size: 20),
    listTileTheme: ListTileThemeData(
      dense: true,
      visualDensity: VisualDensity.compact,
      shape: const RoundedRectangleBorder(borderRadius: DesktopRadii.smAll),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: DesktopSpacing.md,
        vertical: DesktopSpacing.xs,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHigh.withValues(alpha: 0.55),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: DesktopSpacing.md,
        vertical: DesktopSpacing.sm + 2,
      ),
      border: OutlineInputBorder(
        borderRadius: DesktopRadii.mdAll,
        borderSide: BorderSide(
          color: scheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: DesktopRadii.mdAll,
        borderSide: BorderSide(
          color: scheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: DesktopRadii.mdAll,
        borderSide: BorderSide(color: scheme.primary, width: 1.4),
      ),
      hintStyle: TextStyle(
        color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
      ),
    ),
    sliderTheme: SliderThemeData(
      trackHeight: 3,
      activeTrackColor: scheme.primary,
      inactiveTrackColor: scheme.outlineVariant.withValues(alpha: 0.5),
      thumbColor: scheme.primary,
      overlayColor: scheme.primary.withValues(alpha: 0.14),
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
      trackShape: const RoundedRectSliderTrackShape(),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        final hovered =
            states.contains(WidgetState.hovered) ||
            states.contains(WidgetState.dragged);
        return scheme.onSurfaceVariant.withValues(alpha: hovered ? 0.55 : 0.28);
      }),
      thickness: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.hovered) ? 8 : 6,
      ),
      radius: const Radius.circular(999),
      crossAxisMargin: 2,
      mainAxisMargin: 2,
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 380),
      decoration: BoxDecoration(
        color: isDark ? scheme.inverseSurface : scheme.inverseSurface,
        borderRadius: DesktopRadii.smAll,
      ),
      textStyle: DesktopText.caption.copyWith(color: scheme.onInverseSurface),
      padding: const EdgeInsets.symmetric(
        horizontal: DesktopSpacing.sm,
        vertical: DesktopSpacing.xs,
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: scheme.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shape: const RoundedRectangleBorder(borderRadius: DesktopRadii.mdAll),
      textStyle: DesktopText.body.copyWith(color: scheme.onSurface),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      elevation: 12,
      shape: const RoundedRectangleBorder(borderRadius: DesktopRadii.lgAll),
      titleTextStyle: DesktopText.headline.copyWith(color: scheme.onSurface),
      contentTextStyle: DesktopText.body.copyWith(
        color: scheme.onSurfaceVariant,
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: scheme.surfaceContainerHigh,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: DesktopRadii.lg),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: scheme.inverseSurface,
      contentTextStyle: DesktopText.body.copyWith(
        color: scheme.onInverseSurface,
      ),
      shape: const RoundedRectangleBorder(borderRadius: DesktopRadii.mdAll),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 36),
        padding: const EdgeInsets.symmetric(horizontal: DesktopSpacing.lg),
        shape: const RoundedRectangleBorder(borderRadius: DesktopRadii.mdAll),
        textStyle: DesktopText.bodyStrong,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 36),
        padding: const EdgeInsets.symmetric(horizontal: DesktopSpacing.lg),
        shape: const RoundedRectangleBorder(borderRadius: DesktopRadii.mdAll),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.7)),
        textStyle: DesktopText.bodyStrong,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 32),
        padding: const EdgeInsets.symmetric(horizontal: DesktopSpacing.sm),
        shape: const RoundedRectangleBorder(borderRadius: DesktopRadii.smAll),
        textStyle: DesktopText.bodyStrong,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(32, 32),
        maximumSize: const Size(40, 40),
        padding: const EdgeInsets.all(DesktopSpacing.xs),
        shape: const RoundedRectangleBorder(borderRadius: DesktopRadii.smAll),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      shape: const RoundedRectangleBorder(borderRadius: DesktopRadii.smAll),
      labelStyle: DesktopText.caption.copyWith(color: scheme.onSurfaceVariant),
      padding: const EdgeInsets.symmetric(horizontal: DesktopSpacing.sm),
    ),
  );
}
