import 'package:flutter/material.dart';

import 'design_style.dart';

/// The design-token bundle every widget reads (2026-12-11 redesign).
///
/// Two complete implementations exist — [DesignTokens.flat] and
/// [DesignTokens.glass] — and they differ only in *material*: surfaces, strokes,
/// elevation, blur and radius. Spacing, type scale and hit targets are shared,
/// because usability must not change when the user switches style.
///
/// Registered as a [ThemeExtension] so a widget can do
/// `Theme.of(context).extension<DesignTokens>()!` without importing a provider,
/// and so both platforms (including `desktopTheme`) can carry it.
@immutable
class DesignTokens extends ThemeExtension<DesignTokens> {
  const DesignTokens({
    required this.glass,
    required this.surface,
    required this.raised,
    required this.overlay,
    required this.hairline,
    required this.scrim,
    required this.glassTint,
    required this.glassRim,
    required this.glassHighlight,
    required this.cardRadius,
    required this.tileRadius,
    required this.sheetRadius,
    required this.dialogRadius,
    required this.pillRadius,
    required this.backdropSigma,
    required this.glassTintAlpha,
    required this.rimWidth,
    required this.fast,
    required this.base,
    required this.slow,
    required this.standardCurve,
    required this.emphasizedCurve,
    required this.pageEnterSlide,
    required this.pageEnterScale,
  });

  /// Whether material layers may use a backdrop blur at all.
  final bool glass;

  final Color surface;
  final Color raised;
  final Color overlay;
  final Color hairline;
  final Color scrim;
  final Color glassTint;
  final Color glassRim;
  final Color glassHighlight;

  final double cardRadius;
  final double tileRadius;
  final double sheetRadius;
  final double dialogRadius;
  final double pillRadius;

  /// Blur radius for a functional glass layer. Ignored when [glass] is false.
  final double backdropSigma;

  /// Tint alpha used *inside* the blur.
  final double glassTintAlpha;

  /// 1 dp rim stroke width for glass layers (0 when flat).
  final double rimWidth;

  final Duration fast;
  final Duration base;
  final Duration slow;
  final Curve standardCurve;
  final Curve emphasizedCurve;

  /// Entry offset as a fraction of the page width/height.
  final double pageEnterSlide;

  /// Entry scale for glass (1.0 = no scale).
  final double pageEnterScale;

  /// Opaque, hairline-driven Material look.
  factory DesignTokens.flat(ColorScheme scheme) {
    return DesignTokens(
      glass: false,
      surface: scheme.surface,
      raised: scheme.surfaceContainerLow,
      overlay: scheme.surfaceContainerHigh,
      hairline: scheme.outlineVariant.withValues(alpha: 0.55),
      scrim: Colors.black.withValues(alpha: 0.42),
      glassTint: scheme.surface,
      glassRim: Colors.transparent,
      glassHighlight: Colors.transparent,
      cardRadius: 16,
      tileRadius: 12,
      sheetRadius: 20,
      dialogRadius: 24,
      pillRadius: 999,
      backdropSigma: 0,
      glassTintAlpha: 1,
      rimWidth: 0,
      fast: const Duration(milliseconds: 120),
      base: const Duration(milliseconds: 240),
      slow: const Duration(milliseconds: 320),
      standardCurve: Curves.easeOutCubic,
      emphasizedCurve: Curves.easeOutCubic,
      pageEnterSlide: 0.12,
      pageEnterScale: 1,
    );
  }

  /// Translucent functional layers over the app background.
  factory DesignTokens.glass(ColorScheme scheme) {
    final dark = scheme.brightness == Brightness.dark;
    return DesignTokens(
      glass: true,
      surface: scheme.surface,
      raised: scheme.surfaceContainerLow.withValues(alpha: 0.55),
      overlay: scheme.surfaceContainerHigh.withValues(alpha: 0.72),
      hairline: scheme.outlineVariant.withValues(alpha: 0.6),
      scrim: Colors.black.withValues(alpha: dark ? 0.55 : 0.35),
      glassTint: (dark ? scheme.surfaceContainerHigh : scheme.surface)
          .withValues(alpha: dark ? 0.42 : 0.5),
      glassRim: scheme.outlineVariant.withValues(alpha: 0.7),
      glassHighlight: Colors.white.withValues(alpha: dark ? 0.14 : 0.4),
      cardRadius: 20,
      tileRadius: 16,
      sheetRadius: 28,
      dialogRadius: 32,
      pillRadius: 999,
      backdropSigma: 12,
      glassTintAlpha: dark ? 0.42 : 0.5,
      rimWidth: 1,
      fast: const Duration(milliseconds: 140),
      base: const Duration(milliseconds: 280),
      slow: const Duration(milliseconds: 360),
      standardCurve: Curves.easeOutCubic,
      emphasizedCurve: const Cubic(0.2, 0.9, 0.1, 1.02),
      pageEnterSlide: 0.12,
      pageEnterScale: 0.99,
    );
  }

