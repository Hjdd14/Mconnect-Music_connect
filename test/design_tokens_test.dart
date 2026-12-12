import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/design/design_style.dart';
import 'package:mconnect/core/design/design_tokens.dart';
import 'package:mconnect/core/theme/app_theme.dart';

/// The token bundle is the contract between the two visual languages and every
/// widget that reads it, so its shape and its two implementations are pinned.
void main() {
  final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFFE91E63));

  test('flat and glass differ only in material, not in layout contracts', () {
    final flat = DesignTokens.flat(scheme);
    final glass = DesignTokens.glass(scheme);

    expect(flat.glass, isFalse);
    expect(glass.glass, isTrue);
    expect(flat.backdropSigma, 0);
    expect(glass.backdropSigma, greaterThan(0));
    expect(flat.rimWidth, 0);
    expect(glass.rimWidth, greaterThan(0));

    // Hit targets and page-entry distances are shared: switching style must not
    // move controls or change how far a page slides in.
    expect(flat.pageEnterSlide, glass.pageEnterSlide);
    expect(flat.pillRadius, glass.pillRadius);
  });

  test('glass radii are strictly larger than flat for surfaces', () {
    final flat = DesignTokens.flat(scheme);
    final glass = DesignTokens.glass(scheme);
    expect(glass.cardRadius, greaterThan(flat.cardRadius));
    expect(glass.tileRadius, greaterThan(flat.tileRadius));
    expect(glass.sheetRadius, greaterThan(flat.sheetRadius));
  });

  test('lerp produces a valid token bundle at both ends', () {
    final flat = DesignTokens.flat(scheme);
    final glass = DesignTokens.glass(scheme);
    final atStart = flat.lerp(glass, 0);
    final atEnd = flat.lerp(glass, 1);
    expect(atStart.backdropSigma, flat.backdropSigma);
    expect(atEnd.backdropSigma, glass.backdropSigma);
    expect(atStart.cardRadius, flat.cardRadius);
    expect(atEnd.cardRadius, glass.cardRadius);
  });

  test('withDesignTokens attaches the bundle for the requested style', () {
    final base = AppTheme.light(seedColor: scheme.primary);
    final flat = withDesignTokens(base, DesignStyle.flat);
    final glass = withDesignTokens(base, DesignStyle.glass);

    expect(flat.extension<DesignTokens>()?.glass, isFalse);
    expect(glass.extension<DesignTokens>()?.glass, isTrue);
    // The rest of the theme is untouched (component themes still come from
    // AppTheme, which is what keeps this change additive).
    expect(glass.cardTheme.elevation, base.cardTheme.elevation);
  });

  test('the legacy UiStyle names map onto DesignStyle', () {
    expect(UiStyle.material, DesignStyle.flat);
    expect(UiStyle.miuix, DesignStyle.glass);
    expect(designStyleFromName('material'), DesignStyle.flat);
    expect(designStyleFromName('miuix'), DesignStyle.glass);
    expect(designStyleFromName('flat'), DesignStyle.flat);
    expect(designStyleFromName('glass'), DesignStyle.glass);
    expect(designStyleFromName('bogus'), DesignStyle.flat);
  });
}
