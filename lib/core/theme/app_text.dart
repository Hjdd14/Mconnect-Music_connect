import 'package:flutter/material.dart';

import '../desktop/desktop_tokens.dart';

/// Semantic type scale for the phone UI.
///
/// Why this exists: a grep of `fontSize:` in `lib/` returned twelve distinct
/// values (10/11/12/13/14/15/16/18/20/22/24/30), and the *same* song row was
/// 15/13 on one page and 16/12 on the next. The three differences that matter
/// visually — title, subtitle, section label — are pinned here.
///
/// Every style carries the same font stack as the desktop shell
/// ([DesktopText.family]) so a mixed Chinese/Latin line does not fall back to a
/// different family per script (the "有的粗有的细" defect the desktop side
/// already documented).
abstract final class AppText {
  AppText._();

  static const String _family = DesktopText.family;
  static const List<String> _fallback = DesktopText.fallback;

  /// 24 / w700 — page title inside the body (library, discovery).
  static const TextStyle h1 = TextStyle(
    fontFamily: _family,
    fontFamilyFallback: _fallback,
    fontSize: 24,
    fontWeight: FontWeight.w700,
    height: 1.25,
  );

  /// 20 / w700 — player song title, detail headings.
  static const TextStyle h2 = TextStyle(
    fontFamily: _family,
    fontFamilyFallback: _fallback,
    fontSize: 20,
    fontWeight: FontWeight.w700,
    height: 1.3,
  );

  /// 16 / w700 — song row title (the app only has w400/w700 faces).
  static const TextStyle title = TextStyle(
    fontFamily: _family,
    fontFamilyFallback: _fallback,
    fontSize: 16,
    fontWeight: FontWeight.w700,
    height: 1.3,
  );

  /// 14 / w400 — body copy.
  static const TextStyle body = TextStyle(
    fontFamily: _family,
    fontFamilyFallback: _fallback,
    fontSize: 14,
    fontWeight: FontWeight.w400,
    height: 1.4,
  );

  /// 13 / w400 — song row subtitle, captions with colour.
  static const TextStyle subtitle = TextStyle(
    fontFamily: _family,
    fontFamilyFallback: _fallback,
    fontSize: 13,
    fontWeight: FontWeight.w400,
    height: 1.3,
  );

  /// 12 / w400 — meta, timestamps.
  static const TextStyle caption = TextStyle(
    fontFamily: _family,
    fontFamilyFallback: _fallback,
    fontSize: 12,
    fontWeight: FontWeight.w400,
    height: 1.3,
  );

  /// 11 / w400 — labels inside pills and chips.
  static const TextStyle label = TextStyle(
    fontFamily: _family,
    fontFamilyFallback: _fallback,
    fontSize: 11,
    fontWeight: FontWeight.w400,
    height: 1.2,
  );

  /// 16 / w700 — section title on a scrolling page.
  static const TextStyle section = TextStyle(
    fontFamily: _family,
    fontFamilyFallback: _fallback,
    fontSize: 16,
    fontWeight: FontWeight.w700,
    height: 1.3,
  );

  /// 13 / w700 — the small uppercase-ish group label above a block.
  static const TextStyle groupLabel = TextStyle(
    fontFamily: _family,
    fontFamilyFallback: _fallback,
    fontSize: 13,
    fontWeight: FontWeight.w700,
    height: 1.2,
    letterSpacing: 0.2,
  );
}