  @override
  DesignTokens copyWith({
    bool? glass,
    Color? surface,
    Color? raised,
    Color? overlay,
    Color? hairline,
    Color? scrim,
    Color? glassTint,
    Color? glassRim,
    Color? glassHighlight,
    double? cardRadius,
    double? tileRadius,
    double? sheetRadius,
    double? dialogRadius,
    double? pillRadius,
    double? backdropSigma,
    double? glassTintAlpha,
    double? rimWidth,
    Duration? fast,
    Duration? base,
    Duration? slow,
    Curve? standardCurve,
    Curve? emphasizedCurve,
    double? pageEnterSlide,
    double? pageEnterScale,
  }) {
    return DesignTokens(
      glass: glass ?? this.glass,
      surface: surface ?? this.surface,
      raised: raised ?? this.raised,
      overlay: overlay ?? this.overlay,
      hairline: hairline ?? this.hairline,
      scrim: scrim ?? this.scrim,
      glassTint: glassTint ?? this.glassTint,
      glassRim: glassRim ?? this.glassRim,
      glassHighlight: glassHighlight ?? this.glassHighlight,
      cardRadius: cardRadius ?? this.cardRadius,
      tileRadius: tileRadius ?? this.tileRadius,
      sheetRadius: sheetRadius ?? this.sheetRadius,
      dialogRadius: dialogRadius ?? this.dialogRadius,
      pillRadius: pillRadius ?? this.pillRadius,
      backdropSigma: backdropSigma ?? this.backdropSigma,
      glassTintAlpha: glassTintAlpha ?? this.glassTintAlpha,
      rimWidth: rimWidth ?? this.rimWidth,
      fast: fast ?? this.fast,
      base: base ?? this.base,
      slow: slow ?? this.slow,
      standardCurve: standardCurve ?? this.standardCurve,
      emphasizedCurve: emphasizedCurve ?? this.emphasizedCurve,
      pageEnterSlide: pageEnterSlide ?? this.pageEnterSlide,
      pageEnterScale: pageEnterScale ?? this.pageEnterScale,
    );
  }

  @override
  DesignTokens lerp(ThemeExtension<DesignTokens>? other, double t) {
    if (other is! DesignTokens) return this;
    return DesignTokens(
      glass: t < 0.5 ? glass : other.glass,
      surface: Color.lerp(surface, other.surface, t)!,
      raised: Color.lerp(raised, other.raised, t)!,
      overlay: Color.lerp(overlay, other.overlay, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      scrim: Color.lerp(scrim, other.scrim, t)!,
      glassTint: Color.lerp(glassTint, other.glassTint, t)!,
      glassRim: Color.lerp(glassRim, other.glassRim, t)!,
      glassHighlight: Color.lerp(glassHighlight, other.glassHighlight, t)!,
      cardRadius: _lerpDouble(cardRadius, other.cardRadius, t),
      tileRadius: _lerpDouble(tileRadius, other.tileRadius, t),
      sheetRadius: _lerpDouble(sheetRadius, other.sheetRadius, t),
      dialogRadius: _lerpDouble(dialogRadius, other.dialogRadius, t),
      pillRadius: _lerpDouble(pillRadius, other.pillRadius, t),
      backdropSigma: _lerpDouble(backdropSigma, other.backdropSigma, t),
      glassTintAlpha: _lerpDouble(glassTintAlpha, other.glassTintAlpha, t),
      rimWidth: _lerpDouble(rimWidth, other.rimWidth, t),
      fast: fast,
      base: base,
      slow: slow,
      standardCurve: standardCurve,
      emphasizedCurve: emphasizedCurve,
      pageEnterSlide: _lerpDouble(pageEnterSlide, other.pageEnterSlide, t),
      pageEnterScale: _lerpDouble(pageEnterScale, other.pageEnterScale, t),
    );
  }

  static double _lerpDouble(double a, double b, double t) => a + (b - a) * t;

  /// Convenience for widgets that may be rendered outside a styled ancestor
  /// (isolated widget tests, previews).
  static DesignTokens of(BuildContext context) =>
      Theme.of(context).extension<DesignTokens>() ??
      DesignTokens.flat(Theme.of(context).colorScheme);
}

/// Attaches the token bundle for [style] to a theme without rebuilding every
/// component theme (the component themes still come from AppTheme/miuixTheme).
ThemeData withDesignTokens(ThemeData theme, DesignStyle style) {
  final tokens = style == DesignStyle.glass
      ? DesignTokens.glass(theme.colorScheme)
      : DesignTokens.flat(theme.colorScheme);
  return theme.copyWith(extensions: <ThemeExtension<dynamic>>[tokens]);
}
