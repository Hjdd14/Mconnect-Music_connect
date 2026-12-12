import 'package:flutter/material.dart';

import 'design_style.dart';
import 'design_tokens.dart';

/// Motion vocabulary shared by both platforms and both styles.
///
/// The redesign's rule is "one vocabulary, two feels":
/// * **flat** - short, decelerating, no overshoot;
/// * **glass** - slightly longer, springy emphasis, and a 0.98 -> 1 scale that
///   makes the incoming page read as a sheet of material settling.
///
/// Durations used to live as bare constants in `AppMotion`, which is why the
/// desktop shell had no transition at all while the phone slid every route.
@immutable
class MotionScheme {
  const MotionScheme({
    required this.forward,
    required this.reverse,
    required this.curve,
    required this.tabSwitch,
    required this.sheet,
    required this.dialog,
    required this.enterSlide,
    required this.enterScale,
  });

  final Duration forward;
  final Duration reverse;
  final Curve curve;
  final Duration tabSwitch;
  final Duration sheet;
  final Duration dialog;
  final double enterSlide;
  final double enterScale;

  /// Reads the active style's tokens.
  static MotionScheme of(BuildContext context) =>
      forTokens(DesignTokens.of(context));

  static MotionScheme forTokens(DesignTokens tokens) {
    if (tokens.glass) {
      return MotionScheme(
        forward: const Duration(milliseconds: 320),
        reverse: const Duration(milliseconds: 220),
        // Not emphasizedCurve: that cubic (y1 = 0.9) puts ~97 % of the travel
        // into the first 120 ms, which on a 6 % slide is under one pixel — users
        // read it as "the page just appears". A decelerating curve with a
        // visible distance is what makes a transition legible.
        curve: Curves.easeOutCubic,
        tabSwitch: const Duration(milliseconds: 280),
        sheet: const Duration(milliseconds: 280),
        dialog: const Duration(milliseconds: 220),
        enterSlide: tokens.pageEnterSlide,
        enterScale: tokens.pageEnterScale,
      );
    }
    return MotionScheme(
      forward: const Duration(milliseconds: 240),
      reverse: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      tabSwitch: const Duration(milliseconds: 200),
      sheet: const Duration(milliseconds: 220),
      dialog: const Duration(milliseconds: 180),
      enterSlide: tokens.pageEnterSlide,
      enterScale: tokens.pageEnterScale,
    );
  }

  /// Style-only variant for callers that have no context (router helpers).
  static MotionScheme forStyle(DesignStyle style) =>
      forTokens(style == DesignStyle.glass
          ? DesignTokens.glass(const ColorScheme.light())
          : DesignTokens.flat(const ColorScheme.light()));
}

/// Durations that stay constant across styles on purpose.
///
/// A rebuild-check or a test that waits "the route settled" must not depend on
/// which style is selected; these are the only values the rest of the app still
/// reads from a constant.
abstract final class MotionConstants {
  MotionConstants._();

  /// Longest forward duration any style may use; waiting this long is always
  /// safe in tests.
  static const Duration maxForward = Duration(milliseconds: 320);

  /// Longest reverse duration.
  static const Duration maxReverse = Duration(milliseconds: 220);
}
