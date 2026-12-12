import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The app's haptic vocabulary (R5 interaction batch, 2026-12-12).
///
/// ## Why this exists
///
/// Haptics were absent entirely: a tap on play, a tab switch and a long-press
/// menu were visually identical whether or not the phone buzzed. Calling
/// [HapticFeedback] directly at each call site would repeat three mistakes:
///
/// 1. **No guard against "reduce motion".** A user who turned off animations in
///    system settings (or a device with haptics disabled) should not get a buzz
///    on every control; the accessibility setting is the app's one signal for
///    "stop adding physical feedback".
/// 2. **No failure handling.** `HapticFeedback.*` goes over a platform channel;
///    on a platform without a vibrator it can throw, and a thrown haptic inside
///    an `onPressed` would replace the action the user asked for with an error.
/// 3. **No vocabulary.** `lightImpact`/`selectionClick`/`mediumImpact` would be
///    picked per call site, so the same action would feel different on two pages.
///
/// ## The vocabulary
///
/// * [tap] - an action was performed (play/pause, like). Light.
/// * [select] - a choice changed (tab, menu item). The platform's own "click".
/// * [warning] - something was refused/destructive. Medium.
///
/// ## Invariants
///
/// * **Silent failure**: neither a synchronous throw nor a rejected future may
///   escape. The call sites are gesture handlers, and a haptic must never be the
///   reason an action does not happen.
/// * **Reduce-motion respected**: when `MediaQuery.disableAnimations` is true,
///   nothing is emitted. This is checked per call, not cached, so toggling the
///   setting takes effect without a restart.
abstract final class AppHaptics {
  AppHaptics._();

  /// Fires on a completed action (play/pause, like). Light impact.
  static void tap(BuildContext context) => _fire(context, tapEffect);

  /// Fires when a selection changes (tab, menu). The platform's click.
  static void select(BuildContext context) => _fire(context, selectEffect);

  /// Fires on a refused or destructive action. Medium impact.
  static void warning(BuildContext context) => _fire(context, warningEffect);

  /// Test seams. Production points at the platform channel; a test can swap in a
  /// counter to assert *whether* an emission happened without mocking channels.
  @visibleForTesting
  static Future<void> Function() tapEffect = HapticFeedback.lightImpact;

  @visibleForTesting
  static Future<void> Function() selectEffect = HapticFeedback.selectionClick;

  @visibleForTesting
  static Future<void> Function() warningEffect = HapticFeedback.mediumImpact;

  /// Restores the platform effects after a test swapped them.
  @visibleForTesting
  static void resetForTest() {
    tapEffect = HapticFeedback.lightImpact;
    selectEffect = HapticFeedback.selectionClick;
    warningEffect = HapticFeedback.mediumImpact;
  }

  /// Whether haptics may fire at all for [context].
  ///
  /// The reduce-motion check is the same signal the motion system reads, so a
  /// user who asked the app to calm down gets calm taps too.
  @visibleForTesting
  static bool enabledFor(BuildContext context) =>
      !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);

  static void _fire(BuildContext context, Future<void> Function() effect) {
    if (!enabledFor(context)) return;
    try {
      unawaited(_ignoreFailure(effect()));
    } catch (_) {
      // A synchronous throw from a platform channel implementation is still a
      // haptic failure, and a haptic failure is never the user's problem.
    }
  }

  static Future<void> _ignoreFailure(Future<void> pending) async {
    try {
      await pending;
    } catch (_) {
      // See [_fire].
    }
  }
}
