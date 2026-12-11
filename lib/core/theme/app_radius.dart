import 'package:flutter/material.dart';

/// The app's corner-radius scale (phone UI).
///
/// Before this file every page wrote its own `BorderRadius.circular(N)` and the
/// app had grown nine different radii — the same 46 dp cover was 4 dp on one
/// page, 6 dp on another, 8 dp on a third. A single scale means "small cover"
/// looks the same everywhere and a future restyle is one edit.
///
/// The desktop shell keeps [DesktopRadii] (older, denser scale); the two are
/// intentionally separate because the desktop chrome is a different visual
/// language, but both are one source of truth per platform.
abstract final class AppRadius {
  AppRadius._();

  /// 6 — badges, tiny chips, swatch corners.
  static const double xs = 6;

  /// 8 — small covers, list thumbnails.
  static const double sm = 8;

  /// 12 — input fields, section cards, small panels.
  static const double md = 12;

  /// 16 — media covers, grouped cards.
  static const double lg = 16;

  /// 20 — large surfaces (Miuix card scale).
  static const double xl = 20;

  /// 28 — bottom sheets.
  static const double xxl = 28;

  /// Stadium / capsule.
  static const double pill = 999;

  static const BorderRadius xsAll = BorderRadius.all(Radius.circular(xs));
  static const BorderRadius smAll = BorderRadius.all(Radius.circular(sm));
  static const BorderRadius mdAll = BorderRadius.all(Radius.circular(md));
  static const BorderRadius lgAll = BorderRadius.all(Radius.circular(lg));
  static const BorderRadius xlAll = BorderRadius.all(Radius.circular(xl));
  static const BorderRadius sheetTop = BorderRadius.vertical(
    top: Radius.circular(xxl),
  );
  static const BorderRadius pillAll = BorderRadius.all(Radius.circular(pill));
}
