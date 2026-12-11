import 'dart:async';

import 'package:flutter/widgets.dart';

import '../diagnostics/diagnostics_service.dart';
import '../platform/platform_utils.dart';
import 'desktop_integration_service.dart';

/// The system backdrop the Windows runner can paint behind the window.
///
/// The wire words are part of the `desktop_integration` protocol: the runner
/// maps them onto `DWMSBT_*` values (Mica = 2, Acrylic = 3, Mica Alt = 4,
/// none = 1). An unknown word is refused by the runner and answered `false`.
enum DesktopBackdropMode {
  /// `DWMSBT_MAINWINDOW` — the desktop wallpaper blurred behind the window.
  mica('mica'),

  /// `DWMSBT_TRANSIENTWINDOW` — the classic Acrylic blur. Costs more GPU.
  acrylic('acrylic'),

  /// `DWMSBT_TABBEDWINDOW` — Mica with the slightly stronger tint.
  micaAlt('micaAlt'),

  /// `DWMSBT_NONE` — turn the backdrop off (the pre-Mica look).
  none('none');

  const DesktopBackdropMode(this.wireName);

  /// The word the native side reads.
  final String wireName;
}

/// Whether the OS material is actually visible behind the *client area*.
///
/// Not "did the runner accept the attribute": a title-bar-only Mica is a
/// perfectly good state and still leaves this false, because the only question
/// this answers is whether the shell may lower its own opacity.
///
/// A [ValueNotifier] rather than a provider on purpose: the readers are the
/// shell background widgets, and a Riverpod scope would put the answer out of
/// reach of a bare widget test. Writes only ever happen in
/// [applyDesktopBackdrop], and only when the answer actually changes.
final ValueNotifier<bool> desktopBackdropActive = ValueNotifier<bool>(false);

/// Test seam for "is this Windows?".
///
/// [PlatformUtils.isWindows] is a compile-time-ish platform check, so a widget
/// test on another host could never exercise the success path without it.
bool Function() desktopBackdropPlatformCheck = () => PlatformUtils.isWindows;

/// The last answer, keyed by the request that produced it.
///
/// `applyDesktopBackdrop` runs from `build`, which can run many times per
/// second for reasons that have nothing to do with the theme. Remembering the
/// last request keeps the channel at exactly one call per real brightness
/// change.
bool? _lastDark;
DesktopBackdropMode? _lastMode;

/// The runner's answer ("the material was accepted") of the last request.
bool? _lastApplied;
Future<bool>? _inFlight;
Object? _inFlightKey;

/// Asks the Windows runner for a system backdrop (`setBackdrop`).
///
/// Called once at startup and once per effective theme-brightness change. The
/// answer is cached per request, so a rebuild storm cannot turn into a stream of
/// platform calls.
///
/// Never throws: [DesktopIntegrationService.setBackdrop] already answers `false`
/// for a missing native handler, an older runner binary (NotImplemented) and a
/// real DWM refusal (Windows 10 answers `E_INVALIDARG` for the backdrop
/// attribute). [desktopBackdropActive] is left `false` in every one of those
/// cases, which is what keeps [DesktopAmbientBackground] painting exactly the
/// background it painted before Mica existed.
///
/// [desktopBackdropActive] is stricter than the return value on purpose: it is
/// `true` only when the runner both accepted the material **and** reports that
/// the client area can show it (`extended`). The runner stopped extending the
/// DWM frame on 2026-12-11 - a translucent client area left the previous route
/// pixels on screen - so in practice this stays `false` and Mica is a title-bar
/// material. A bare `bool` from an older runner cannot claim visibility either,
/// so it counts as "no".
///
/// [context] is accepted because the call site is a build method and future
/// per-surface decisions (a page that wants to stay opaque) will need it; the
/// current implementation does not read anything from it and never throws on a
/// dead element.
Future<bool> applyDesktopBackdrop(
  BuildContext? context, {
  required bool dark,
  DesktopBackdropMode mode = DesktopBackdropMode.mica,
  DesktopIntegrationService? service,
}) {
  final key = (dark, mode);
  if (_lastApplied != null && _lastDark == dark && _lastMode == mode) {
    return Future<bool>.value(_lastApplied);
  }
  if (_inFlight != null && _inFlightKey == key) {
    return _inFlight!;
  }

  final pending = _apply(
    dark: dark,
    mode: mode,
    service: service ?? DesktopIntegrationService.instance,
  );
  _inFlightKey = key;
  _inFlight = pending;
  // Cleared by identity, not by "whatever is in the field now": a second
  // request that started while this one was in flight must not be cancelled by
  // the first one finishing.
  unawaited(
    pending.whenComplete(() {
      if (identical(_inFlight, pending)) {
        _inFlight = null;
        _inFlightKey = null;
      }
    }),
  );
  return pending;
}

Future<bool> _apply({
  required bool dark,
  required DesktopBackdropMode mode,
  required DesktopIntegrationService service,
}) async {
  try {
    if (!desktopBackdropPlatformCheck()) {
      _record(
        dark: dark,
        mode: mode,
        applied: false,
        extended: null,
        reason: 'not-windows',
      );
      _remember(dark: dark, mode: mode, applied: false);
      return false;
    }

    final applied = await service.setBackdrop(
      mode: mode.wireName,
      dark: dark,
    );
    final extended = service.lastBackdropExtended;
    // Strictly "the material can actually be seen behind the client area".
    //
    // The runner no longer extends the DWM frame (2026-12-11: a translucent
    // client area left the previous route pixels on screen, so the shell and the
    // page below were visible at once). `extended` is therefore false in
    // practice, and the shell keeps its opaque wash - Mica only tints the title
    // bar, which is exactly what it did before any of this existed.
    //
    // A bare bool from an older runner says nothing about visibility either, so
    // it no longer counts as a yes.
    final visible = applied && extended == true;
    _record(
      dark: dark,
      mode: mode,
      applied: applied,
      extended: extended,
      reason: null,
    );
    _remember(dark: dark, mode: mode, applied: applied);
    if (desktopBackdropActive.value != visible) {
      desktopBackdropActive.value = visible;
    }
    return applied;
  } catch (error, stack) {
    // setBackdrop already swallows its own failures; this is belt and braces so
    // a broken channel in a test (or a future refactor) cannot take a build
    // down over a decoration.
    DiagnosticsService.instance.recordError(
      'desktop.setBackdrop',
      error,
      stack,
    );
    _remember(dark: dark, mode: mode, applied: false);
    return false;
  }
}

void _remember({
  required bool dark,
  required DesktopBackdropMode mode,
  required bool applied,
}) {
  _lastDark = dark;
  _lastMode = mode;
  _lastApplied = applied;
}

void _record({
  required bool dark,
  required DesktopBackdropMode mode,
  required bool applied,
  required bool? extended,
  required String? reason,
}) {
  // No-op until DiagnosticsService.initialize has run, which is fine: this is
  // the first frame of the process.
  DiagnosticsService.instance.record(
    'desktop',
    'desktop_backdrop',
    data: {
      'mode': mode.wireName,
      'dark': dark,
      'applied': applied,
      'extended': ?extended,
      'reason': ?reason,
    },
  );
}

/// Forgets the cached answer. Tests only: the production flow asks once per
/// brightness, and a cached answer is the point.
@visibleForTesting
void resetDesktopBackdropForTest() {
  _lastDark = null;
  _lastMode = null;
  _lastApplied = null;
  _inFlight = null;
  _inFlightKey = null;
  desktopBackdropActive.value = false;
}
